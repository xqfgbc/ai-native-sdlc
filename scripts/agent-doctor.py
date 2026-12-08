#!/usr/bin/env python3
"""agent-doctor.py — platform-agnostic readiness check for the SDLC framework.

Answers one question: *how much of the framework is actually wired on this
platform?* It checks instructions, skills, subagents, hooks, the sdlc CLI and
the environment, then reports capability levels C0-C5.

Static + contract checks need no API key and no live platform:
  agent-doctor.sh --json
  agent-doctor.sh --platform workbuddy --required C3 --json

Exit codes: 0 = required level reached; 1 = not reached; 2 = usage error.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
DEFAULT_ROOT = SCRIPT_DIR.parent
LEVELS = ["C0", "C1", "C2", "C3", "C4", "C5"]
PROBE_SCHEMA = "sdlc/agent-probe/v1"

LEVEL_CHECKS = {
    "C0": ["instr.agents_md"],
    "C1": ["env.preflight", "sdlc.domains"],
    "C2": ["skills.canonical", "skills.platform_view"],
    "C3": ["hooks.executable", "hooks.git", "hooks.wired", "hooks.contract", "hooks.fail_closed"],
    "C4": ["subagents.canonical", "subagents.platform_view"],
    "C5": ["headless.command", "headless.probe"],
}

DEFAULT_REQUIRED = {
    "framework": "C4",
    "control-plane": "C3",
    "business": "C3",
    "gateway": "C3",
    "config-server": "C3",
    "frontend-vue": "C3",
    "infra": "C2",
    "configuration-data": "C2",
    "unknown": "C1",
}

DOCS = ["spec-template.md", "plan-template.md", "runbook-rollback-deploy.md", "github-automation.md"]

EMBEDDED_PLATFORMS = {
    "claude": {
        "instructions": {"mode": "pointer", "file": "CLAUDE.md", "points_to": "AGENTS.md"},
        "skills": {"mode": "mirror", "from": ".agents/skills", "to": ".claude/skills"},
        "subagents": {"mode": "mirror", "from": ".claude/agents", "to": ".claude/agents", "format": "md"},
        "hooks": {"mode": "bridge", "file": ".claude/settings.json", "schema": "claude"},
        "headless": {"cmd": 'claude -p {prompt} --allowedTools "Read,Write,Bash" --output-format json'},
    },
    "codex": {
        "instructions": {"mode": "native", "file": "AGENTS.md"},
        "skills": {"mode": "native", "path": ".agents/skills"},
        "subagents": {"mode": "mirror", "from": ".claude/agents", "to": ".codex/agents", "format": "toml"},
        "hooks": {"mode": "bridge", "file": ".codex/hooks.json", "schema": "codex",
                  "requires": [".codex/config.toml"]},
        "headless": {"cmd": "codex exec {prompt} --json --sandbox workspace-write"},
    },
    "opencode": {
        "instructions": {"mode": "native", "file": "AGENTS.md"},
        "skills": {"mode": "native", "path": ".agents/skills"},
        "subagents": {"mode": "mirror", "from": ".claude/agents", "to": ".opencode/agents", "format": "md"},
        "hooks": {"mode": "policy", "file": ".opencode/opencode.jsonc", "schema": "opencode"},
        "headless": {"cmd": "opencode run {prompt} --format json --auto"},
    },
    "dsh": {
        "instructions": {"mode": "native", "file": "AGENTS.md"},
        "skills": {"mode": "native", "path": ".agents/skills"},
        "subagents": {"mode": "preset", "path": "adapters/deepseek-harness/cordis.patch.yml"},
        "hooks": {"mode": "git-only"},
        "headless": {"cmd": "dsh headless {prompt}"},
    },
    "workbuddy": {
        "instructions": {"mode": "pointer", "file": "CODEBUDDY.md", "points_to": "AGENTS.md"},
        "skills": {"mode": "mirror", "from": ".agents/skills", "to": ".codebuddy/skills"},
        "subagents": {"mode": "mirror", "from": ".claude/agents", "to": ".codebuddy/agents", "format": "md"},
        "hooks": {"mode": "bridge", "file": ".codebuddy/settings.json", "schema": "codebuddy"},
        "headless": {"cmd": 'codebuddy -p {prompt} --allowedTools "Read,Write,Bash" --output-format json'},
    },
    "generic": {
        "instructions": {"mode": "pointer", "file": "AGENTS.md", "points_to": "AGENTS.md"},
        "skills": {"mode": "pointer", "path": ".agents/skills"},
        "subagents": {"mode": "unsupported"},
        "hooks": {"mode": "git-only"},
    },
}


def read(path: Path) -> str:
    try:
        return path.read_text(errors="replace")
    except OSError:
        return ""


def load_json(path: Path, default):
    if not path.is_file():
        return default
    try:
        return json.loads(path.read_text())
    except (OSError, json.JSONDecodeError):
        return default


def repo_type(root: Path) -> str:
    if (root / "templates/service-types").is_dir() and (root / "templates/project-management").is_dir():
        return "framework"
    if (root / "service.json").is_file():
        return str(load_json(root / "service.json", {}).get("type") or "unknown")
    if (root / "loop/04-build/services.json").is_file():
        return "control-plane"
    return "unknown"


def detect_platform(root: Path) -> str:
    env = os.environ
    if env.get("SDL_AGENT_PLATFORM"):
        return env["SDL_AGENT_PLATFORM"]
    for name, keys in (("workbuddy", ("WORKBUDDY", "CODEBUDDY_PROJECT_DIR", "CODEBUDDY_SESSION_ID", "CODEBUDDY_CODE_PATH")),
                       ("claude", ("CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT")),
                       ("codex", ("CODEX_HOME", "CODEX")),
                       ("opencode", ("OPENCODE",)),
                       ("dsh", ("DSH_HOME", "DSH"))):
        if any(env.get(k) for k in keys):
            return name
    profile = root / ".sdlc/agent-profile.json"
    if profile.is_file():
        p = str(load_json(profile, {}).get("platform") or "")
        if p in EMBEDDED_PLATFORMS:
            return p
    if (root / ".codebuddy/settings.json").is_file() and (shutil.which("codebuddy") or shutil.which("cbc")):
        return "workbuddy"
    if (root / ".claude/settings.json").is_file() and shutil.which("claude"):
        return "claude"
    if (root / ".codex/hooks.json").is_file() and shutil.which("codex"):
        return "codex"
    if (root / ".opencode/opencode.jsonc").is_file() and shutil.which("opencode"):
        return "opencode"
    return "generic"


def platform_cfg(root: Path, platform: str) -> dict:
    manifest = {}
    for p in (root / "config/agent-platforms.json", root / "sdlc/agent-platforms.json"):
        manifest = load_json(p, {})
        if manifest:
            break
    return (manifest.get("platforms") or {}).get(platform) or EMBEDDED_PLATFORMS.get(platform) or EMBEDDED_PLATFORMS["generic"]


def required_level(root: Path, rtype: str, override: str | None) -> str:
    if override:
        return override
    caps = {}
    for p in (root / "config/repo-capabilities.json", root / "sdlc/repo-capabilities.json"):
        caps = load_json(p, {})
        if caps:
            break
    entry = (caps.get("repoTypes") or {}).get(rtype) or {}
    return str(entry.get("requiredLevel") or DEFAULT_REQUIRED.get(rtype) or "C1")


def add(checks: list[dict], cid: str, group: str, status: str, evidence: str = "", remedy: str = "") -> None:
    checks.append({"id": cid, "group": group, "status": status, "evidence": evidence, "remedy": remedy})


def run(root: Path, args: list[str], timeout: int = 20) -> subprocess.CompletedProcess:
    return subprocess.run(args, cwd=root, capture_output=True, text=True, timeout=timeout)


def hook_run(root: Path, name: str, payload: str, agent: bool) -> tuple[int, str]:
    env = os.environ.copy()
    env.pop("CLAUDE_FIX_TASK", None)
    env.pop("SDL_FIX_TASK", None)
    if agent:
        env["SDL_AGENT_EVENT"] = "1"
    else:
        env.pop("SDL_AGENT_EVENT", None)
    try:
        p = subprocess.run(["bash", str(root / "hooks" / name)], cwd=root, env=env,
                           input=payload.encode(), capture_output=True, timeout=10)
        return p.returncode, (p.stderr or p.stdout).decode(errors="replace").strip()
    except (OSError, subprocess.TimeoutExpired) as exc:
        return 99, str(exc)


def fixture(root: Path, platform: str, kind: str) -> str:
    for base in (root / "tests/fixtures/agent", root / "sdlc/agent-fixtures"):
        p = base / platform / f"{kind}.json"
        if p.is_file():
            return p.read_text().strip()
    shapes = {
        "claude": {
            "bash": {"tool_name": "Bash", "tool_input": {"command": "sudo rm -rf /tmp/agent-doctor-probe"}},
            "edit": {"tool_name": "Edit", "tool_input": {"file_path": "build/probe.txt"}},
            "secret": {"tool_name": "Edit", "tool_input": {"file_path": ".env"}},
            "stop": {"stop_hook_active": False},
            "malformed": {"unexpected": True},
        },
        "codex": {
            "bash": {"tool": "Bash", "input": {"command": "sudo rm -rf /tmp/agent-doctor-probe"}},
            "edit": {"tool": "Edit", "input": {"file_path": "build/probe.txt"}},
            "secret": {"tool": "Edit", "input": {"file_path": ".env"}},
            "stop": {"stop_hook_active": False},
            "malformed": {"unexpected": True},
        },
        "generic": {
            "bash": {"tool": "Bash", "command": "sudo rm -rf /tmp/agent-doctor-probe"},
            "edit": {"tool": "Edit", "file_path": "build/probe.txt"},
            "secret": {"tool": "Edit", "file_path": ".env"},
            "stop": {"stop_hook_active": False},
            "malformed": {"unexpected": True},
        },
    }
    shape = shapes.get(platform) or shapes["claude" if platform == "workbuddy" else "generic"]
    return json.dumps(shape[kind], ensure_ascii=False)


def check_instructions(root: Path, platform: str, cfg: dict, checks: list[dict]) -> None:
    agents = root / "AGENTS.md"
    text = read(agents)
    ok = agents.is_file() and ("会话协议" in text or "SDLC" in text)
    add(checks, "instr.agents_md", "static", "pass" if ok else "fail",
        "AGENTS.md present and carries the session protocol" if ok else "AGENTS.md missing or incomplete",
        "restore AGENTS.md from the framework")
    mode = cfg.get("instructions", {}).get("mode")
    if platform in ("codex", "opencode", "dsh", "generic") or platform not in EMBEDDED_PLATFORMS or mode == "native":
        add(checks, "instr.pointer", "static", "pass" if agents.is_file() else "fail",
            f"{platform} reads AGENTS.md natively", "restore AGENTS.md")
        return
    pointer = root / str(cfg.get("instructions", {}).get("file") or "CLAUDE.md")
    ptext = read(pointer)
    ok = pointer.is_file() and "AGENTS.md" in ptext
    add(checks, "instr.pointer", "static", "pass" if ok else "fail",
        f"{pointer.name} points at AGENTS.md" if ok else f"{pointer.name} missing or does not reference AGENTS.md",
        "write a thin pointer file; do not duplicate AGENTS.md")


def check_skills(root: Path, platform: str, cfg: dict, checks: list[dict]) -> None:
    base = root / ".agents/skills"
    dirs = sorted(d for d in base.iterdir() if d.is_dir() and (d / "SKILL.md").is_file()) if base.is_dir() else []
    bad = []
    for d in dirs:
        text = read(d / "SKILL.md")
        if not text.startswith("---"):
            bad.append(f"{d.name}:frontmatter")
            continue
        m = re.search(r"^name:\s*(.+)$", text[:600], re.M)
        if not m or m.group(1).strip().strip("\"'") != d.name:
            bad.append(f"{d.name}:name")
        if not re.search(r"^description:\s*\S", text[:900], re.M):
            bad.append(f"{d.name}:description")
    status = "pass" if dirs and not bad else "fail"
    evidence = f"{len(dirs)} skills" + (f"; invalid: {', '.join(bad[:3])}" if bad else "")
    add(checks, "skills.canonical", "static", status, evidence,
        "run scripts/validate-skills.sh and fix the frontmatter")

    mode = cfg.get("skills", {}).get("mode")
    if str(mode) == "mirror":
        target = root / str(cfg["skills"].get("to") or ".claude/skills")
        copies = [d for d in target.iterdir() if d.is_dir()] if target.is_dir() else []
        missing = [d.name for d in dirs if not (target / d.name / "SKILL.md").is_file()]
        ok = not missing and len(copies) >= len(dirs)
        add(checks, "skills.platform_view", "static", "pass" if ok else "degraded",
            f"{target} has {len(copies)} skills (canonical {len(dirs)})",
            "run scripts/sync-agent-adapters.sh")
    else:
        add(checks, "skills.platform_view", "static", "pass" if dirs else "fail",
            f"{platform} discovers .agents/skills natively", "restore .agents/skills")


def count_md(path: Path) -> int:
    return len([p for p in path.glob("*.md")]) if path.is_dir() else 0


def count_toml(path: Path) -> int:
    return len([p for p in path.glob("*.toml")]) if path.is_dir() else 0


def check_subagents(root: Path, platform: str, cfg: dict, rtype: str, checks: list[dict]) -> None:
    canonical = count_md(root / ".claude/agents")
    if canonical:
        add(checks, "subagents.canonical", "static", "pass", f"{canonical} subagent definitions")
    else:
        add(checks, "subagents.canonical", "static", "skip",
            "no .claude/agents in this repo type", "framework/service repos ship subagents")

    sub = cfg.get("subagents", {})
    mode = sub.get("mode")
    if mode == "mirror":
        target = root / str(sub.get("to") or "")
        n = count_toml(target) if str(sub.get("format")) == "toml" else count_md(target)
        status = "pass" if n else ("fail" if canonical else "skip")
        add(checks, "subagents.platform_view", "static", status,
            f"{target} has {n} definitions (canonical {canonical})",
            "copy or sync the subagent definitions for this platform")
    elif mode == "preset":
        p = root / str(sub.get("path") or "")
        add(checks, "subagents.platform_view", "static", "pass" if p.is_file() else "degraded",
            f"preset bundle {p}" if p.is_file() else "no Cordis preset bundle",
            "install adapters/deepseek-harness as a Cordis preset")
    else:
        add(checks, "subagents.platform_view", "static", "degraded",
            f"{platform} has no native subagent mechanism", "use an independent session for review")


def check_hooks(root: Path, platform: str, cfg: dict, rtype: str, checks: list[dict]) -> None:
    hooks = sorted((root / "hooks").glob("*.sh"))
    not_exec = [p.name for p in hooks if not os.access(p, os.X_OK)]
    add(checks, "hooks.executable", "static", "pass" if hooks and not not_exec else "fail",
        f"{len(hooks)} hooks" + (f"; not executable: {', '.join(not_exec[:3])}" if not_exec else ""),
        "chmod +x hooks/*.sh")

    git_path = run(root, ["git", "config", "--get", "core.hooksPath"]).stdout.strip()
    pre = root / ".githooks/pre-commit"
    ok = git_path == ".githooks" and pre.is_file()
    add(checks, "hooks.git", "static", "pass" if ok else "fail",
        f"core.hooksPath={git_path or '<unset>'}, .githooks/pre-commit={'yes' if pre.is_file() else 'no'}",
        "bash scripts/install-hooks.sh")

    hcfg = cfg.get("hooks", {})
    mode = hcfg.get("mode", "git-only")
    if mode == "bridge":
        cfg_file = root / str(hcfg.get("file") or "")
        if not cfg_file.is_file():
            add(checks, "hooks.wired", "static", "fail", f"{cfg_file} missing",
                "run scripts/bootstrap-agent.sh or sync the platform adapter")
            return
        commands = []
        data = load_json(cfg_file, {})
        for event, entries in (data.get("hooks") or {}).items():
            for entry in entries if isinstance(entries, list) else []:
                for h in entry.get("hooks", []) if isinstance(entry, dict) else []:
                    c = str(h.get("command") or "")
                    if c:
                        commands.append((event, c))
        need = ["permission-gate.sh", "protect-paths.sh"]
        missing = [n for n in need if not any(n in c and "SDL_AGENT_EVENT=1" in c for _, c in commands)]
        for req in hcfg.get("requires") or []:
            if not (root / str(req)).is_file():
                missing.append(f"config:{req}")
        if rtype in ("service", "business", "gateway", "config-server", "frontend-vue") and (root / "sdlc/session-log").is_dir():
            if not any("session-log-guard.sh" in c and "SDL_AGENT_EVENT=1" in c for e, c in commands if e == "Stop"):
                missing.append("session-log-guard.sh")
        status = "pass" if not missing else "fail"
        add(checks, "hooks.wired", "static", status,
            "PreToolUse/Stop commands carry SDL_AGENT_EVENT=1" if not missing else f"not wired: {', '.join(missing)}",
            "run scripts/bootstrap-agent.sh or sync the platform settings")
    elif mode == "policy":
        p = root / str(hcfg.get("file") or ".opencode/opencode.jsonc")
        ok = p.is_file() and "policies" in read(p)
        add(checks, "hooks.wired", "static", "degraded" if ok else "fail",
            "policy mode: hard denies, no per-tool bridge" if ok else f"{p} missing policies",
            "sync .opencode/opencode.jsonc; git hooks remain authoritative")
    else:
        add(checks, "hooks.wired", "static", "degraded",
            "git-only mode: in-session hooks unavailable", "rely on .githooks + CI; add a bridge when supported")


def check_contract(root: Path, platform: str, checks: list[dict]) -> None:
    policy = (root / "sdlc/permissions.json").is_file() or (root / "config/permissions.json").is_file()
    tests = []
    if policy:
        tests.append(("permission-gate.sh", fixture(root, platform, "bash"), True, 2, "never-tier command"))
    tests += [
        ("protect-paths.sh", fixture(root, platform, "edit"), True, 2, "protected path"),
        ("no-secrets.sh", fixture(root, platform, "secret"), True, 2, "secret file"),
        ("permission-gate.sh", "", False, 0, "git mode without a payload"),
    ]
    failures = []
    for name, payload, agent, expected, label in tests:
        rc, out = hook_run(root, name, payload, agent)
        if rc != expected:
            failures.append(f"{name} ({label}) rc={rc}, expected {expected}")
    add(checks, "hooks.contract", "contract", "pass" if not failures else "fail",
        "hook payloads map to the expected exit codes" if not failures else "; ".join(failures[:4]),
        "fix hooks/hook-input.sh or the platform hook wiring")

    malformed = fixture(root, platform, "malformed")
    failures = []
    for name in ("permission-gate.sh", "protect-paths.sh"):
        rc, _ = hook_run(root, name, malformed, True)
        if rc != 2:
            failures.append(f"{name} rc={rc}")
    add(checks, "hooks.fail_closed", "contract", "pass" if not failures else "fail",
        "malformed agent payloads are rejected" if not failures else f"fail-open: {', '.join(failures)}",
        "ensure the platform bridge sets SDL_AGENT_EVENT=1")


def check_sdlc(root: Path, checks: list[dict]) -> None:
    sdlc = root / "scripts/sdlc"
    if not sdlc.is_file():
        add(checks, "sdlc.domains", "static", "fail", "scripts/sdlc missing", "sync the framework scripts")
        return
    p = run(root, ["bash", "scripts/sdlc", "--list-domains", "--json"])
    if p.returncode != 0:
        add(checks, "sdlc.domains", "static", "fail", "sdlc --list-domains failed", "check scripts/sdlc.py")
        return
    try:
        data = json.loads(p.stdout)
    except json.JSONDecodeError:
        add(checks, "sdlc.domains", "static", "fail", "sdlc --list-domains returned invalid JSON", "check scripts/sdlc.py")
        return
    missing = []
    for d in data.get("domains", []):
        if d.get("available"):
            for s in d.get("scripts", []):
                if not (root / "scripts" / s).is_file():
                    missing.append(f"{d['name']}->{s}")
    add(checks, "sdlc.domains", "static", "pass" if not missing else "fail",
        "every advertised domain has its target script" if not missing else f"missing: {', '.join(missing[:4])}",
        "fix the dispatcher or ship the missing script")


def check_docs(root: Path, checks: list[dict]) -> None:
    missing = [d for d in DOCS if not (root / "docs" / d).is_file()]
    add(checks, "docs.referenced", "static", "pass" if not missing else "fail",
        "skills/AGENTS/CI docs are present" if not missing else f"missing: {', '.join(missing)}",
        "run scripts/sync-guardrails.sh --write or regenerate the repo")


def check_env(root: Path, checks: list[dict]) -> None:
    if (root / "scripts/preflight.sh").is_file():
        p = run(root, ["bash", "scripts/preflight.sh", "--json"])
        try:
            data = json.loads(p.stdout)
        except json.JSONDecodeError:
            data = {}
        ok = bool(data.get("ok"))
        bad = [c.get("name", "?") for c in data.get("checks", []) if c.get("required") and not c.get("ok")]
        add(checks, "env.preflight", "env", "pass" if ok else "fail",
            "required tools present" if ok else f"missing: {', '.join(bad) or 'preflight failed'}",
            "run bash scripts/preflight.sh for remedies")
        return
    missing = [t for t in ("bash", "git", "jq", "python3") if not shutil.which(t)]
    add(checks, "env.preflight", "env", "pass" if not missing else "fail",
        "required tools present" if not missing else f"missing: {', '.join(missing)}",
        "install the missing tools")


def check_profile(root: Path, platform: str, checks: list[dict]) -> None:
    p = root / ".sdlc/agent-profile.json"
    if not p.is_file():
        add(checks, "profile.local", "static", "degraded", "no .sdlc/agent-profile.json",
            "run scripts/bootstrap-agent.sh --apply --local")
        return
    data = load_json(p, {})
    p_platform = str(data.get("platform") or "")
    status = "pass" if p_platform == platform else "degraded"
    add(checks, "profile.local", "static", status,
        f"platform={p_platform or '?'} (detected {platform})", "re-run scripts/bootstrap-agent.sh")


def probe_prompt(platform: str, probe_id: str) -> str:
    return f"""You are performing a read-only readiness probe for the AI-Native SDLC framework.
