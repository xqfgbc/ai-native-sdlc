#!/usr/bin/env python3
"""sdlc: one entrypoint for the framework's agent-facing operations.

The individual scripts remain the implementation and compatibility surface.
This dispatcher only maps `sdlc <domain> <action>` to them, preserving args
(including --json/--help) and the exit code.

Usage:
  sdlc --help
  sdlc task start|red|item|final|verify|status ...
  sdlc review record|status|verify ...
  sdlc accept add|check ...
  sdlc api validate|approve|verify|status ...
  sdlc bug create|start|red|fix|retest|close|commit|list|show|validate ...
  sdlc context audit|snapshot ...
  sdlc report score|archive|prune ...
  sdlc harness ...
  sdlc verify build|test|lint|itest|all|smoke
  sdlc gate list|claim|done|due|report ...
  sdlc cognition version|list|show|context ...
  sdlc push approve|verify ...
"""
from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path

# domain -> (script, interpreter: python|bash)
SIMPLE = {
    "task": ("agent-run.py", "python"),
    "review": ("review-record.py", "python"),
    "accept": ("acceptance.py", "python"),
    "api": ("api-contract.py", "python"),
    "bug": ("bug.py", "python"),
    "harness": ("harness-score.py", "python"),
    "verify": ("app-verify.sh", "bash"),
    "gate": ("gate-queue.sh", "bash"),
    "cognition": ("cognition-entry.sh", "bash"),
    "handoff": ("handoff.sh", "bash"),
}
SPECIAL = {
    ("context", "audit"): ("context-audit.py", "python", []),
    ("context", "snapshot"): ("context-audit.py", "python", ["--snapshot"]),
    ("report", "score"): ("harness-score.py", "python", []),
    ("report", "archive"): ("archive-reports.py", "python", []),
    ("report", "prune"): ("prune-local-reports.sh", "bash", []),
    ("push", "approve"): ("push-approval.py", "python", []),
    ("push", "verify"): ("push-approval.py", "python", []),
}

HELP = """sdlc — one entrypoint for SDLC operations

  task      agent-run-lite: start/red/item/final/verify/status
  review    review PASS bound to agent-run digest
  accept    acceptance evidence (AC/result/evidence)
  api       OpenAPI contract validate/approve/verify
  bug       bug lifecycle: create/start/red/fix/retest/close/commit
  context   context registry audit/snapshot
  report    score/archive/prune reports
  harness   harness scorecard (same as report score)
  verify    build/test/lint/itest/all/smoke
  gate      gate queue list/claim/done/due/report
  cognition add/list/search/verify/retire (service|project)
  handoff   write/read/list task handoff file
  push      human approval token approve/verify

Examples:
  sdlc task start --id x --paths "src/main/**"
  sdlc context audit --strict --json
  sdlc report score --json
  sdlc verify all
"""


def repo_root() -> Path:
    p = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    return Path(p.stdout.strip()) if p.returncode == 0 else Path.cwd()


def run(script: str, interp: str, prefix: list[str], rest: list[str]) -> int:
    root = repo_root()
    path = root / "scripts" / script
    if not path.is_file():
        print(f"sdlc: {script} not found in {root}/scripts; run this from a service/control-plane repo", file=sys.stderr)
        return 2
    cmd = (["python3", str(path), *prefix, *rest] if interp == "python"
           else ["bash", str(path), *prefix, *rest])
    return subprocess.run(cmd, cwd=root).returncode


def main() -> int:
    args = sys.argv[1:]
    if not args or args[0] in ("-h", "--help", "help"):
        print(HELP)
        return 0
    domain = args[0]
    rest = args[1:]
    if domain in SPECIAL:
        return run(*SPECIAL[domain], rest)
    if domain in ("context", "report", "push"):
        action = rest[0] if rest else ""
        key = (domain, action)
        if key in SPECIAL:
            return run(*SPECIAL[key], rest[1:])
        print(f"sdlc: {domain} needs one of: " + ", ".join(k[1] for k in SPECIAL if k[0] == domain), file=sys.stderr)
        return 2
    if domain not in SIMPLE:
        print(f"sdlc: unknown domain {domain!r}\n\n{HELP}", file=sys.stderr)
        return 2
    script, interp = SIMPLE[domain]
    return run(script, interp, [], rest)


if __name__ == "__main__":
    sys.exit(main())
