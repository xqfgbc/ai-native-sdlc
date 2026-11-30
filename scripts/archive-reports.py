#!/usr/bin/env python3
"""archive-reports: move aged execution reports into monthly bundles.

Hot layer: execution/<stage>/<service>/reports/*.json (full reports).
Warm/cold: execution/<service>/archive/reports-YYYY-MM.jsonl.gz + manifest.json.
Ledger: execution/<service>/chain.jsonl remains the permanent compact truth.

The bundle stores the original report text in a JSONL envelope so the report
hash used by the chain ledger is preserved exactly.
"""
from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import os
import shutil
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

DEFAULTS = {"hotDays": 30, "bundleAfterDays": 30, "coldDays": 40, "purgeAfterDays": 70}


def now() -> datetime:
    return datetime.now(timezone.utc)


def parse_time(value: str) -> datetime | None:
    if not value:
        return None
    try:
        return datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None


def sha_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def load_config(repo: Path) -> dict:
    cfg = dict(DEFAULTS)
    f = repo / "loop" / "04-build" / "retention.json"
    if f.is_file():
        try:
            cfg.update(json.loads(f.read_text(encoding="utf-8")).get("reports") or {})
        except json.JSONDecodeError:
            pass
    return cfg


def find_reports(repo: Path) -> list[Path]:
    return sorted(p for p in (repo / "execution").glob("*/*/reports/*.json") if p.is_file())


def emit(data: dict, as_json: bool, message: str) -> None:
    print(json.dumps(data, ensure_ascii=False, sort_keys=True) if as_json else message)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mgmt")
    parser.add_argument("--write", action="store_true")
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--now", help="ISO timestamp for testing")
    args = parser.parse_args()
    repo = Path(args.mgmt).resolve()
    if not (repo / "execution").is_dir():
        raise SystemExit("archive-reports: no execution/ directory")
    cfg = load_config(repo)
    now_dt = parse_time(args.now) if args.now else now()
    assert now_dt is not None

    groups: dict[tuple[str, str, str], list[dict]] = {}
    for f in find_reports(repo):
        try:
            data = json.loads(f.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            continue
        created = parse_time(data.get("metadata", {}).get("createdAt", ""))
        if created is None:
            continue
        age = (now_dt - created).days
        if age < int(cfg["hotDays"]):
            continue
        service = data.get("metadata", {}).get("service", "")
        to_sha = data.get("metadata", {}).get("toSha", f.stem)
        month = created.strftime("%Y-%m")
        groups.setdefault((service, month), []).append(
            {"path": f, "toSha": to_sha, "createdAt": data.get("metadata", {}).get("createdAt", ""),
             "stage": data.get("spec", {}).get("stage", ""),
             "prevHash": data.get("metadata", {}).get("prevHash", ""),
             "fromSha": data.get("metadata", {}).get("fromSha", ""),
             "titles": [c.get("title", "") for c in data.get("spec", {}).get("candidateKnowledge", []) if c.get("title")]})

    actions = []
    for (service, month), items in sorted(groups.items()):
        actions.append({"service": service, "month": month, "count": len(items),
                        "toShas": [i["toSha"] for i in items]})
        if not args.write or not service:
            continue
        archive = repo / "execution" / service / "archive"
        archive.mkdir(parents=True, exist_ok=True)
        bundle = archive / f"reports-{month}.jsonl.gz"
        manifest = archive / f"reports-{month}.manifest.json"
        if bundle.exists():
            raise SystemExit(f"archive-reports: bundle already exists: {bundle}")
        raw_lines = []
        ledger_lines = []
        source_lines = []
        for item in sorted(items, key=lambda x: x["createdAt"]):
            content = item["path"].read_text(encoding="utf-8")
            raw_lines.append(json.dumps({"toSha": item["toSha"], "content": content},
                                        ensure_ascii=False))
            ledger_lines.append(json.dumps({"toSha": item["toSha"], "createdAt": item["createdAt"],
                                            "stage": item["stage"], "hash": sha_bytes(content.encode()),
                                            "prevHash": item["prevHash"]}, ensure_ascii=False))
            for title in item["titles"]:
                source_lines.append(json.dumps({"title": title, "toSha": item["toSha"],
                                                "createdAt": item["createdAt"]}, ensure_ascii=False))
        payload = ("\n".join(raw_lines) + "\n").encode("utf-8")
        with gzip.open(bundle, "wb") as fh:
            fh.write(payload)
        gz_sha = sha_bytes(bundle.read_bytes())
        manifest.write_text(json.dumps({
            "apiVersion": "sdlc/v1", "kind": "ReportArchive", "service": service, "month": month,
            "count": len(items), "sha256": gz_sha, "files": [i["toSha"] for i in items],
            "createdAt": now_dt.strftime("%Y-%m-%dT%H:%M:%SZ"),
        }, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        (archive / f"reports-{month}.ledger.jsonl").write_text("\n".join(ledger_lines) + "\n", encoding="utf-8")
        src = repo / "knowledge" / "sources"
        src.mkdir(parents=True, exist_ok=True)
        with open(src / f"{service}.jsonl", "a", encoding="utf-8") as fh:
            for line in source_lines:
                fh.write(line + "\n")
        for item in items:
            item["path"].unlink(missing_ok=True)
        actions[-1]["bundle"] = str(bundle.relative_to(repo))
        actions[-1]["manifest"] = str(manifest.relative_to(repo))

    # Purge bundles past the cold window; the ledger stays forever.
    purged = []
    if args.write:
        for manifest in sorted((repo / "execution").glob("*/archive/reports-*.manifest.json")):
            try:
                data = json.loads(manifest.read_text(encoding="utf-8"))
            except json.JSONDecodeError:
                continue
            created = parse_time(data.get("createdAt", ""))
            if created and (now_dt - created).days >= int(cfg["purgeAfterDays"]):
                bundle = manifest.with_name(manifest.name.replace(".manifest.json", ".jsonl.gz"))
                arch = manifest.parent
                purged_file = arch / "purged.json"
                tos = data.get("files") or []
                existing = []
                if purged_file.is_file():
                    try:
                        existing = json.loads(purged_file.read_text(encoding="utf-8"))
                    except json.JSONDecodeError:
                        existing = []
                purged_file.write_text(json.dumps(existing + tos, indent=2, sort_keys=True) + "\n", encoding="utf-8")
                bundle.unlink(missing_ok=True)
                manifest.unlink(missing_ok=True)
                purged.append(str(manifest.relative_to(repo)))
    emit({"ok": True, "actions": actions, "purged": purged, "write": args.write},
         args.json, f"archive-reports: {len(actions)} group(s), {len(purged)} purged")
    return 0


if __name__ == "__main__":
    sys.exit(main())
