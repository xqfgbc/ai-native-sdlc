#!/usr/bin/env python3
"""review-record: bind a code-review verdict to the current agent-run digest.

High-risk changes (auth, money, DB migration, cross-service clients, prod
config) need a current review PASS. A PASS is valid only for the exact
agent-run `report.json` digest; any code change invalidates it.

State: .sdlc/review/<task>/reviews.jsonl (append-only) + latest.json.
Review policy: sdlc/review-policy.json (optional; defaults below).

Usage:
  scripts/review-record.sh record --task <id> --verdict PASS|FAIL|BLOCKED \
    --reviewer <name> --author <name> --independent \
    --checks '{"files-symbols":"verified","method-logic":"verified",
               "design-requirements":"verified","refactoring":"verified"}'
  scripts/review-record.sh status --task <id> [--json]
  scripts/review-record.sh verify --task <id> [--json]
"""
from __future__ import annotations

import argparse
import fnmatch
import json
import os
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

API = "sdlc/v1"
GROUPS = ("files-symbols", "method-logic", "design-requirements", "refactoring")
DEFAULT_HIGH_RISK = (
    "**/security/**", "**/auth/**", "**/db/migration/**", "**/migration/**",
    "**/payment/**", "**/billing/**", "**/money/**", "**/client/**",
    "**/application-prod*.yml", "**/application-prod*.yaml",
    "**/application-production*.yml", "**/application-production*.yaml",
)


def now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def repo_root() -> Path:
    p = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    if p.returncode != 0:
        raise SystemExit("review-record: not inside a git repository")
    return Path(p.stdout.strip())


def load_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def task_dir(repo: Path, task: str) -> Path:
    return repo / ".sdlc" / "review" / task


def report_of(repo: Path, task: str) -> dict | None:
    f = repo / ".sdlc" / "run" / task / "report.json"
    return load_json(f) if f.is_file() else None


def high_risk_paths(repo: Path, files: list[str]) -> list[str]:
    policy = repo / "sdlc" / "review-policy.json"
    patterns = list(DEFAULT_HIGH_RISK)
    if policy.is_file():
        try:
            patterns = list(load_json(policy).get("highRiskPaths") or patterns)
        except (OSError, json.JSONDecodeError):
            pass
    return [f for f in files if any(fnmatch.fnmatch(f, p) for p in patterns)]


def records(repo: Path, task: str) -> list[dict]:
    f = task_dir(repo, task) / "reviews.jsonl"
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


def current_record(repo: Path, task: str, digest: str) -> dict | None:
    for rec in reversed(records(repo, task)):
        if rec.get("digest") == digest:
            return rec
    return None


def count_fail(repo: Path, task: str, digest: str) -> int:
    return sum(1 for r in records(repo, task) if r.get("digest") == digest and r.get("verdict") == "FAIL")