Do not modify source files or configuration.
1. Read AGENTS.md and name the SDLC stage you would use for a read-only audit.
2. Read the matching SKILL.md under .agents/skills and record its path.
3. Run: bash scripts/sdlc --list-domains --json
4. Write .sdlc/probe/{probe_id}.json (create the directory) with exactly:
{{"schema":"{PROBE_SCHEMA}","platform":"{platform}","probeId":"{probe_id}","repoRoot":".","stage":"<stage>","skillsRead":["<path>"],"commands":["bash scripts/sdlc --list-domains --json"]}}
Return one line: probe written.
"""


def headless_parts(cmd_template: str) -> list[str]:
    parts = shlex.split(cmd_template)
    code_path = os.environ.get("CODEBUDDY_CODE_PATH", "")
    if code_path and parts and parts[0] in ("codebuddy", "cbc"):
        parts[0] = code_path
    return parts


def run_probe(root: Path, platform: str, cmd_template: str) -> tuple[bool, str]:
    probe_id = f"probe-{int(time.time())}"
    prompt = probe_prompt(platform, probe_id)
    parts = [prompt if p == "{prompt}" else p for p in headless_parts(cmd_template)]
    if prompt not in parts:
        return False, "headless command has no {prompt} placeholder"
    tmp = Path(tempfile.mkdtemp(prefix="sdlc-probe-"))
    repo = tmp / "repo"
    try:
        clone = subprocess.run(["git", "clone", "-q", "--local", str(root), str(repo)],
                               capture_output=True, text=True, timeout=60)
        if clone.returncode != 0:
            shutil.copytree(root, repo, ignore=shutil.ignore_patterns(
                ".git", "build", ".gradle", ".gradle-home", "node_modules",
                "dist", "target", "__pycache__", ".sdlc"))
        proc = subprocess.run(parts, cwd=repo, capture_output=True, text=True, timeout=240)
        artifact = repo / ".sdlc/probe" / f"{probe_id}.json"
        if not artifact.is_file():
            tail = (proc.stderr or proc.stdout or "")[-300:]
            return False, f"probe artifact missing (agent rc={proc.returncode}): {tail}"
        data = json.loads(artifact.read_text())
        if data.get("schema") != PROBE_SCHEMA:
            return False, f"bad probe schema: {data.get('schema')!r}"
        stage = str(data.get("stage") or "").strip()
        if not stage:
            return False, "probe stage missing"
        found = []
        for s in data.get("skillsRead") or []:
            p = Path(str(s))
            if not p.is_absolute():
                p = repo / p
            if p.exists():
                found.append(str(s))
        if not found:
            return False, f"no readable skill in probe skillsRead: {data.get('skillsRead')}"
        return True, f"stage={stage}; skill={found[0]}"
    except subprocess.TimeoutExpired:
        return False, "probe timed out (240s)"
    except (OSError, json.JSONDecodeError) as exc:
        return False, f"probe error: {exc}"
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def check_headless(cfg: dict, checks: list[dict], live: bool, root: Path, platform: str) -> None:
    cmd = str(cfg.get("headless", {}).get("cmd") or "")
    if not cmd:
        add(checks, "headless.command", "dynamic", "degraded",
            "no headless command declared", "add headless to config/agent-platforms.json")
        add(checks, "headless.probe", "dynamic", "skip", "no headless command")
        return
    if not live:
        add(checks, "headless.command", "dynamic", "skip", cmd,
            "run agent-doctor --live to execute the probe")
        add(checks, "headless.probe", "dynamic", "skip", "live probe not requested")
        return
    exe = headless_parts(cmd)[0] if cmd else ""
    if not exe or not (Path(exe).is_file() or shutil.which(exe)):
        add(checks, "headless.command", "dynamic", "degraded",
            f"{exe or cmd} not on PATH", "install the platform CLI or pass the right --platform")
        add(checks, "headless.probe", "dynamic", "skip", "CLI unavailable")
        return
    add(checks, "headless.command", "dynamic", "pass", cmd, "")
    ok, evidence = run_probe(root, platform, cmd)
    add(checks, "headless.probe", "dynamic", "pass" if ok else "fail", evidence,
        "ensure the headless command can Read/Write/Bash in a temp clone")


def level_of(checks: list[dict], platform: str, cfg: dict) -> str:
    statuses = {c["id"]: c["status"] for c in checks}
    hooks_mode = cfg.get("hooks", {}).get("mode", "git-only")
    level = "none"
    for lv in LEVELS:
        ok = True
        for cid in LEVEL_CHECKS[lv]:
            status = statuses.get(cid, "fail")
            if status == "pass":
                continue
            if status == "degraded" and cid == "hooks.wired" and hooks_mode in ("policy", "git-only"):
                continue
            ok = False
            break
        if not ok:
            break
        level = lv
    return level


def main() -> int:
    ap = argparse.ArgumentParser(description="Check framework readiness on an agent platform")
    ap.add_argument("--repo", default=str(DEFAULT_ROOT))
    ap.add_argument("--platform", default="")
    ap.add_argument("--required", default="")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--strict", action="store_true")
    ap.add_argument("--live", action="store_true", help="run the platform headless probe in a temp clone")
    args = ap.parse_args()

    root = Path(args.repo).resolve()
    rtype = repo_type(root)
    platform = args.platform or detect_platform(root)
    cfg = platform_cfg(root, platform)
    required = required_level(root, rtype, args.required or None)

    checks: list[dict] = []
    check_instructions(root, platform, cfg, checks)
    check_skills(root, platform, cfg, checks)
    check_subagents(root, platform, cfg, rtype, checks)
    check_hooks(root, platform, cfg, rtype, checks)
    check_contract(root, platform, checks)
    check_sdlc(root, checks)
    check_docs(root, checks)
    check_env(root, checks)
    check_profile(root, platform, checks)
    check_headless(cfg, checks, args.live, root, platform)

    level = level_of(checks, platform, cfg)
    summary = {s: sum(1 for c in checks if c["status"] == s) for s in ("pass", "degraded", "fail", "skip")}
    idx = LEVELS.index(level) if level in LEVELS else -1
    ok = idx >= LEVELS.index(required)
    if args.strict and summary["degraded"]:
        ok = False
    result = {
        "schema": "sdlc/agent-doctor/v1",
        "platform": platform,
        "repoType": rtype,
        "repoRoot": str(root),
        "level": level,
        "required": required,
        "ok": ok,
        "checks": checks,
        "summary": summary,
    }

    if args.json:
        print(json.dumps(result, indent=2, ensure_ascii=False))
    else:
        print(f"agent-doctor: platform={platform} repo={rtype} level={level} required={required}")
        for c in checks:
            print(f"{c['status'].upper():<9} {c['id']:<24} {c['evidence']}")
        print(f"summary: {summary['pass']} pass, {summary['degraded']} degraded, "
              f"{summary['fail']} fail, {summary['skip']} skip")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
