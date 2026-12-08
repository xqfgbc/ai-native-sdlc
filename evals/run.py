#!/usr/bin/env python3
"""Agent eval runner for the Spring Cloud AI-Native SDLC framework.

Runs each eval task non-interactively through the selected agent, then applies
the task's verify commands. Exits non-zero when the pass rate is below the
threshold so CI can gate configuration changes on the result.

Supported agents: claude (default), codex, opencode, dsh, or any platform with
a headless command in config/agent-platforms.json / --agent-command.

Usage:
  ANTHROPIC_API_KEY=... python3 evals/run.py --agent claude --threshold 0.8
  OPENAI_API_KEY=... python3 evals/run.py --agent codex --threshold 0.8
  python3 evals/run.py --agent opencode --threshold 0.8
  python3 evals/run.py --agent-command 'my-agent --prompt {prompt}' --threshold 0.8
"""

from __future__ import annotations

import argparse
import json
import os
import shlex
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

KNOWN_AGENTS = {"claude", "codex", "opencode", "dsh", "workbuddy"}

try:
    import yaml  # type: ignore
except ImportError:  # pragma: no cover - fallback keeps evals runnable without PyYAML
    yaml = None


def _unquote(value: str) -> str:
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in ("'", '"'):
        return value[1:-1]
    return value


def _parse_simple_frontmatter(text: str) -> dict | None:
    """Parse the small YAML subset used by evals when PyYAML is absent."""
    parts = text.split("---", 2)
    if len(parts) < 3:
        return None
    meta: dict = {}
    lines = parts[1].splitlines()
    i = 0
    while i < len(lines):
        raw = lines[i]
        if not raw.strip() or raw.lstrip().startswith("#"):
            i += 1
            continue
        if raw.startswith("name:"):
            meta["name"] = _unquote(raw.split(":", 1)[1])
            i += 1
        elif raw.startswith("prompt:"):
            first = raw.split(":", 1)[1].strip()
            if first and first not in ("|", ">"):
                meta["prompt"] = _unquote(first)
                i += 1
                continue
            block = []
            i += 1
            while i < len(lines):
                line = lines[i]
                if line.strip() and not line.startswith((" ", "\t")):
                    break
                block.append(line[2:] if line.startswith("  ") else line.lstrip("\t"))
                i += 1
            meta["prompt"] = "\n".join(block).rstrip() + "\n"
        elif raw.startswith("allowed_tools:"):
            tools = []
            i += 1
            while i < len(lines) and lines[i].startswith((" ", "\t")) and lines[i].strip().startswith("- "):
                tools.append(_unquote(lines[i].strip()[2:]))
                i += 1
            meta["allowed_tools"] = tools
        elif raw.startswith("verify:"):
            verify = []
            current = None
            i += 1
            while i < len(lines) and (not lines[i].strip() or lines[i].startswith((" ", "\t"))):
                line = lines[i].strip()
                if line.startswith("- cmd:"):
                    current = {"cmd": _unquote(line.split(":", 1)[1])}
                    verify.append(current)
                elif line.startswith("expect:") and current is not None:
                    current["expect"] = _unquote(line.split(":", 1)[1])
                i += 1
            meta["verify"] = verify
        else:
            i += 1
    return meta


def parse_task(path: Path) -> dict | None:
    text = path.read_text(encoding="utf-8")
    if not text.startswith("---"):
        return None
    meta = None
    if yaml is not None:
        try:
            meta = yaml.safe_load(text.split("---", 2)[1])
        except Exception:
            meta = None
    if not isinstance(meta, dict):
        meta = _parse_simple_frontmatter(text)
    if not isinstance(meta, dict):
        return None
    meta["_file"] = path.name
    return meta


def build_command(agent: str, prompt: str, tools: list[str], agent_command: str = "") -> list[str]:
    """Build the headless command for the given agent."""
    if agent_command:
        parts = shlex.split(agent_command)
        if "{prompt}" in parts:
            return [prompt if p == "{prompt}" else p for p in parts]
        return parts + [prompt]
    if agent == "claude":
        cmd = ["claude", "-p", prompt]
        if tools:
            cmd += ["--allowedTools", ",".join(tools)]
        cmd += ["--output-format", "json"]
        return cmd
    if agent == "workbuddy":
        exe = os.environ.get("CODEBUDDY_CODE_PATH", "codebuddy")
        cmd = [exe, "-p", prompt]
        if tools:
            cmd += ["--allowedTools", ",".join(tools)]
        cmd += ["--output-format", "json"]
        return cmd
    if agent == "codex":
        cmd = ["codex", "exec", prompt, "--json", "--sandbox", "workspace-write"]
        return cmd
    if agent == "opencode":
        cmd = ["opencode", "run", prompt, "--format", "json", "--auto"]
        return cmd
    if agent == "dsh":
        return ["dsh", "headless", prompt]
    raise ValueError(f"unknown agent: {agent}")


