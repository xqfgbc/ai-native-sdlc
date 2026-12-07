#!/usr/bin/env python3
"""cognition: one entry model for S1 (service) and S2 (project) knowledge.

S1 = scope=service, active locally; S2 = scope=project, proposed -> human sign-off.
MEMORY is the rendered view of active lesson/context entries, not a second store.
HANDOFF is a plain file (`sdlc handoff`), not a CognitionEntry.

Usage:
  sdlc cognition add --scope service|project --type constraint|skill|lesson|context \
    --statement "..." [--owner ...] [--source ...] [--enforcement advisory|deterministic]
  sdlc cognition list [--scope ...] [--status ...] [--json]
  sdlc cognition search <term> [--json]
  sdlc cognition verify <id> --owner <name> [--enforcement ...]
  sdlc cognition retire <id> --owner <name> --reason "..."
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

TYPES = ("constraint", "skill", "lesson", "context", "decision")
SCOPES = ("service", "project")


def now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def root() -> Path:
    p = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    return Path(p.stdout.strip()) if p.returncode == 0 else Path.cwd()


def slug(text: str) -> str:
    s = re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")[:48]
    return s or "entry"


def service_file(repo: Path) -> Path:
    return repo / ".sdlc" / "local-cognition.json"


def project_pack(repo: Path) -> Path:
    return repo / "knowledge" / "pack.json"


def emit(data, as_json: bool, message: str) -> None:
    print(json.dumps(data, ensure_ascii=False, sort_keys=True) if as_json else message)


def normalize_service(item: dict) -> dict:
    out = dict(item)
    out.setdefault("type", out.get("kind", "constraint"))
    out.setdefault("scope", "service")
    return out


def cmd_add(repo: Path, args) -> int:
    if args.scope == "service":
        if not service_file(repo).is_file():
            raise SystemExit("cognition: not a service repo (.sdlc/local-cognition.json missing)")
        script = repo / "scripts" / "local-cognition.sh"
        if not script.is_file():
            raise SystemExit("cognition: local-cognition.sh not found")
        problem = args.source or f"recorded by {args.owner or 'agent'}"
        cmd = ["bash", str(script), "add", "--kind", args.type, "--statement", args.statement,
               "--problem", problem, "--owner", args.owner or "", "--enforcement", args.enforcement,
               "--json"]
        for flag, value in (("--gate-type", args.gate_type), ("--gate-name", args.gate_name),
                            ("--gate-path", args.gate_path)):
            if value:
                cmd += [flag, value]
        p = subprocess.run(cmd, cwd=repo, capture_output=True, text=True)
        if p.returncode != 0:
            raise SystemExit(p.stderr.strip() or "cognition: local add failed")
        data = json.loads(p.stdout)
        emit({"ok": True, "scope": "service", "entry": data}, args.json,
             f"cognition: service {data.get('id')} active")
        return 0

    pack = project_pack(repo)
    if not pack.is_file():
        raise SystemExit("cognition: project scope requires knowledge/pack.json (run in the control plane)")
    pid = f"P-{slug(args.statement)}"
    prop = repo / "knowledge" / "proposals" / f"{pid}.json"
    prop.parent.mkdir(parents=True, exist_ok=True)
    if prop.is_file():
        raise SystemExit(f"cognition: proposal already exists: {prop}")
    data = {"apiVersion": "sdlc/v1", "kind": "KnowledgeProposal", "id": pid,
            "type": args.type, "scope": "project", "title": args.statement[:120],
            "statement": args.statement, "status": "proposed",
            "owner": args.owner or "", "source": args.source or "cognition-add",
            "provenance": [], "createdAt": now()}
    prop.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    emit({"ok": True, "scope": "project", "proposal": str(prop), "id": pid,
          "status": "proposed"}, args.json, f"cognition: project proposal {pid} (needs sign-off)")
    return 0


def cmd_list(repo: Path, args) -> int:
    items = []
    if args.scope in ("", "service") and service_file(repo).is_file():
        data = json.loads(service_file(repo).read_text(encoding="utf-8"))
        items += [normalize_service(x) for x in data.get("items", [])]
    if args.scope in ("", "project") and project_pack(repo).is_file():
        data = json.loads(project_pack(repo).read_text(encoding="utf-8"))
        items += data.get("items", [])
    if args.status:
        items = [x for x in items if x.get("status") == args.status]
    if args.json:
        print(json.dumps(items, ensure_ascii=False, sort_keys=True))
    else:
        for x in items:
            print(f"{x.get('id')}  {x.get('scope')}  {x.get('type', x.get('kind'))}  "
                  f"{x.get('status')}  {x.get('statement') or x.get('title')}")
    return 0


def cmd_search(repo: Path, args) -> int:
    term = args.term.lower()
    items = []
    if service_file(repo).is_file():
        data = json.loads(service_file(repo).read_text(encoding="utf-8"))
        items += [normalize_service(x) for x in data.get("items", [])]
    if project_pack(repo).is_file():
        data = json.loads(project_pack(repo).read_text(encoding="utf-8"))
        items += data.get("items", [])
    hits = [x for x in items if term in json.dumps(x, ensure_ascii=False).lower()]
    if args.json:
        print(json.dumps(hits, ensure_ascii=False, sort_keys=True))
    else:
        for x in hits:
            print(f"{x.get('id')}  {x.get('scope')}  {x.get('status')}  {x.get('statement') or x.get('title')}")
    return 0


def cmd_verify(repo: Path, args) -> int:
    if args.id.startswith("L-") or args.id.startswith("S1-"):
        data = json.loads(service_file(repo).read_text(encoding="utf-8"))
        item = next((x for x in data.get("items", []) if x.get("id") == args.id), None)
        if not item:
            raise SystemExit(f"cognition: {args.id} not found")
        item["status"] = "active"
        item["owner"] = args.owner
        service_file(repo).write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        emit({"ok": True, "id": args.id, "status": "active"}, args.json, f"cognition: {args.id} active")
        return 0
    script = repo / "scripts" / "promote-proposal.sh"
    if not script.is_file():
        raise SystemExit("cognition: promote-proposal.sh not found")
    cmd = ["bash", str(script), ".", args.id, args.owner, args.enforcement]
    p = subprocess.run(cmd, cwd=repo, capture_output=True, text=True)
    if p.returncode != 0:
        raise SystemExit(p.stderr.strip() or "cognition: promote failed")
    emit({"ok": True, "id": args.id, "status": "active"}, args.json,
         p.stdout.strip() or f"cognition: {args.id} active")
    return 0


def cmd_retire(repo: Path, args) -> int:
    if args.id.startswith("L-") or args.id.startswith("S1-"):
        script = repo / "scripts" / "local-cognition.sh"
        p = subprocess.run(["bash", str(script), "deprecate", args.id, "--json"], cwd=repo,
                           capture_output=True, text=True)
        if p.returncode != 0:
            raise SystemExit(p.stderr.strip() or "cognition: retire failed")
        emit({"ok": True, "id": args.id, "status": "deprecated"}, args.json, f"cognition: {args.id} deprecated")
        return 0
    script = repo / "scripts" / "retire-cognition.sh"
    if not script.is_file():
        raise SystemExit("cognition: retire-cognition.sh not found")
    p = subprocess.run(["bash", str(script), ".", args.id, args.owner, "--reason", args.reason],
                       cwd=repo, capture_output=True, text=True)
    if p.returncode != 0:
        raise SystemExit(p.stderr.strip() or "cognition: retire failed")
    emit({"ok": True, "id": args.id, "status": "retired"}, args.json, f"cognition: {args.id} retired")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("repo", nargs="?", default=".")
    sub = parser.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("add")
    p.add_argument("--scope", required=True, choices=SCOPES)
    p.add_argument("--type", required=True, choices=TYPES)
    p.add_argument("--statement", required=True)
    p.add_argument("--owner", default="")
    p.add_argument("--source", default="")
    p.add_argument("--enforcement", default="advisory", choices=["advisory", "deterministic"])
    p.add_argument("--gate-type", default="")
    p.add_argument("--gate-name", default="")
    p.add_argument("--gate-path", default="")
    p.add_argument("--json", action="store_true")
    p = sub.add_parser("list")
    p.add_argument("--scope", default="")
    p.add_argument("--status", default="")
    p.add_argument("--json", action="store_true")
    p = sub.add_parser("search")
    p.add_argument("term")
    p.add_argument("--json", action="store_true")
    p = sub.add_parser("verify")
    p.add_argument("id")
    p.add_argument("--owner", required=True)
    p.add_argument("--enforcement", default="advisory", choices=["advisory", "deterministic"])
    p.add_argument("--json", action="store_true")
    p = sub.add_parser("retire")
    p.add_argument("id")
    p.add_argument("--owner", required=True)
    p.add_argument("--reason", required=True)
    p.add_argument("--json", action="store_true")
    args = parser.parse_args()
    repo = root()
    os.chdir(repo)
    return {"add": cmd_add, "list": cmd_list, "search": cmd_search,
            "verify": cmd_verify, "retire": cmd_retire}[args.cmd](repo, args)


if __name__ == "__main__":
    sys.exit(main())