def write_record(repo: Path, task: str, rec: dict) -> None:
    d = task_dir(repo, task)
    d.mkdir(parents=True, exist_ok=True)
    with open(d / "reviews.jsonl", "a", encoding="utf-8") as fh:
        fh.write(json.dumps(rec, ensure_ascii=False, sort_keys=True) + "\n")
    (d / "latest.json").write_text(json.dumps(rec, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def emit(data: dict, as_json: bool, message: str) -> None:
    if as_json:
        print(json.dumps(data, ensure_ascii=False, sort_keys=True))
    else:
        print(message)


def cmd_record(repo: Path, args) -> int:
    report = report_of(repo, args.task)
    if report is None:
        raise SystemExit(f"review-record: no agent-run report for {args.task} (run 'agent-run final' first)")
    digest = report.get("digest") or ""
    if args.verdict == "PASS" and report.get("status") != "passed":
        raise SystemExit("review-record: PASS requires a passed agent-run report")
    if args.verdict == "PASS":
        if not args.independent:
            raise SystemExit("review-record: PASS requires --independent (reviewer must be a separate session/agent)")
        if not args.author:
            raise SystemExit("review-record: PASS requires --author so self-review can be rejected")
        if args.reviewer == args.author:
            raise SystemExit("review-record: author and reviewer must differ")
        checks = args.checks or {}
        missing = [g for g in GROUPS if checks.get(g) not in ("verified", "not-applicable")]
        if missing:
            raise SystemExit("review-record: PASS requires all four groups verified/not-applicable: " + ", ".join(missing))
    prior = [r for r in records(repo, args.task) if r.get("digest") == digest]
    if any(r.get("verdict") == "PASS" for r in prior):
        raise SystemExit("review-record: this digest already has a PASS; rerun agent-run final after changes")
    fails = count_fail(repo, args.task, digest)
    if args.verdict == "FAIL" and fails >= 5:
        raise SystemExit("review-record: FAIL budget exhausted (5); hand off to a human")
    rec = {
        "apiVersion": API, "kind": "ReviewRecord", "taskId": args.task,
        "digest": digest, "verdict": args.verdict,
        "reviewer": args.reviewer, "author": args.author or "",
        "independent": bool(args.independent),
        "host": args.host or "", "model": args.model or "",
        "checks": args.checks or {}, "note": args.note or "",
        "highRisk": high_risk_paths(repo, report.get("changedFiles") or []),
        "createdAt": now(), "sequence": len(records(repo, args.task)) + 1,
    }
    write_record(repo, args.task, rec)
    emit({"ok": True, "record": rec}, args.json,
         f"review-record: {args.verdict} for {args.task} @ {digest[:12]}")
    return 0


def cmd_status(repo: Path, args) -> int:
    report = report_of(repo, args.task)
    if report is None:
        emit({"ok": True, "required": False, "reason": "no agent-run report"},
             args.json, "review-record: no agent-run report")
        return 0
    digest = report.get("digest") or ""
    risk = high_risk_paths(repo, report.get("changedFiles") or [])
    latest = current_record(repo, args.task, digest)
    data = {
        "ok": True, "required": bool(risk), "digest": digest,
        "highRisk": risk, "latest": latest, "fails": count_fail(repo, args.task, digest),
        "pass": bool(latest and latest.get("verdict") == "PASS"),
    }
    emit(data, args.json,
         f"review-record: {args.task} required={bool(risk)} pass={data['pass']} fails={data['fails']}")
    return 0


def cmd_verify(repo: Path, args) -> int:
    report = report_of(repo, args.task)
    if report is None:
        emit({"ok": True, "required": False, "reasons": ["no agent-run report"]},
             args.json, "review-record: no agent-run report (agent-run gate applies)")
        return 0
    digest = report.get("digest") or ""
    risk = high_risk_paths(repo, report.get("changedFiles") or [])
    reasons: list[str] = []
    agent = repo / "scripts" / "agent-run.py"
    if agent.is_file():
        p = subprocess.run([sys.executable, str(agent), "verify", "--id", args.task],
                           cwd=repo, capture_output=True, text=True)
        if p.returncode != 0:
            reasons.append("agent-run report is missing or stale")
    if risk:
        latest = current_record(repo, args.task, digest)
        if not latest:
            reasons.append("high-risk change has no review record for the current digest")
        elif latest.get("verdict") != "PASS":
            reasons.append(f"latest review verdict is {latest.get('verdict')}, not PASS")
        # A PASS for an older digest is intentionally invisible: the digest is the binding.
    ok = not reasons
    emit({"ok": ok, "required": bool(risk), "digest": digest,
          "highRisk": risk, "reasons": reasons}, args.json,
         f"review-record: {args.task} ok" if ok else "review-record: " + "; ".join(reasons))
    return 0 if ok else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)

    def common(p):
        p.add_argument("--task", required=True)
        p.add_argument("--json", action="store_true")

    p = sub.add_parser("record")
    common(p)
    p.add_argument("--verdict", required=True, choices=["PASS", "FAIL", "BLOCKED"])
    p.add_argument("--reviewer", required=True)
    p.add_argument("--author")
    p.add_argument("--independent", action="store_true")
    p.add_argument("--host")
    p.add_argument("--model")
    p.add_argument("--checks", help="JSON object: {group: verified|defect|unverified|not-applicable}")
    p.add_argument("--note")

    common(sub.add_parser("status"))
    common(sub.add_parser("verify"))

    args = parser.parse_args()
    if getattr(args, "checks", None):
        try:
            args.checks = json.loads(args.checks)
        except json.JSONDecodeError as exc:
            raise SystemExit(f"review-record: --checks is not valid JSON: {exc}")
    repo = repo_root()
    os.chdir(repo)
    return {"record": cmd_record, "status": cmd_status, "verify": cmd_verify}[args.cmd](repo, args)


if __name__ == "__main__":
    sys.exit(main())
