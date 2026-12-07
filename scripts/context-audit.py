#!/usr/bin/env python3
"""context-audit: validate the context registry, freshness, trust and snapshot.

A registry entry is metadata, not content. It answers: which source is injected,
who owns it, its scope/precedence, how it loads, how long it stays fresh, and
whether it is trusted. The snapshot hash is recorded in agent-run reports so
metrics can be segmented by the exact context version.

Usage:
  scripts/context-audit.sh [repo] [--strict] [--json] [--snapshot] [--now ISO]
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path

REGISTRY_PATHS = ("sdlc/context-registry.json", "config/context-registry.json")
REQUIRED = ("id", "source", "owner", "scope", "precedence", "load", "ttlDays", "trust", "redaction")
SCOPES = ("project", "service")
LOADS = ("always", "on-demand")
TRUST = ("internal", "external")


def parse_time(value: str | None) -> datetime:
    if not value:
        return datetime.now(timezone.utc)
    try:
        return datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        raise SystemExit(f"context-audit: invalid --now: {value}")


def find_registry(repo: Path) -> Path | None:
    for rel in REGISTRY_PATHS:
        p = repo / rel
        if p.is_file():
            return p
    return None


def source_files(path: Path) -> list[Path]:
    if path.is_file():
        return [path]
    if path.is_dir():
        return sorted(p for p in path.rglob("*") if p.is_file())
    return []


def source_hash(path: Path) -> str:
    h = hashlib.sha256()
    for f in source_files(path):
        rel = str(f.relative_to(path)) if path.is_dir() else path.name
        h.update(rel.encode("utf-8"))
        h.update(b"\0")
        h.update(f.read_bytes())
        h.update(b"\0")
    return h.hexdigest()


def source_lines(path: Path) -> int:
    total = 0
    for f in source_files(path):
        try:
            total += len(f.read_text(encoding="utf-8", errors="ignore").splitlines())
        except OSError:
            pass
    return total


def source_age_days(path: Path, now: datetime) -> int:
    files = source_files(path)
    stamps = [f.stat().st_mtime for f in files] or [path.stat().st_mtime]
    newest = datetime.fromtimestamp(max(stamps), timezone.utc)
    return max(0, int((now - newest).total_seconds() // 86400))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("repo", nargs="?", default=".")
    parser.add_argument("--strict", action="store_true")
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--snapshot", action="store_true")
    parser.add_argument("--now")
    args = parser.parse_args()
    repo = Path(args.repo).resolve()
    now = parse_time(args.now)
    registry = find_registry(repo)
    if registry is None:
        msg = "context-audit: no sdlc/context-registry.json or config/context-registry.json"
        print(json.dumps({"ok": False, "errors": [msg]}) if args.json else msg, file=sys.stdout if args.json else sys.stderr)
        return 1
    try:
        data = json.loads(registry.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        print(json.dumps({"ok": False, "errors": [f"invalid registry: {exc}"]}) if args.json else f"context-audit: invalid registry: {exc}")
        return 1

    errors: list[str] = []
    warnings: list[str] = []
    if data.get("apiVersion") != "sdlc/v1" or data.get("kind") != "ContextRegistry":
        errors.append("registry must be apiVersion=sdlc/v1 kind=ContextRegistry")
    if not isinstance(data.get("entries"), list) or not data["entries"]:
        errors.append("registry.entries must be a non-empty array")
    budget = data.get("budget") or {}
    always_max = int(budget.get("alwaysMaxLines", 700))
    seen_ids: set[str] = set()
    seen_sources: set[str] = set()
    entries_out = []
    always_lines = 0
    context_hash = hashlib.sha256()
    context_hash.update(registry.read_bytes())
    context_hash.update(b"\0")
    control_plane = (repo / "loop" / "04-build" / "services.json").is_file()

    for i, entry in enumerate(data.get("entries") or []):
        if not isinstance(entry, dict):
            errors.append(f"entry {i} is not an object")
            continue
        missing = [k for k in REQUIRED if entry.get(k) in (None, "")]
        if missing:
            errors.append(f"entry {entry.get('id', i)} missing: {', '.join(missing)}")
            continue
        eid = str(entry["id"])
        if eid in seen_ids:
            errors.append(f"duplicate entry id: {eid}")
        seen_ids.add(eid)
        if entry["scope"] not in SCOPES:
            errors.append(f"{eid}: invalid scope {entry['scope']!r}")
        if entry["load"] not in LOADS:
            errors.append(f"{eid}: invalid load {entry['load']!r}")
        if entry["trust"] not in TRUST:
            errors.append(f"{eid}: invalid trust {entry['trust']!r}")
        if entry["trust"] == "external" and entry["load"] != "on-demand":
            errors.append(f"{eid}: external sources must be on-demand")
        if entry["trust"] == "external" and not entry.get("redaction"):
            errors.append(f"{eid}: external sources need a redaction policy")
        if control_plane and entry["scope"] == "service":
            errors.append(f"{eid}: service-scoped source cannot live in the project registry")
        if "local-cognition" in str(entry["source"]) and entry["scope"] != "service":
            errors.append(f"{eid}: S1 local cognition must be service-scoped")
        src = (repo / str(entry["source"])).resolve()
        try:
            src.relative_to(repo)
        except ValueError:
            errors.append(f"{eid}: source escapes the repository: {entry['source']}")
            continue
        if not src.exists():
            errors.append(f"{eid}: source not found: {entry['source']}")
            continue
        norm = str(src)
        if norm in seen_sources:
            errors.append(f"{eid}: duplicate source: {entry['source']}")
        seen_sources.add(norm)
        age = source_age_days(src, now)
        stale = age > int(entry["ttlDays"])
        if stale:
            warnings.append(f"{eid}: stale ({age}d > ttl {entry['ttlDays']}d)")
        if entry["load"] == "always":
            always_lines += source_lines(src)
        digest = source_hash(src)
        context_hash.update(eid.encode() + b"\0" + digest.encode() + b"\0")
        entries_out.append({"id": eid, "source": entry["source"], "owner": entry["owner"],
                            "scope": entry["scope"], "precedence": entry["precedence"],
                            "load": entry["load"], "trust": entry["trust"],
                            "ageDays": age, "stale": stale, "sha256": digest})
    if always_lines > always_max:
        warnings.append(f"always-loaded sources use {always_lines} lines > budget {always_max}")
    if args.strict:
        errors.extend(warnings)
    context_hash_hex = context_hash.hexdigest()
    version = f"v{data.get('version', '1')}-{context_hash_hex[:12]}"
    ok = not errors
    out = {"ok": ok, "strict": args.strict, "registry": str(registry.relative_to(repo)),
           "contextVersion": version, "contextHash": context_hash_hex,
           "alwaysLines": always_lines, "entries": entries_out,
           "errors": errors, "warnings": warnings}
    if args.json:
        print(json.dumps(out, ensure_ascii=False, sort_keys=True))
    else:
        print(f"context-audit: {'OK' if ok else 'FAILED'} ({len(entries_out)} sources, {len(warnings)} warning(s), context {version})")
        for e in errors:
            print(f"ERROR: {e}", file=sys.stderr)
        for w in warnings:
            print(f"WARN: {w}", file=sys.stderr)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
