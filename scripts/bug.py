#!/usr/bin/env python3
"""bug: a small, file-backed bug lifecycle with red/retest evidence.

States: backlog -> in_progress -> ready_for_test -> fixed -> closed.
A fix requires red-test evidence; closing requires a passed retest. A failed
retest closes the original with a reason and creates a follow-up bug.

Usage:
  scripts/bug.sh create --id BUG-123 --title "..." [--severity P2]
  scripts/bug.sh start --id BUG-123
  scripts/bug.sh red --id BUG-123 --command "./gradlew test --tests '*X'"
  scripts/bug.sh fix --id BUG-123 [--commit <sha>]
  scripts/bug.sh retest --id BUG-123 --command "./gradlew test --tests '*X'"
  scripts/bug.sh close --id BUG-123 --reason "verified in dev"
  scripts/bug.sh list [--json] | show --id BUG-123 [--json] | validate [--json]
"""
from __future__ import annotations

import argparse
import fnmatch
import hashlib
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

API = "sdlc/v1"
STATES = ("backlog", "in_progress", "ready_for_test", "fixed", "closed")
COMPILE = re.compile(r"cannot find symbol|compilation failure|compilation failed|package .* does not exist", re.I)
ASSERTION = re.compile(r"AssertionError|AssertionFailedError|Assertion failed|expected[: ]|FAILED", re.I)


def now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def root() -> Path:
    p = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    if p.returncode != 0:
        raise SystemExit("bug: not inside a git repository")
    return Path(p.stdout.strip())


def bug_dir(repo: Path, bug_id: str) -> Path:
    if not re.fullmatch(r"[A-Za-z0-9._-]+", bug_id):
        raise SystemExit("bug: invalid id")
    return repo / "sdlc" / "bugs" / bug_id


def load(repo: Path, bug_id: str) -> dict:
    f = bug_dir(repo, bug_id) / "bug.json"
    if not f.is_file():
        raise SystemExit(f"bug: {bug_id} not found")
    return json.loads(f.read_text(encoding="utf-8"))


