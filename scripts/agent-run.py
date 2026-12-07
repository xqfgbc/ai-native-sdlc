#!/usr/bin/env python3
"""agent-run-lite: task-scoped execution evidence for service repos.

The commit/push gates prove "the repo is green". This tool proves the narrower,
more useful claim: *this change* stayed inside its declared paths, its red test
failed for an assertion, and the final report still matches the working tree.

State lives in .sdlc/run/<task>/ (gitignored, local evidence):
  run.json        start baseline (head, dirty hashes, check results, work items)
  baseline-lint.txt
  red-<item>.json assertion-failure evidence for one work item
  item-<item>.json per-item checks
  report.json     final report with changed-content digest
  result.md       human-readable result draft

Usage (see the agent-run skill):
  scripts/agent-run.sh start --id <task> --paths "src/main/**" --tests "src/test/**"
  scripts/agent-run.sh red --item 1 -- <test command>
  scripts/agent-run.sh item 1
  scripts/agent-run.sh final
  scripts/agent-run.sh verify --id <task>
"""
from __future__ import annotations

import argparse
import collections
import fnmatch
import hashlib
import json
import os
import re
import shlex
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

API = "sdlc/v1"
AUTO_ALLOW = ("docs/**", "*.md", "README.md", "AGENTS.md", "CLAUDE.md", "sdlc/**")
EXCLUDED_PREFIXES = (".sdlc/", "build/", ".gradle/", "sync/", "sdlc/evidence/", "sdlc/handoff/", "MEMORY.md", "HANDOFF.md")
COMPILE_ERROR = re.compile(
    r"cannot find symbol|compilation failure|compilation failed|package .* does not exist|"
    r"error: cannot find|BUILD FAILED.*compil",
    re.IGNORECASE,
)
ASSERTION = re.compile(
    r"AssertionError|AssertionFailedError|Assertion failed|expected[: ]|FAILED", re.IGNORECASE
)


def now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def root() -> Path:
    p = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    if p.returncode != 0:
        raise SystemExit("agent-run: not inside a git repository")
    return Path(p.stdout.strip())


def git(*args: str, check: bool = False) -> subprocess.CompletedProcess:
    return subprocess.run(["git", *args], capture_output=True, text=True, check=check)


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    try:
        with open(path, "rb") as fh:
            for chunk in iter(lambda: fh.read(1 << 20), b""):
                h.update(chunk)
    except OSError:
        return ""
    return h.hexdigest()


def run_cmd(command: str, cwd: Path) -> tuple[int, str]:
    p = subprocess.run(command, shell=True, cwd=cwd, capture_output=True, text=True)
    return p.returncode, (p.stdout or "") + (p.stderr or "")


def changed_files(repo: Path, baseline_head: str = "") -> list[str]:
    """Files changed since the baseline, whether committed or still in the tree."""
    base = baseline_head or "HEAD"
    files: set[str] = set()
    p = git("diff", "--name-only", base)
    if p.returncode == 0:
        files.update(line for line in p.stdout.splitlines() if line)
    untracked = git("ls-files", "--others", "--exclude-standard")
    files.update(line for line in untracked.stdout.splitlines() if line)
    return sorted(f for f in files if f and not f.startswith(EXCLUDED_PREFIXES))


def matches_any(path: str, globs: list[str]) -> bool:
    return any(fnmatch.fnmatch(path, g) for g in globs if g)


def parse_globs(value: str | None) -> list[str]:
    if not value:
        return []
    return [g.strip() for g in value.split(",") if g.strip()]


def work_items_from(args) -> list[dict]:
    if args.work_items:
        data = json.loads(Path(args.work_items).read_text(encoding="utf-8"))
        if not isinstance(data, list) or not data:
            raise SystemExit("agent-run: --work-items must be a non-empty JSON array")
        items = []
        for i, raw in enumerate(data, 1):
            items.append({
                "id": int(raw.get("id", i)),
                "paths": raw.get("paths") or [],
                "tests": raw.get("tests") or [],
                "testCmd": raw.get("testCmd") or raw.get("test_cmd") or args.test_cmd,
            })
        return items
    return [{
        "id": 1,
        "paths": parse_globs(args.paths),
        "tests": parse_globs(args.tests),
        "testCmd": args.test_cmd,
    }]


def run_dir(repo: Path, task_id: str) -> Path:
    return repo / ".sdlc" / "run" / task_id


def current_id(repo: Path) -> str:
    f = repo / ".sdlc" / "run" / "current"
    if not f.is_file() or not f.read_text(encoding="utf-8").strip():
        raise SystemExit("agent-run: no current task; pass --id or run start")
    return f.read_text(encoding="utf-8").strip()


