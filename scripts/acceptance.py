#!/usr/bin/env python3
"""acceptance: minimal AC -> case -> actual result -> evidence contract.

This is deliberately smaller than a full QA phase suite. High-risk changes must
record acceptance evidence bound to the agent-run digest; low-risk changes do not.

Usage:
  scripts/acceptance.sh add --task <id> --ac AC-1 --case "..." \
    --expected "..." --actual "..." --evidence "output or path" [--publish]
  scripts/acceptance.sh check --task <id> [--json]
  scripts/acceptance.sh check --report sdlc/evidence/<task>/report.json \
    --file sdlc/evidence/<task>/acceptance.json [--json]
"""
from __future__ import annotations

import argparse
import fnmatch
import hashlib
import json
import os
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

API = "sdlc/v1"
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
        raise SystemExit("acceptance: not inside a git repository")
    return Path(p.stdout.strip())


def sha_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def sha_text(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def report_of(repo: Path, task: str) -> dict | None:
    f = repo / ".sdlc" / "run" / task / "report.json"
    return json.loads(f.read_text(encoding="utf-8")) if f.is_file() else None


def high_risk(repo: Path, files: list[str]) -> list[str]:
    policy = repo / "sdlc" / "review-policy.json"
    patterns = list(DEFAULT_HIGH_RISK)
    if policy.is_file():
        try:
            patterns = list(json.loads(policy.read_text(encoding="utf-8")).get("highRiskPaths") or patterns)
        except (OSError, json.JSONDecodeError):
            pass
    return [f for f in files if any(fnmatch.fnmatch(f, p) for p in patterns)]


def store_path(repo: Path, task: str) -> Path:
    return repo / ".sdlc" / "acceptance" / f"{task}.json"


def emit(data: dict, as_json: bool, message: str) -> None:
    if as_json:
        print(json.dumps(data, ensure_ascii=False, sort_keys=True))
    else:
        print(message)


def evidence_sha(repo: Path, evidence: str) -> str:
    p = Path(evidence)
    if not p.is_absolute():
        p = repo / p
    return sha_file(p) if p.is_file() else sha_text(evidence)


def cmd_add(repo: Path, args) -> int:
    report = report_of(repo, args.task)
    if report is None or report.get("status") != "passed":
        raise SystemExit("acceptance: a passed agent-run report is required first")
    if args.status not in ("passed", "failed", "blocked"):
        raise SystemExit("acceptance: --status must be passed|failed|blocked")
    for name in ("ac", "case", "expected", "actual", "evidence"):
        if not getattr(args, name):
            raise SystemExit(f"acceptance: --{name} is required")
    f = store_path(repo, args.task)
    data = {"apiVersion": API, "kind": "AcceptanceEvidence", "taskId": args.task,
            "digest": report.get("digest") or "", "cases": [],
            "createdAt": now()}
    if f.is_file():
        try:
            data = json.loads(f.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            pass
    data["digest"] = report.get("digest") or data.get("digest", "")
    data["cases"].append({
        "ac": args.ac, "case": args.case, "expected": args.expected,
        "actual": args.actual, "evidence": args.evidence,
        "evidenceSha256": evidence_sha(repo, args.evidence),
        "status": args.status, "recordedAt": now(),
    })
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    if args.publish:
        ev = repo / "sdlc" / "evidence" / args.task
        ev.mkdir(parents=True, exist_ok=True)
        (ev / "acceptance.json").write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    emit({"ok": True, "file": str(f), "cases": len(data["cases"]), "published": bool(args.publish)},
         args.json, f"acceptance: recorded {args.ac} ({len(data['cases'])} case(s))")
    return 0


def cmd_check(repo: Path, args) -> int:
    if args.report:
        rf = Path(args.report)
        if not rf.is_file():
            emit({"ok": False, "reasons": [f"report not found: {rf}"]}, args.json, "acceptance: report not found")
            return 1
        report = json.loads(rf.read_text(encoding="utf-8"))
        af = Path(args.file) if args.file else rf.parent / "acceptance.json"
    else:
        if not args.task:
            raise SystemExit("acceptance: check needs --task or --report")
        report = report_of(repo, args.task)
        if report is None:
            emit({"ok": True, "required": False, "reasons": ["no agent-run report"]},
                 args.json, "acceptance: no agent-run report")
            return 0
        af = store_path(repo, args.task)
    risk = high_risk(repo, report.get("changedFiles") or [])
    if not risk:
        emit({"ok": True, "required": False, "reasons": []}, args.json,
             "acceptance: no high-risk change")
        return 0
    reasons: list[str] = []
    agent = repo / "scripts" / "agent-run.py"
    if agent.is_file() and not args.report:
        p = subprocess.run([sys.executable, str(agent), "verify", "--id", args.task],
                           cwd=repo, capture_output=True, text=True)
        if p.returncode != 0:
            reasons.append("agent-run report is missing or stale")
    if not af.is_file():
        reasons.append("high-risk change has no acceptance evidence")
    else:
        try:
            data = json.loads(af.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            data = {}
            reasons.append("acceptance evidence is not valid JSON")
        if data.get("digest") != report.get("digest"):
            reasons.append("acceptance evidence is for a different agent-run digest")
        cases = data.get("cases") or []
        if not cases:
            reasons.append("acceptance evidence has no cases")
        for i, case in enumerate(cases):
            for field in ("ac", "case", "expected", "actual", "evidence", "evidenceSha256"):
                if not case.get(field):
                    reasons.append(f"case {i + 1} missing {field}")
            if case.get("status") != "passed":
                reasons.append(f"case {i + 1} status is {case.get('status')!r}, not passed")
            if case.get("evidenceSha256") and evidence_sha(repo, str(case.get("evidence"))) != case.get("evidenceSha256"):
                reasons.append(f"case {i + 1} evidence changed")
    ok = not reasons
    emit({"ok": ok, "required": True, "highRisk": risk, "reasons": reasons}, args.json,
         "acceptance: ok" if ok else "acceptance: " + "; ".join(reasons))
    return 0 if ok else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("add")
    p.add_argument("--task", required=True)
    p.add_argument("--ac", required=True)
    p.add_argument("--case", required=True)
    p.add_argument("--expected", required=True)
    p.add_argument("--actual", required=True)
    p.add_argument("--evidence", required=True)
    p.add_argument("--status", default="passed")
    p.add_argument("--publish", action="store_true")
    p.add_argument("--json", action="store_true")
    for name in ("check", "verify"):
        p = sub.add_parser(name)
        p.add_argument("--task")
        p.add_argument("--report")
        p.add_argument("--file")
        p.add_argument("--json", action="store_true")
    args = parser.parse_args()
    repo = repo_root()
    os.chdir(repo)
    return {"add": cmd_add, "check": cmd_check, "verify": cmd_check}[args.cmd](repo, args)


if __name__ == "__main__":
    sys.exit(main())