def save(repo: Path, bug: dict) -> None:
    d = bug_dir(repo, bug["id"])
    d.mkdir(parents=True, exist_ok=True)
    bug["updatedAt"] = now()
    (d / "bug.json").write_text(json.dumps(bug, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def emit(data, as_json: bool, message: str) -> None:
    print(json.dumps(data, ensure_ascii=False, sort_keys=True) if as_json else message)


def transition(bug: dict, status: str, action: str, note: str = "") -> None:
    bug["status"] = status
    bug.setdefault("history", []).append({"at": now(), "status": status, "action": action, "note": note})


def run(cmd: str, repo: Path) -> tuple[int, str]:
    p = subprocess.run(cmd, shell=True, cwd=repo, capture_output=True, text=True)
    return p.returncode, (p.stdout or "") + (p.stderr or "")


def sha(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8", "replace")).hexdigest()


def cmd_create(repo: Path, args) -> int:
    d = bug_dir(repo, args.id)
    if (d / "bug.json").is_file():
        raise SystemExit(f"bug: {args.id} already exists")
    bug = {"apiVersion": API, "kind": "Bug", "id": args.id, "title": args.title,
           "severity": args.severity, "status": "backlog", "createdAt": now(),
           "updatedAt": now(), "history": []}
    save(repo, bug)
    emit({"ok": True, "bug": bug}, args.json, f"bug: created {args.id} (backlog)")
    return 0


def cmd_start(repo: Path, args) -> int:
    bug = load(repo, args.id)
    if bug["status"] not in ("backlog", "in_progress"):
        raise SystemExit(f"bug: cannot start from {bug['status']}")
    transition(bug, "in_progress", "start")
    save(repo, bug)
    emit({"ok": True, "status": bug["status"]}, args.json, f"bug: {args.id} in_progress")
    return 0


def cmd_red(repo: Path, args) -> int:
    bug = load(repo, args.id)
    if bug["status"] != "in_progress":
        raise SystemExit("bug: red evidence is recorded while in_progress")
    rc, out = run(args.command, repo)
    if rc == 0:
        raise SystemExit("bug: red command passed; the test must fail first")
    if COMPILE.search(out):
        raise SystemExit("bug: red failure is a compile/import error, not an assertion")
    if not ASSERTION.search(out):
        raise SystemExit("bug: no assertion failure detected in red output")
    bug["red"] = {"command": args.command, "exitCode": rc, "outputSha256": sha(out),
                  "recordedAt": now()}
    transition(bug, "in_progress", "red", args.command)
    save(repo, bug)
    emit({"ok": True, "red": bug["red"]}, args.json, f"bug: recorded red evidence for {args.id}")
    return 0


def cmd_fix(repo: Path, args) -> int:
    bug = load(repo, args.id)
    if bug["status"] != "in_progress":
        raise SystemExit(f"bug: fix requires in_progress, got {bug['status']}")
    if not bug.get("red"):
        raise SystemExit("bug: fix requires red-test evidence first")
    commit = args.commit or subprocess.run(["git", "rev-parse", "HEAD"], cwd=repo,
                                           capture_output=True, text=True).stdout.strip()
    bug["fix"] = {"commit": commit, "recordedAt": now()}
    transition(bug, "ready_for_test", "fix", commit)
    save(repo, bug)
    emit({"ok": True, "status": bug["status"]}, args.json, f"bug: {args.id} ready_for_test")
    return 0


def cmd_retest(repo: Path, args) -> int:
    bug = load(repo, args.id)
    if bug["status"] != "ready_for_test":
        raise SystemExit(f"bug: retest requires ready_for_test, got {bug['status']}")
    rc, out = run(args.command, repo)
    result = "passed" if rc == 0 else "failed"
    bug["retest"] = {"command": args.command, "exitCode": rc, "result": result,
                     "outputSha256": sha(out), "recordedAt": now()}
    if rc == 0:
        transition(bug, "fixed", "retest", "passed")
        save(repo, bug)
        emit({"ok": True, "status": "fixed", "retest": bug["retest"]}, args.json,
             f"bug: {args.id} fixed (retest passed)")
        return 0
    # Failed retest: close the original and create a follow-up from this one.
    follow_id = f"{args.id}-R2"
    n = 2
    while (bug_dir(repo, follow_id) / "bug.json").is_file():
        n += 1
        follow_id = f"{args.id}-R{n}"
    transition(bug, "closed", "retest", f"retest failed; follow-up {follow_id}")
    bug["closedReason"] = f"retest failed; follow-up {follow_id}"
    bug["followUpBug"] = follow_id
    save(repo, bug)
    follow = {"apiVersion": API, "kind": "Bug", "id": follow_id, "title": bug["title"],
              "severity": bug.get("severity", "P2"), "status": "backlog", "source": "retest",
              "parentBug": args.id, "createdAt": now(), "updatedAt": now(), "history": []}
    save(repo, follow)
    emit({"ok": False, "status": "closed", "followUpBug": follow_id, "retest": bug["retest"]},
         args.json, f"bug: retest failed; {args.id} closed, created {follow_id}")
    return 1


def cmd_close(repo: Path, args) -> int:
    bug = load(repo, args.id)
    if bug["status"] == "closed":
        emit({"ok": True, "status": "closed"}, args.json, f"bug: {args.id} already closed")
        return 0
    if not bug.get("retest") or bug["retest"].get("result") != "passed":
        raise SystemExit("bug: close requires a passed retest")
    transition(bug, "closed", "close", args.reason)
    bug["closedReason"] = args.reason
    save(repo, bug)
    emit({"ok": True, "status": "closed"}, args.json, f"bug: {args.id} closed")
    return 0


def cmd_commit(repo: Path, args) -> int:
    bug = load(repo, args.id)
    allowed = [f"sdlc/bugs/{args.id}/**", "sdlc/bugs/index.*"]
    allowed.extend(g.strip() for g in (args.paths or "").split(",") if g.strip())
    # Stage the bug's own directory and any explicitly declared paths.
    subprocess.run(["git", "add", "-A", "--", f"sdlc/bugs/{args.id}"], cwd=repo, check=True)
    if args.paths:
        for pattern in allowed[2:]:
            subprocess.run(["git", "add", "-A", "--", f":(glob){pattern}"], cwd=repo, check=False)
    staged = subprocess.run(["git", "diff", "--cached", "--name-only"], cwd=repo,
                            capture_output=True, text=True).stdout.splitlines()
    outside = [f for f in staged if not any(fnmatch.fnmatch(f, g) for g in allowed)]
    if outside:
        raise SystemExit("bug-commit: staged files outside the bug scope: " + ", ".join(outside))
    if not staged:
        raise SystemExit("bug-commit: nothing staged for the bug")
    message = args.message or f"[AI-Agent] #{args.id} fix: {bug.get('title', args.id)}"
    if f"#{args.id}" not in message:
        raise SystemExit("bug-commit: message must contain #" + args.id)
    p = subprocess.run(["git", "commit", "-m", message], cwd=repo, capture_output=True, text=True)
    if p.returncode != 0:
        raise SystemExit("bug-commit: git commit failed: " + (p.stderr or p.stdout))
    sha = subprocess.run(["git", "rev-parse", "HEAD"], cwd=repo, capture_output=True, text=True).stdout.strip()
    emit({"ok": True, "id": args.id, "commit": sha, "files": staged, "message": message},
         args.json, f"bug-commit: {args.id} committed {sha[:12]}")
    return 0


def cmd_list(repo: Path, args) -> int:
    base = repo / "sdlc" / "bugs"
    bugs = []
    if base.is_dir():
        for f in sorted(base.glob("*/bug.json")):
            try:
                bugs.append(json.loads(f.read_text(encoding="utf-8")))
            except json.JSONDecodeError:
                continue
    if args.json:
        print(json.dumps({"ok": True, "bugs": bugs}, ensure_ascii=False, sort_keys=True))
    else:
        for b in bugs:
            print(f"{b.get('id')}  {b.get('status')}  {b.get('title', '')}")
    return 0


def cmd_show(repo: Path, args) -> int:
    bug = load(repo, args.id)
    emit({"ok": True, "bug": bug}, args.json, json.dumps(bug, indent=2, ensure_ascii=False))
    return 0


def cmd_validate(repo: Path, args) -> int:
    errors = []
    base = repo / "sdlc" / "bugs"
    for f in sorted(base.glob("*/bug.json")) if base.is_dir() else []:
        try:
            b = json.loads(f.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            errors.append(f"{f}: {exc}")
            continue
        for field in ("apiVersion", "kind", "id", "title", "status"):
            if not b.get(field):
                errors.append(f"{f}: missing {field}")
        if b.get("status") not in STATES:
            errors.append(f"{f}: invalid status {b.get('status')!r}")
        if b.get("status") == "ready_for_test" and not b.get("red"):
            errors.append(f"{f}: ready_for_test without red evidence")
        if b.get("status") == "closed":
            retest = b.get("retest") or {}
            if retest.get("result") != "passed" and not b.get("followUpBug"):
                errors.append(f"{f}: closed without passed retest or follow-up")
    ok = not errors
    emit({"ok": ok, "errors": errors}, args.json, "bug: valid" if ok else "bug: " + "; ".join(errors))
    return 0 if ok else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)

    def common(p, required=True):
        p.add_argument("--id", required=required)
        p.add_argument("--json", action="store_true")

    p = sub.add_parser("create"); common(p)
    p.add_argument("--title", required=True)
    p.add_argument("--severity", default="P2")
    p = sub.add_parser("start"); common(p)
    p = sub.add_parser("red"); common(p)
    p.add_argument("--command", required=True)
    p = sub.add_parser("fix"); common(p)
    p.add_argument("--commit")
    p = sub.add_parser("retest"); common(p)
    p.add_argument("--command", required=True)
    p = sub.add_parser("close"); common(p)
    p.add_argument("--reason", required=True)
    p = sub.add_parser("commit"); common(p)
    p.add_argument("--paths", help="extra comma-separated globs for the fix")
    p.add_argument("--message")
    p = sub.add_parser("list"); p.add_argument("--json", action="store_true")
    p = sub.add_parser("show"); common(p)
    p = sub.add_parser("validate"); p.add_argument("--json", action="store_true")

    args = parser.parse_args()
    repo = root()
    os.chdir(repo)
    return {
        "create": cmd_create, "start": cmd_start, "red": cmd_red, "fix": cmd_fix,
        "retest": cmd_retest, "close": cmd_close, "commit": cmd_commit, "list": cmd_list,
        "show": cmd_show, "validate": cmd_validate,
    }[args.cmd](repo, args)


if __name__ == "__main__":
    sys.exit(main())
