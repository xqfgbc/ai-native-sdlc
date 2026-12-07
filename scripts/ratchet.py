#!/usr/bin/env python3
"""ratchet: turn a real failure into a draft rule, and track whether it helped.

`capture` records the failure signature/log hash and creates a proposed rule with
originFailure. It never activates anything. `report` flags active rules with no
originFailure and rules whose original failure recurred after activation.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

ERROR = re.compile(r"(AssertionError|AssertionFailedError|FAILED|ERROR|Exception|error:|FAIL:)", re.I)
TS = re.compile(r"\d{4}-\d{2}-\d{2}[T ][0-9:.+-]+Z?")
LINE = re.compile(r":\d+(?::|$)")


def now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def norm_line(line: str) -> str:
    return LINE.sub(":", TS.sub("<ts>", line.strip()))[:300]


def first_error(log: str) -> str:
    lines = [norm_line(line) for line in log.splitlines() if line.strip()]
    for line in lines:
        if ERROR.search(line):
            return line
    return lines[-1] if lines else "unknown failure"


def sha(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8", "replace")).hexdigest()


def emit(data: dict, as_json: bool, message: str) -> None:
    print(json.dumps(data, ensure_ascii=False, sort_keys=True) if as_json else message)


def cmd_capture(repo: Path, args) -> int:
    log = Path(args.log).read_text(encoding="utf-8", errors="ignore") if args.log else sys.stdin.read()
    error = first_error(log)
    signature = sha(f"{args.stage}|{args.command}|{error}")[:16]
    event = {"signature": signature, "stage": args.stage, "command": args.command,
             "exitCode": args.exit_code, "logSha256": sha(log), "error": error,
             "commit": subprocess.run(["git", "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip(),
             "capturedAt": now()}
    ratchet_dir = repo / "knowledge" / "ratchet"
    ratchet_dir.mkdir(parents=True, exist_ok=True)
    with open(ratchet_dir / "failures.jsonl", "a", encoding="utf-8") as fh:
        fh.write(json.dumps(event, ensure_ascii=False, sort_keys=True) + "\n")

    pid = f"P-ratchet-{signature}"
    prop_file = repo / "knowledge" / "proposals" / f"{pid}.json"
    prop_dir = prop_file.parent
    prop_dir.mkdir(parents=True, exist_ok=True)
    if prop_file.is_file():
        prop = json.loads(prop_file.read_text(encoding="utf-8"))
        prop.setdefault("originFailure", {})["occurrences"] = int(prop["originFailure"].get("occurrences", 1)) + 1
        prop["originFailure"]["lastSeenAt"] = event["capturedAt"]
        prop["originFailure"]["lastLogSha256"] = event["logSha256"]
        prop.setdefault("provenance", []).append({"event": "recurrence", **event})
        prop_file.write_text(json.dumps(prop, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        emit({"ok": True, "proposal": str(prop_file), "id": pid, "recurrence": prop["originFailure"]["occurrences"]},
             args.json, f"ratchet: recurrence {pid} ({prop['originFailure']['occurrences']}x)")
        return 0

    title = args.title or f"Prevent recurrence: {error}"
    prop = {
        "apiVersion": "sdlc/v1", "kind": "KnowledgeProposal", "id": pid, "type": "constraint",
        "scope": "project", "title": title, "statement": "", "status": "proposed",
        "source": "failure-ratchet",
        "originFailure": {**event, "occurrences": 1},
        "provenance": [{"event": "capture", **event}],
        "recommendation": "human completes the statement, chooses a deterministic gate, and signs off",
        "createdAt": now(),
    }
    prop_file.write_text(json.dumps(prop, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    emit({"ok": True, "proposal": str(prop_file), "id": pid, "signature": signature},
         args.json, f"ratchet: draft {pid} from a real failure")
    return 0


def load_events(repo: Path) -> list[dict]:
    f = repo / "knowledge" / "ratchet" / "failures.jsonl"
    if not f.is_file():
        return []
    out = []
    for line in f.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line:
            try:
                out.append(json.loads(line))
            except json.JSONDecodeError:
                continue
    return out


def cmd_report(repo: Path, args) -> int:
    pack_file = repo / "knowledge" / "pack.json"
    if not pack_file.is_file():
        raise SystemExit("ratchet: missing knowledge/pack.json")
    pack = json.loads(pack_file.read_text(encoding="utf-8"))
    events = load_events(repo)
    missing, retire = [], []
    for item in pack.get("items", []):
        if item.get("status") != "active":
            continue
        of = item.get("originFailure")
        if not of:
            missing.append({"id": item.get("id"), "title": item.get("title", "")})
            continue
        sig = of.get("signature")
        activated = of.get("activatedAt") or item.get("activatedAt") or ""
        after = [e for e in events if e.get("signature") == sig and (not activated or e.get("capturedAt", "") > activated)]
        if item.get("enforcement") == "deterministic" and after:
            retire.append({"id": item.get("id"), "title": item.get("title", ""),
                           "signature": sig, "recurrencesAfterActivation": len(after),
                           "activatedAt": activated})
    clusters = []
    cf = repo / "knowledge" / "reviews" / "clusters.json"
    if cf.is_file():
        try:
            clusters = json.loads(cf.read_text(encoding="utf-8")).get("clusters", [])
        except json.JSONDecodeError:
            clusters = []
    out = {"ok": True, "activeRules": len([i for i in pack.get("items", []) if i.get("status") == "active"]),
           "missingOriginFailure": missing, "candidateRetire": retire,
           "duplicateClusters": len(clusters), "duplicateMembers": sum(len(c.get("members", [])) for c in clusters),
           "generatedAt": now()}
    d = repo / "knowledge" / "ratchet"
    d.mkdir(parents=True, exist_ok=True)
    (d / "report.json").write_text(json.dumps(out, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    lines = ["# Ratchet report", "",
             f"- Active rules: {out['activeRules']}",
             f"- Missing originFailure: {len(missing)}",
             f"- Candidate retire: {len(retire)}",
             f"- Duplicate cluster members: {out['duplicateMembers']}", "",
             "## Missing originFailure", ""]
    lines += [f"- {x['id']} — {x['title']}" for x in missing] or ["_None._"]
    lines += ["", "## Candidate retire (failure recurred after activation)", ""]
    lines += [f"- {x['id']} — {x['recurrencesAfterActivation']} recurrence(s) after {x['activatedAt']}" for x in retire] or ["_None._"]
    (d / "report.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    emit(out, args.json, f"ratchet: {len(missing)} missing origin, {len(retire)} candidate-retire")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("repo", nargs="?", default=".")
    sub = parser.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("capture")
    p.add_argument("--stage", required=True)
    p.add_argument("--command", required=True)
    p.add_argument("--log")
    p.add_argument("--exit-code", type=int, default=1)
    p.add_argument("--title")
    p.add_argument("--json", action="store_true")
    p = sub.add_parser("report")
    p.add_argument("--json", action="store_true")
    args = parser.parse_args()
    repo = Path(args.repo).resolve()
    return {"capture": cmd_capture, "report": cmd_report}[args.cmd](repo, args)


if __name__ == "__main__":
    sys.exit(main())
