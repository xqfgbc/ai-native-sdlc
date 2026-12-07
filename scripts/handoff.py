#!/usr/bin/env python3
"""handoff: task state, not a CognitionEntry.

HANDOFF.md is a plain file so a fresh session can resume quickly. It is
auto-writable, overwritten per task, and never sent through review or pack sync.

Usage:
  sdlc handoff write --task <id> [--done ...] [--next ...] [--blocked ...] [--commands ...] [--evidence ...]
  sdlc handoff read [--task <id>] [--json]
  sdlc handoff list [--json]
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path


def now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def root() -> Path:
    p = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    return Path(p.stdout.strip()) if p.returncode == 0 else Path.cwd()


def handoff_dir(repo: Path) -> Path:
    return repo / "sdlc" / "handoff"


def render(task: str, args) -> str:
    def block(title: str, value: str | None) -> str:
        return f"## {title}\n\n{value.strip() if value else '无。'}\n"
    return "\n".join([
        f"# HANDOFF — {task}", "",
        f"> Updated: {now()}", "",
        block("Done", args.done),
        block("Next", args.next),
        block("Blocked", args.blocked),
        block("Commands", args.commands),
        block("Evidence", args.evidence),
    ])


def cmd_write(repo: Path, args) -> int:
    text = render(args.task, args)
    d = handoff_dir(repo)
    d.mkdir(parents=True, exist_ok=True)
    (d / f"{args.task}.md").write_text(text, encoding="utf-8")
    (repo / "HANDOFF.md").write_text(text, encoding="utf-8")
    print(json.dumps({"ok": True, "task": args.task, "file": str(d / f"{args.task}.md")}, sort_keys=True)
          if args.json else f"handoff: wrote {args.task}")
    return 0


def cmd_read(repo: Path, args) -> int:
    path = handoff_dir(repo) / f"{args.task}.md" if args.task else repo / "HANDOFF.md"
    if not path.is_file():
        raise SystemExit(f"handoff: not found: {path}")
    text = path.read_text(encoding="utf-8")
    if args.json:
        print(json.dumps({"ok": True, "file": str(path), "text": text}, sort_keys=True))
    else:
        print(text)
    return 0


def cmd_list(repo: Path, args) -> int:
    files = sorted(handoff_dir(repo).glob("*.md")) if handoff_dir(repo).is_dir() else []
    if args.json:
        print(json.dumps([{"task": f.stem, "file": str(f)} for f in files], sort_keys=True))
    else:
        for f in files:
            print(f"{f.stem}\t{f}")
    return 0


def cmd_auto(repo: Path, args) -> int:
    path = handoff_dir(repo) / f"{args.task}.md"
    if path.is_file():
        return 0
    args.done = f"agent-run final: {args.status}"
    args.next = "review PASS, acceptance evidence, commit, push approval"
    args.blocked = None
    args.commands = "bash scripts/sdlc task verify --id " + args.task
    args.evidence = args.report or ""
    return cmd_write(repo, args)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("write")
    p.add_argument("--task", required=True)
    for flag in ("done", "next", "blocked", "commands", "evidence"):
        p.add_argument(f"--{flag}")
    p.add_argument("--json", action="store_true")
    p = sub.add_parser("read")
    p.add_argument("--task")
    p.add_argument("--json", action="store_true")
    p = sub.add_parser("list")
    p.add_argument("--json", action="store_true")
    p = sub.add_parser("auto")
    p.add_argument("--task", required=True)
    p.add_argument("--status", default="passed")
    p.add_argument("--report")
    p.add_argument("--json", action="store_true")
    args = parser.parse_args()
    repo = root()
    return {"write": cmd_write, "read": cmd_read, "list": cmd_list, "auto": cmd_auto}[args.cmd](repo, args)


if __name__ == "__main__":
    sys.exit(main())