def parse_output(agent: str, stdout: str) -> str:
    """Extract the agent's final text answer from its structured output."""
    if agent in ("claude", "workbuddy"):
        try:
            payload = json.loads(stdout)
            return payload.get("result", "") if isinstance(payload, dict) else str(payload)
        except json.JSONDecodeError:
            return stdout
    if agent == "codex":
        # JSON Lines; the final message is the last `message` item.
        last = ""
        for line in stdout.splitlines():
            line = line.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
            except json.JSONDecodeError:
                continue
            if isinstance(obj, dict) and obj.get("type") in ("message", "turn.completed"):
                last = obj.get("message", last) if obj.get("type") == "message" else last
        return last or stdout
    if agent == "opencode":
        # NDJSON; take the last text part.
        parts = []
        for line in stdout.splitlines():
            line = line.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
            except json.JSONDecodeError:
                continue
            if isinstance(obj, dict):
                t = obj.get("text") or obj.get("content") or ""
                if t:
                    parts.append(t if isinstance(t, str) else json.dumps(t))
        return "\n".join(parts) or stdout
    return stdout


def run_agent(agent: str, task: dict, agent_command: str = "") -> tuple[bool, str]:
    prompt = task.get("prompt", "").strip()
    if not prompt:
        return False, "empty prompt"
    cmd = build_command(agent, prompt, task.get("allowed_tools") or [], agent_command)
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=1800)
    except FileNotFoundError:
        return False, f"{agent} CLI not found (install it, or choose a different --agent)"
    except subprocess.TimeoutExpired:
        return False, f"{agent} run timed out"
    if proc.returncode != 0:
        return False, f"{agent} exited {proc.returncode}: {proc.stderr[-400:]}"
    return True, parse_output(agent, proc.stdout)


def run_verify(verify: list[dict]) -> tuple[bool, str]:
    for step in verify or []:
        cmd = step.get("cmd", "")
        expect = step.get("expect", "")
        proc = subprocess.run(cmd, shell=True, capture_output=True, text=True)
        output = (proc.stdout or "") + (proc.stderr or "")
        if proc.returncode != 0:
            return False, f"`{cmd}` exited {proc.returncode}"
        if expect and expect not in output:
            return False, f"`{cmd}` output missing expected: {expect!r}"
    return True, "verify ok"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--threshold", type=float, default=0.8)
    parser.add_argument("--tasks-dir", default=str(Path(__file__).parent / "tasks"))
    parser.add_argument("--agent", default=os.environ.get("AGENT", "claude"),
                        help="agent name: claude|codex|opencode|dsh, or a platform from config/agent-platforms.json")
    parser.add_argument("--agent-command", default="",
                        help="headless command template; {prompt} is replaced (enables any platform)")
    parser.add_argument("--verify-only", action="store_true",
                        help="run only each task's verify commands (no agent call)")
    parser.add_argument("--report", help="write a JSON baseline/report to this path")
    parser.add_argument("--model", default=os.environ.get("MODEL", "unspecified"),
                        help="model label recorded in the report")
    args = parser.parse_args()

    if not args.verify_only and args.agent not in KNOWN_AGENTS and not args.agent_command:
        manifest_path = Path(__file__).resolve().parent.parent / "config/agent-platforms.json"
        try:
            manifest = json.loads(manifest_path.read_text())
        except (OSError, json.JSONDecodeError):
            manifest = {}
        args.agent_command = str(
            ((manifest.get("platforms") or {}).get(args.agent) or {}).get("headless", {}).get("cmd") or ""
        )
        if not args.agent_command:
            print(f"Unknown agent {args.agent!r}: pass --agent-command or add it to {manifest_path}",
                  file=sys.stderr)
            return 2

    tasks_dir = Path(args.tasks_dir)
    tasks = []
    for path in sorted(tasks_dir.glob("*.md")):
        if path.name.upper() == "TEMPLATE.MD":
            continue
        task = parse_task(path)
        if task:
            tasks.append(task)
    if not tasks:
        print("No eval tasks found — add tasks under evals/tasks/.")
        return 2

    passed = 0
    results = []
    started = time.time()
    for task in tasks:
        name = task.get("name", task["_file"])
        t0 = time.time()
        if args.verify_only:
            ok, detail = run_verify(task.get("verify") or [])
        else:
            ok, detail = run_agent(args.agent, task, args.agent_command)
            if ok:
                ok, detail = run_verify(task.get("verify") or [])
        duration_ms = int((time.time() - t0) * 1000)
        if ok:
            passed += 1
            print(f"PASS {name}")
        else:
            print(f"FAIL {name}: {detail}")
        results.append({"name": name, "ok": ok, "detail": detail, "durationMs": duration_ms,
                        "category": task.get("category", "uncategorized"),
                        "risk": task.get("risk", "unknown"),
                        "modelTier": task.get("model_tier", "unspecified")})

    rate = passed / len(tasks)
    mode = "verify-only" if args.verify_only else args.agent
    summary = {"mode": mode, "agent": args.agent, "agentCommand": bool(args.agent_command),
               "model": args.model,
               "verifyOnly": args.verify_only, "passed": passed, "total": len(tasks),
               "passRate": round(rate, 4), "threshold": args.threshold,
               "durationMs": int((time.time() - started) * 1000),
               "createdAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
               "results": results}
    if args.report:
        path = Path(args.report)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(summary, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(f"\n[{mode}] eval pass rate: {passed}/{len(tasks)} = {rate:.0%} (threshold {args.threshold:.0%})")
    return 0 if rate >= args.threshold else 1


if __name__ == "__main__":
    sys.exit(main())