def load_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def dump_json(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def emit(data: dict, as_json: bool, message: str) -> None:
    if as_json:
        print(json.dumps(data, ensure_ascii=False, sort_keys=True))
    else:
        print(message)


def normalize_lint(text: str) -> list[str]:
    # Line-number shifts are noise; Gradle progress lines differ run to run.
    skip = re.compile(r"^(BUILD (SUCCESSFUL|FAILED)|> Task |[0-9]+ actionable tasks|"
                      r"Starting a Gradle Daemon|Daemon will be stopped)")
    return sorted(re.sub(r":\d+:", ":", line.strip()) for line in text.splitlines()
                  if line.strip() and not skip.match(line.strip()))


def new_lint_lines(baseline: list[str], current: list[str]) -> list[str]:
    return list((collections.Counter(current) - collections.Counter(baseline)).elements())


def dirty_snapshot(repo: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    for path in changed_files(repo):
        full = repo / path
        out[path] = sha256_file(full) if full.is_file() else "deleted"
    return out


def digest(repo: Path, baseline_head: str = "") -> str:
    """Content hash of the change set since the start baseline.

    Hashing path + file content (not a diff) keeps the digest stable across the
    final -> commit -> push transition: the same files and bytes are present
    before and after the commit.
    """
    h = hashlib.sha256()
    for path in changed_files(repo, baseline_head):
        full = repo / path
        h.update(path.encode("utf-8"))
        h.update(b"\0")
        h.update((sha256_file(full) if full.is_file() else "deleted").encode("utf-8"))
        h.update(b"\0")
    return h.hexdigest()


def scope_violations(repo: Path, items: list[dict], upto: int | None = None,
                     baseline_head: str = "") -> list[str]:
    allowed: list[str] = list(AUTO_ALLOW)
    for it in items:
        if upto is not None and int(it["id"]) > upto:
            continue
        allowed.extend(it.get("paths") or [])
        allowed.extend(it.get("tests") or [])
    return [f for f in changed_files(repo, baseline_head) if not matches_any(f, allowed)]


def require_task(repo: Path, task_id: str) -> tuple[Path, dict]:
    d = run_dir(repo, task_id)
    run_file = d / "run.json"
    if not run_file.is_file():
        raise SystemExit(f"agent-run: no run state for {task_id} (start it first)")
    return d, load_json(run_file)


def cmd_start(repo: Path, args) -> int:
    task_id = args.id
    if not re.fullmatch(r"[A-Za-z0-9._-]+", task_id or ""):
        raise SystemExit("agent-run: --id must contain only letters, digits, dot, underscore, hyphen")
    d = run_dir(repo, task_id)
    if d.exists() and not args.force:
        raise SystemExit(f"agent-run: run {task_id} already exists (use --force to replace)")
    items = work_items_from(args)
    for it in items:
        if not it["paths"] and not args.allow_all:
            raise SystemExit(f"agent-run: work item {it['id']} declares no --paths (or use --allow-all)")
    baseline_cmd = args.baseline_cmd
    lint_cmd = args.lint_cmd
    head = git("rev-parse", "HEAD").stdout.strip()
    dirty = dirty_snapshot(repo)
    context = {"contextVersion": "unknown", "contextHash": ""}
    ctx_script = repo / "scripts" / "context-audit.py"
    if ctx_script.is_file():
        p = subprocess.run([sys.executable, str(ctx_script), str(repo), "--snapshot", "--json"],
                           cwd=repo, capture_output=True, text=True)
        if p.returncode == 0:
            try:
                snap = json.loads(p.stdout)
                context = {"contextVersion": snap.get("contextVersion", "unknown"),
                           "contextHash": snap.get("contextHash", "")}
            except json.JSONDecodeError:
                pass
    checks_rc, checks_out = run_cmd(baseline_cmd, repo)
    lint_rc, lint_out = run_cmd(lint_cmd, repo)
    d.mkdir(parents=True, exist_ok=True)
    (d / "baseline-lint.txt").write_text("\n".join(normalize_lint(lint_out)) + "\n", encoding="utf-8")
    data = {
        "apiVersion": API, "kind": "AgentRun", "taskId": task_id, "createdAt": now(),
        "baseline": {
            "head": head, "dirty": dirty,
            "checks": {"command": baseline_cmd, "exitCode": checks_rc, "outputSha256": sha256_bytes(checks_out.encode())},
            "lint": {"command": lint_cmd, "exitCode": lint_rc, "outputSha256": sha256_bytes(lint_out.encode())},
        },
        "workItems": items, "context": context,
        "checksCmd": baseline_cmd, "lintCmd": lint_cmd,
    }
    dump_json(d / "run.json", data)
    (repo / ".sdlc" / "run" / "current").write_text(task_id + "\n", encoding="utf-8")
    emit({"ok": True, "taskId": task_id, "baselineHead": head, "items": len(items),
          "baselineChecks": checks_rc, "baselineLint": lint_rc},
         args.json, f"agent-run: started {task_id} (baseline {head[:12]}, {len(items)} item(s))")
    return 0


def find_item(run: dict, item_id: int) -> dict:
    for it in run.get("workItems", []):
        if int(it["id"]) == item_id:
            return it
    raise SystemExit(f"agent-run: no work item {item_id}")


def cmd_red(repo: Path, args) -> int:
    d, run = require_task(repo, args.id or current_id(repo))
    item = find_item(run, args.item)
    if not args.command:
        raise SystemExit("agent-run: red needs a command after --")
    rc, out = run_cmd(" ".join(shlex.quote(c) for c in args.command), repo)
    if rc == 0:
        print("agent-run: red command passed; a red test must fail first", file=sys.stderr)
        return 1
    if COMPILE_ERROR.search(out):
        print("agent-run: red failure is a compile/import error, not an assertion", file=sys.stderr)
        return 1
    if not ASSERTION.search(out):
        print("agent-run: no assertion failure detected in red output", file=sys.stderr)
        return 1
    tests = item.get("tests") or []
    violations = []
    if tests:
        violations = [f for f in changed_files(repo, run["baseline"]["head"]) if not matches_any(f, tests)]
        if violations:
            print("agent-run: red phase changed non-test files: " + ", ".join(violations), file=sys.stderr)
            return 1
    record = {
        "apiVersion": API, "kind": "AgentRunRed", "taskId": run["taskId"], "item": args.item,
        "command": " ".join(args.command), "exitCode": rc, "head": git("rev-parse", "HEAD").stdout.strip(),
        "outputSha256": sha256_bytes(out.encode()), "createdAt": now(),
        "testOnly": bool(tests),
    }
    dump_json(d / f"red-{args.item}.json", record)
    emit({"ok": True, "item": args.item, "record": str(d / f"red-{args.item}.json")},
         args.json, f"agent-run: recorded red evidence for item {args.item}")
    return 0


def run_item_checks(repo: Path, d: Path, run: dict, item: dict) -> tuple[bool, dict]:
    cmd = item.get("testCmd") or "bash scripts/app-verify.sh test"
    test_rc, test_out = run_cmd(cmd, repo)
    violations = scope_violations(repo, run["workItems"], int(item["id"]), run["baseline"]["head"])
    lint_rc, lint_out = run_cmd(run["lintCmd"], repo)
    baseline = (d / "baseline-lint.txt").read_text(encoding="utf-8").splitlines()
    new = new_lint_lines(baseline, normalize_lint(lint_out))
    ok = test_rc == 0 and not violations and not new
    record = {
        "apiVersion": API, "kind": "AgentRunItem", "taskId": run["taskId"], "item": int(item["id"]),
        "ok": ok, "testCommand": cmd, "testExitCode": test_rc,
        "testOutputSha256": sha256_bytes(test_out.encode()),
        "scopeViolations": violations, "newLint": new, "lintExitCode": lint_rc,
        "createdAt": now(),
    }
    dump_json(d / f"item-{item['id']}.json", record)
    return ok, record


def cmd_item(repo: Path, args) -> int:
    d, run = require_task(repo, args.id or current_id(repo))
    item = find_item(run, args.item)
    ok, record = run_item_checks(repo, d, run, item)
    if not ok:
        msg = []
        if record["testExitCode"] != 0:
            msg.append(f"test exit {record['testExitCode']}")
        if record["scopeViolations"]:
            msg.append("out of scope: " + ", ".join(record["scopeViolations"]))
        if record["newLint"]:
            msg.append(f"{len(record['newLint'])} new lint line(s)")
        print("agent-run: item failed: " + "; ".join(msg or ["unknown"]), file=sys.stderr)
        return 1
    emit({"ok": True, "item": args.item}, args.json, f"agent-run: item {args.item} passed")
    return 0


def cmd_final(repo: Path, args) -> int:
    d, run = require_task(repo, args.id or current_id(repo))
    failures: list[str] = []
    items_report = []
    gate_failures: dict[str, int] = {}
    red_runs = len(list(d.glob("red-*.json")))
    for item in run["workItems"]:
        rec_file = d / f"item-{item['id']}.json"
        if not rec_file.is_file():
            failures.append(f"item {item['id']} was not run")
            continue
        rec = load_json(rec_file)
        if not rec.get("ok"):
            failures.append(f"item {item['id']} failed")
        if rec.get("testExitCode") != 0:
            gate_failures["test"] = gate_failures.get("test", 0) + 1
        if rec.get("scopeViolations"):
            gate_failures["scope"] = gate_failures.get("scope", 0) + 1
        if rec.get("newLint"):
            gate_failures["lint"] = gate_failures.get("lint", 0) + 1
        items_report.append(rec)
    # Re-run the full checks so final reflects the current tree, not just item time.
    checks_rc, checks_out = run_cmd(run["checksCmd"], repo)
    lint_rc, lint_out = run_cmd(run["lintCmd"], repo)
    baseline = (d / "baseline-lint.txt").read_text(encoding="utf-8").splitlines()
    new = new_lint_lines(baseline, normalize_lint(lint_out))
    violations = scope_violations(repo, run["workItems"], None, run["baseline"]["head"])
    if checks_rc != 0:
        failures.append(f"final checks exit {checks_rc}")
        gate_failures["checks"] = gate_failures.get("checks", 0) + 1
    if new:
        failures.append(f"{len(new)} new lint line(s)")
        gate_failures["lint"] = gate_failures.get("lint", 0) + 1
    if violations:
        failures.append("out of scope: " + ", ".join(violations))
        gate_failures["scope"] = gate_failures.get("scope", 0) + 1
    status = "passed" if not failures else "failed"
    try:
        started = datetime.strptime(run.get("createdAt", ""), "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
        duration_ms = max(0, int((datetime.now(timezone.utc) - started).total_seconds() * 1000))
    except ValueError:
        duration_ms = 0
    metrics = {
        "agentRunStatus": status,
        "durationMs": duration_ms,
        "testRuns": len(run.get("workItems", [])) + 2,
        "lintRuns": len(run.get("workItems", [])) + 2,
        "redRuns": red_runs,
        "gateFailures": [{"gate": k, "count": v} for k, v in sorted(gate_failures.items())],
        "reviewAttempts": None,
        "acceptanceCases": None,
        "tokens": None,
        "costUsd": None,
    }
    report = {
        "apiVersion": API, "kind": "AgentRunReport", "taskId": run["taskId"],
        "status": status, "head": git("rev-parse", "HEAD").stdout.strip(),
        "baselineHead": run["baseline"]["head"],
        "contextVersion": run.get("context", {}).get("contextVersion", "unknown"),
        "contextHash": run.get("context", {}).get("contextHash", ""),
        "digest": digest(repo, run["baseline"]["head"]), "changedFiles": changed_files(repo, run["baseline"]["head"]),
        "checks": {"finalExitCode": checks_rc, "lintExitCode": lint_rc,
                   "newLint": new, "scopeViolations": violations, "items": items_report},
        "metrics": metrics,
        "failures": failures, "createdAt": now(),
    }
    dump_json(d / "report.json", report)
    result = [
        f"# agent-run result — {run['taskId']}", "",
        "## 实现结果", "", "（执行者补写：本轮实际完成的行为和范围）", "",
        "## 改动文件", "",
    ]
    result += [f"- `{f}`" for f in report["changedFiles"]] or ["无。"]
    result += ["", "## 自检结果", "",
               f"- final checks exit: {checks_rc}", f"- lint exit: {lint_rc}",
               f"- new lint lines: {len(new)}", f"- scope violations: {len(violations)}",
               f"- item results: {', '.join(str(i.get('ok')) for i in items_report)}", "",
               "## 未完成项", "", "无。" if status == "passed" else "；".join(failures), ""]
    (d / "result.md").write_text("\n".join(result), encoding="utf-8")
    if args.publish:
        ev = repo / "sdlc" / "evidence" / run["taskId"]
        ev.mkdir(parents=True, exist_ok=True)
        (ev / "report.json").write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        (ev / "result.md").write_text("\n".join(result), encoding="utf-8")
    handoff = repo / "scripts" / "handoff.py"
    if handoff.is_file():
        subprocess.run([sys.executable, str(handoff), "auto", "--task", run["taskId"],
                        "--status", status, "--report", str(d / "report.json")],
                       cwd=repo, capture_output=True, text=True)
    emit({"ok": status == "passed", "status": status, "report": str(d / "report.json"),
          "published": bool(args.publish), "failures": failures}, args.json,
         f"agent-run: {status} ({d / 'report.json'})")
    return 0 if status == "passed" else 1


def verify_report(repo: Path, report: dict, task_id: str) -> list[str]:
    reasons = []
    if report.get("status") != "passed":
        reasons.append("final report is not passed")
    if report.get("taskId") != task_id:
        reasons.append("report belongs to another task")
    if report.get("digest") != digest(repo, report.get("baselineHead") or ""):
        reasons.append("working tree changed after the final report; rerun final")
    head = report.get("head") or ""
    if head:
        if git("cat-file", "-e", f"{head}^{{commit}}").returncode != 0:
            reasons.append("report head is not a commit in this repo")
        elif git("merge-base", "--is-ancestor", head, "HEAD").returncode != 0:
            reasons.append("report head is not an ancestor of HEAD")
    return reasons


def cmd_verify(repo: Path, args) -> int:
    task_id = args.id or current_id(repo)
    if args.report:
        report_file = Path(args.report)
        if not report_file.is_file():
            print(f"agent-run: report not found: {report_file}", file=sys.stderr)
            return 1
        report = load_json(report_file)
        reasons = verify_report(repo, report, report.get("taskId") or task_id)
        ok = not reasons
        emit({"ok": ok, "taskId": report.get("taskId") or task_id, "reasons": reasons}, args.json,
             "agent-run: report ok" if ok else "agent-run: " + "; ".join(reasons))
        return 0 if ok else 1
    d = run_dir(repo, task_id)
    report_file = d / "report.json"
    if not report_file.is_file():
        print(f"agent-run: no final report for {task_id}; run 'agent-run final' first", file=sys.stderr)
        return 1
    report = load_json(report_file)
    reasons = verify_report(repo, report, task_id)
    ok = not reasons
    emit({"ok": ok, "taskId": task_id, "reasons": reasons}, args.json,
         f"agent-run: {task_id} ok" if ok else "agent-run: " + "; ".join(reasons))
    return 0 if ok else 1


def cmd_status(repo: Path, args) -> int:
    task_id = args.id or current_id(repo)
    d = run_dir(repo, task_id)
    if not (d / "run.json").is_file():
        raise SystemExit(f"agent-run: no run state for {task_id}")
    out = {"run": load_json(d / "run.json")}
    for name in ("report.json",):
        if (d / name).is_file():
            out[name] = load_json(d / name)
    if args.json:
        print(json.dumps(out, ensure_ascii=False, sort_keys=True))
    else:
        print(f"agent-run: {task_id} ({'report' if 'report.json' in out else 'running'})")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)

    def common(p):
        p.add_argument("--id")
        p.add_argument("--json", action="store_true")

    p = sub.add_parser("start")
    common(p)
    p.add_argument("--paths", help="comma-separated globs for one work item")
    p.add_argument("--tests", help="comma-separated test globs for one work item")
    p.add_argument("--work-items", help="JSON array of {id,paths,tests,testCmd}")
    p.add_argument("--test-cmd", default="bash scripts/app-verify.sh test")
    p.add_argument("--baseline-cmd",
                   default="bash scripts/app-verify.sh build && bash scripts/app-verify.sh test && bash scripts/app-verify.sh lint")
    p.add_argument("--lint-cmd", default="bash scripts/app-verify.sh lint")
    p.add_argument("--allow-all", action="store_true")
    p.add_argument("--force", action="store_true")

    p = sub.add_parser("red")
    common(p)
    p.add_argument("--item", type=int, required=True)
    p.add_argument("command", nargs=argparse.REMAINDER)

    p = sub.add_parser("item")
    common(p)
    p.add_argument("item", type=int)

    p = sub.add_parser("final")
    common(p)
    p.add_argument("--publish", action="store_true",
                   help="copy report/result to sdlc/evidence/<task>/ for CI")
    p = sub.add_parser("verify")
    common(p)
    p.add_argument("--report", help="verify a report file (e.g. sdlc/evidence/<task>/report.json)")
    common(sub.add_parser("status"))

    args = parser.parse_args()
    if args.cmd == "start" and not args.id:
        raise SystemExit("agent-run: start needs --id")
    if args.cmd == "red" and args.command and args.command[0] == "--":
        args.command = args.command[1:]
    repo = root()
    os.chdir(repo)
    return {
        "start": cmd_start, "red": cmd_red, "item": cmd_item,
        "final": cmd_final, "verify": cmd_verify, "status": cmd_status,
    }[args.cmd](repo, args)


if __name__ == "__main__":
    sys.exit(main())
