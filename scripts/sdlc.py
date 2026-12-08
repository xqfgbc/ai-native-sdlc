#!/usr/bin/env python3
"""sdlc: one entrypoint for the framework's agent-facing operations.

The individual scripts remain the implementation and compatibility surface.
This dispatcher only maps `sdlc <domain> <action>` to them, preserving args
(including --json/--help) and the exit code.

Domains are only advertised when their target script is shipped in this repo.
A service repo does not get the control-plane gate queue, so `gate` is absent
there instead of failing at runtime.

Usage:
  sdlc --help
  sdlc --list-domains [--json]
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

import json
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
    # push-approval.py takes the action as a positional subcommand, so the
    # dispatcher must pass it through instead of stripping it.
    ("push", "approve"): ("push-approval.py", "python", ["approve"]),
    ("push", "verify"): ("push-approval.py", "python", ["verify"]),
}

DOMAIN_HELP = [
    ("task", "agent-run-lite: start/red/item/final/verify/status"),
    ("review", "review PASS bound to agent-run digest"),
    ("accept", "acceptance evidence (AC/result/evidence)"),
    ("api", "OpenAPI contract validate/approve/verify"),
    ("bug", "bug lifecycle: create/start/red/fix/retest/close/commit"),
    ("context", "context registry audit/snapshot"),
    ("report", "score/archive/prune reports"),
    ("harness", "harness scorecard (same as report score)"),
    ("verify", "build/test/lint/itest/all/smoke"),
    ("gate", "gate queue list/claim/done/due/report"),
    ("cognition", "add/list/search/verify/retire (service|project)"),
    ("handoff", "write/read/list task handoff file"),
    ("push", "human approval token approve/verify"),
]

UNAVAILABLE_HINT = {
    "gate": "gate needs gate-queue.sh (control-plane only); "
            "in a service repo use scripts/gate.sh for the local change gate",
}


def repo_root() -> Path:
    p = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    return Path(p.stdout.strip()) if p.returncode == 0 else Path.cwd()


def required_scripts(domain: str) -> set[str]:
    if domain in SIMPLE:
        return {SIMPLE[domain][0]}
    return {spec[0] for (d, _), spec in SPECIAL.items() if d == domain}


def missing_scripts(root: Path, domain: str) -> list[str]:
    return sorted(s for s in required_scripts(domain) if not (root / "scripts" / s).is_file())


def domain_report(root: Path) -> list[dict]:
    report = []
    for domain, _ in DOMAIN_HELP:
        missing = missing_scripts(root, domain)
        report.append({
            "name": domain,
            "scripts": sorted(required_scripts(domain)),
            "available": not missing,
            "missing": missing,
        })
    return report


def help_text(root: Path) -> str:
    lines = ["sdlc — one entrypoint for SDLC operations", ""]
    for domain, desc in DOMAIN_HELP:
        if missing_scripts(root, domain):
            continue
        lines.append(f"  {domain:<10}{desc}")
    lines += [
        "",
        "Examples:",
        '  sdlc task start --id x --paths "src/main/**"',
        "  sdlc context audit --strict --json",
        "  sdlc report score --json",
        "  sdlc verify all",
        "  sdlc --list-domains --json",
    ]
    return "\n".join(lines)


def run(root: Path, script: str, interp: str, prefix: list[str], rest: list[str]) -> int:
    path = root / "scripts" / script
    if not path.is_file():
        print(f"sdlc: {script} not found in {root}/scripts", file=sys.stderr)
        return 2
    cmd = ([sys.executable, str(path), *prefix, *rest] if interp == "python"
           else ["bash", str(path), *prefix, *rest])
    return subprocess.run(cmd, cwd=root).returncode


def main() -> int:
    args = sys.argv[1:]
    root = repo_root()
    if not args or args[0] in ("-h", "--help", "help"):
        print(help_text(root))
        return 0
    if args[0] == "--list-domains":
        report = domain_report(root)
        if "--json" in args[1:]:
            print(json.dumps({"schema": "sdlc/domains/v1", "repoRoot": str(root), "domains": report},
                             indent=2, ensure_ascii=False))
        else:
            for d in report:
                mark = " " if d["available"] else "x"
                print(f"{mark} {d['name']:<10} {', '.join(d['scripts'])}")
        return 0

    domain = args[0]
    rest = args[1:]

    if domain in ("context", "report", "push"):
        action = rest[0] if rest else ""
        key = (domain, action)
        if key in SPECIAL:
            script = SPECIAL[key][0]
            if not (root / "scripts" / script).is_file():
                print(f"sdlc: {domain} {action} needs {script} (not shipped in this repo)", file=sys.stderr)
                return 2
            return run(root, *SPECIAL[key], rest[1:])
        print(f"sdlc: {domain} needs one of: " + ", ".join(k[1] for k in SPECIAL if k[0] == domain), file=sys.stderr)
        return 2

    if domain not in SIMPLE:
        print(f"sdlc: unknown domain {domain!r}\n\n{help_text(root)}", file=sys.stderr)
        return 2

    missing = missing_scripts(root, domain)
    if missing:
        hint = UNAVAILABLE_HINT.get(domain, f"missing {', '.join(missing)}")
        print(f"sdlc: {domain} is not available in this repo: {hint}", file=sys.stderr)
        return 2

    script, interp = SIMPLE[domain]
    return run(root, script, interp, [], rest)


if __name__ == "__main__":
    sys.exit(main())
