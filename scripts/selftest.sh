#!/usr/bin/env bash
# scripts/selftest.sh — end-to-end self-test of the framework.
# Generates a demo project + 2 service repos in a temp dir, runs the collect/analyze/promote/sync
# loop, and asserts the artifacts. Used by CI and humans. Does not touch the workspace.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
pass=0; fail=0
ok() { echo "PASS: $1"; pass=$((pass+1)); }
bad() { echo "FAIL: $1"; fail=$((fail+1)); }

# 1. scaffold
"$ROOT/scripts/new-project.sh" demo "$WORK/demo-control-plane" >/dev/null
[ -f "$WORK/demo-control-plane/loop/04-build/services.json" ] && ok "new-project creates control-plane repo" || bad "new-project"
[ -f "$WORK/demo-control-plane/scripts/analyze-reports.sh" ] && ok "control-plane repo is self-contained" || bad "self-contained"
[ -f "$WORK/demo-control-plane/scripts/signoff.py" ] && ok "control-plane ships the sign-off web tool" || bad "signoff tool"
( cd "$WORK/demo-control-plane" && bash scripts/validate-project.sh . >/dev/null ) && ok "fresh control-plane repo validates (empty registry, no reports)" || bad "validate empty project"
[ -f "$WORK/demo-control-plane/.githooks/pre-commit" ] && [ -f "$WORK/demo-control-plane/hooks/no-secrets.sh" ] \
  && ok "control-plane repo ships the git hooks" || bad "control-plane hooks shipped"
[ "$(git -C "$WORK/demo-control-plane" config core.hooksPath 2>/dev/null)" = ".githooks" ] \
  && ok "control-plane repo enables core.hooksPath" || bad "control-plane core.hooksPath"
[ -f "$WORK/demo-control-plane/scripts/install-hooks.sh" ] && [ -f "$WORK/demo-control-plane/.claude/settings.json" ] \
  && ok "control-plane repo ships install-hooks.sh and agent settings" || bad "control-plane agent wiring"
mkdir -p "$WORK/demo-control-plane/execution/build/speaker"
printf '{}\n' > "$WORK/demo-control-plane/execution/build/speaker/report.json"
if ( cd "$WORK/demo-control-plane" && printf '{"tool_input":{"file_path":"%s"}}' \
    "execution/build/speaker/report.json" | bash hooks/protect-paths.sh ) >/dev/null 2>&1; then
  ok "protect-paths allows execution/<stage> artifacts"
else
  bad "protect-paths allows execution artifacts"
fi
[ -f "$WORK/demo-control-plane/docs/spec-template.md" ] && [ -f "$WORK/demo-control-plane/docs/plan-template.md" ] \
  && [ -f "$WORK/demo-control-plane/docs/runbook-rollback-deploy.md" ] \
  && [ -f "$WORK/demo-control-plane/docs/github-automation.md" ] \
  && ok "control-plane ships the docs its skills reference" || bad "control-plane referenced docs"
( cd "$WORK/demo-control-plane" && bash scripts/sdlc --list-domains --json ) > "$WORK/cp-domains.json" 2>/dev/null
jq -e '.domains[] | select(.name=="gate" and .available==true)' "$WORK/cp-domains.json" >/dev/null 2>&1 \
  && ok "control-plane exposes the gate domain" || bad "control-plane gate domain"
if ( cd "$WORK/demo-control-plane" && bash scripts/sdlc --help ) | grep -q 'gate queue'; then
  ok "control-plane help advertises the gate domain"
else
  bad "control-plane help gate"
fi
bash scripts/preflight.sh --json | jq -e '.ok' >/dev/null 2>&1 \
  && ok "preflight reports the framework environment ready" || bad "preflight"
bash scripts/agent-doctor.sh --platform claude --json > "$WORK/fw-doctor.json" 2>/dev/null
jq -e '.ok==true and (.checks[]|select(.id=="hooks.fail_closed" and .status=="pass"))' "$WORK/fw-doctor.json" >/dev/null 2>&1 \
  && ok "agent-doctor reaches the required level on the framework" || bad "agent-doctor framework"
bash scripts/link-check.sh --json | jq -e '.ok==true' >/dev/null 2>&1 \
  && ok "framework docs have no broken relative links" || bad "link-check framework"
[ -f "$ROOT/.github/workflows/agent-compat.yml" ] && grep -q "agent-doctor" "$ROOT/.github/workflows/agent-compat.yml" \
  && ok "agent compatibility CI matrix is present" || bad "agent-compat workflow"
( cd "$WORK/demo-control-plane" && bash scripts/agent-doctor.sh --platform claude --json ) > "$WORK/cp-doctor.json" 2>/dev/null
jq -e '.ok==true and .level=="C4"' "$WORK/cp-doctor.json" >/dev/null 2>&1 \
  && ok "agent-doctor reaches C4 on the control plane" || bad "agent-doctor control plane"
[ -f "$WORK/demo-control-plane/CODEBUDDY.md" ] && [ -f "$WORK/demo-control-plane/.codebuddy/settings.json" ] \
  && [ -d "$WORK/demo-control-plane/.codebuddy/skills" ] && [ -d "$WORK/demo-control-plane/.codebuddy/agents" ] \
  && ok "control-plane ships the WorkBuddy adapter" || bad "control-plane WorkBuddy adapter"
( cd "$WORK/demo-control-plane" && bash scripts/agent-doctor.sh --platform workbuddy --json ) > "$WORK/cp-workbuddy.json" 2>/dev/null
jq -e '.ok==true and .level=="C4"' "$WORK/cp-workbuddy.json" >/dev/null 2>&1 \
  && ok "agent-doctor reaches C4 for WorkBuddy on the control plane" || bad "agent-doctor WorkBuddy control plane"
[ "$("$ROOT/scripts/new-project.sh" --print-name demo)" = "demo-control-plane" ] && ok "naming: project control repo -> <project>-control-plane" || bad "naming control-plane"
if "$ROOT/scripts/new-project.sh" demo "$WORK/wrong-control-name" >/dev/null 2>&1; then
  bad "control-plane naming gate rejects non-conforming target"
else
  ok "control-plane naming gate rejects non-conforming target"
fi

# 1b. repo naming rules (--print-name derives the repo dir without side effects)
name_of() { "$ROOT/scripts/new-service-repo.sh" --print-name "$1" "$2" "$WORK/demo-control-plane" 2>/dev/null; }
[ "$(name_of business speaker)" = "demo-speaker-management" ] && ok "naming: business -> <project>-<service>-management" || bad "naming business"
[ "$(name_of gateway api)" = "demo-api-gateway" ] && ok "naming: gateway -> <project>-<usage>-gateway" || bad "naming gateway"
[ "$(name_of infra aws)" = "demo-aws-infra" ] && ok "naming: infra -> <project>-<cloud>-infra" || bad "naming infra"
[ "$(name_of config-server config-server)" = "demo-config-server" ] && ok "naming: config-server -> <project>-config-server" || bad "naming config-server"
[ "$(name_of configuration-data prod)" = "demo-prod-configuration-data" ] && ok "naming: configuration-data prod" || bad "naming prod config"
[ "$(name_of configuration-data devops)" = "demo-devops-configuration-data" ] && ok "naming: configuration-data devops" || bad "naming devops config"
if "$ROOT/scripts/new-service-repo.sh" business speaker "$WORK/demo-control-plane" "$WORK/wrong-repo-name" >/dev/null 2>&1; then
  bad "naming gate rejects non-conforming target"
else
  ok "naming gate rejects non-conforming target"
fi

"$ROOT/scripts/new-service-repo.sh" business order-service "$WORK/demo-control-plane" "$WORK/demo-order-service-management" >/dev/null
"$ROOT/scripts/new-service-repo.sh" frontend-vue web-portal "$WORK/demo-control-plane" "$WORK/demo-web-portal-management" >/dev/null
"$ROOT/scripts/new-service-repo.sh" configuration-data devops "$WORK/demo-control-plane" "$WORK/demo-devops-configuration-data" >/dev/null
[ -f "$WORK/demo-devops-configuration-data/service.json" ] && ok "configuration-data template generates a repo" || bad "configuration-data template"
[ "$(jq -r .type "$WORK/demo-devops-configuration-data/service.json")" = "configuration-data" ] && ok "configuration-data service.json type" || bad "configuration-data type"
[ -f "$WORK/demo-order-service-management/.sdlc/config.json" ] && ok "new-service-repo creates service repo" || bad "new-service-repo"
[ -d "$WORK/demo-order-service-management/.agents/skills" ] && ok "D8: .agents/skills present" || bad "D8 skills"
[ -f "$WORK/demo-order-service-management/.github/workflows/collect.yml" ] && ok "service repo collect workflow (C1)" || bad "collect workflow"
[ -f "$WORK/demo-order-service-management/scripts/upload-report.sh" ] && ok "service repo upload script (C2)" || bad "upload script"
[ -f "$WORK/demo-order-service-management/scripts/app-verify.sh" ] && ok "service repo unified verify CLI" || bad "app-verify"
[ -f "$WORK/demo-order-service-management/scripts/check-endpoints.sh" ] && ok "service repo ships the endpoint check" || bad "endpoint check shipped"
grep -q 'out-of-order: true' "$WORK/demo-order-service-management/src/main/resources/application.yml" \
  && ok "business template allows timestamped out-of-order Flyway migrations" || bad "flyway out-of-order"
[ -f "$WORK/demo-order-service-management/feature-map.md" ] && ok "feature map seeded" || bad "feature-map"
[ -f "$WORK/demo-order-service-management/scripts/autopilot-gate.sh" ] && ok "trust ladder autopilot gate" || bad "autopilot-gate"
[ -f "$WORK/demo-order-service-management/scripts/scan-findings.sh" ] && ok "scanner findings tooling" || bad "scan-findings"
[ -f "$WORK/demo-order-service-management/findings/inbox.md" ] && ok "findings inbox seeded" || bad "findings inbox"
[ -f "$WORK/demo-order-service-management/docs/spec-template.md" ] && [ -f "$WORK/demo-order-service-management/docs/plan-template.md" ] \
  && [ -f "$WORK/demo-order-service-management/docs/runbook-rollback-deploy.md" ] \
  && [ -f "$WORK/demo-order-service-management/docs/github-automation.md" ] \
  && ok "service repo ships the docs its skills reference" || bad "service referenced docs"
( cd "$WORK/demo-order-service-management" && bash scripts/sdlc --list-domains --json ) > "$WORK/svc-domains.json" 2>/dev/null
jq -e '.domains[] | select(.name=="gate" and .available==false)' "$WORK/svc-domains.json" >/dev/null 2>&1 \
  && ok "service repo does not advertise the control-plane gate domain" || bad "service gate domain"
if ( cd "$WORK/demo-order-service-management" && bash scripts/sdlc --help ) | grep -q 'gate queue'; then
  bad "service repo help hides unavailable domains"
else
  ok "service repo help hides unavailable domains"
fi
if jq -r '.domains[] | select(.available==true) | .scripts[]' "$WORK/svc-domains.json" 2>/dev/null \
   | while IFS= read -r s; do [ -f "$WORK/demo-order-service-management/scripts/$s" ] || exit 1; done; then
  ok "every advertised sdlc domain has its target script"
else
  bad "sdlc domain target missing"
fi
svc_push_out="$( cd "$WORK/demo-order-service-management" && bash scripts/sdlc push verify 2>&1 || true )"
if printf '%s' "$svc_push_out" | grep -q -E "required: cmd|invalid choice"; then
  bad "sdlc push passes the subcommand through"
else
  ok "sdlc push passes the subcommand through"
fi
svc_gate_out="$( cd "$WORK/demo-order-service-management" && bash scripts/sdlc gate list 2>&1 || true )"
if printf '%s' "$svc_gate_out" | grep -q -E "control-plane only|not available"; then
  ok "sdlc gate explains the control-plane-only domain"
else
  bad "sdlc gate hint"
fi
if grep -q "framework-selftest.yml" "$WORK/demo-order-service-management/hooks/README.md"; then
  bad "generated hooks README does not point at the framework-only CI file"
else
  ok "generated hooks README does not point at the framework-only CI file"
fi
SE="$WORK/scan-empty"
mkdir -p "$SE/scripts" "$SE/src/main/resources"
cp "$ROOT/scripts/scan-findings.sh" "$SE/scripts/"
printf 'server:\n  port: 1\n' > "$SE/src/main/resources/application.yml"
( cd "$SE" && bash scripts/scan-findings.sh >/dev/null 2>&1 ) \
  && ok "scan-findings tolerates zero matches" || bad "scan-findings zero-match"
( cd "$WORK/demo-order-service-management" && bash scripts/agent-doctor.sh --platform claude --json ) > "$WORK/svc-doctor-claude.json" 2>/dev/null
jq -e '.ok==true and (.level|IN("C3","C4","C5")) and ([.checks[]|select(.id=="hooks.fail_closed" and .status=="pass")]|length==1)' \
  "$WORK/svc-doctor-claude.json" >/dev/null 2>&1 \
  && ok "agent-doctor reaches C3 on a generated service repo" || bad "agent-doctor service"
( cd "$WORK/demo-order-service-management" && bash scripts/agent-doctor.sh --platform generic --json ) > "$WORK/svc-doctor-generic.json" 2>/dev/null
jq -e '.ok==true and .level=="C3"' "$WORK/svc-doctor-generic.json" >/dev/null 2>&1 \
  && ok "agent-doctor keeps a git-only platform at C3" || bad "agent-doctor generic platform"
( cd "$WORK/demo-order-service-management" && bash scripts/bootstrap-agent.sh --check --json --platform claude ) > "$WORK/svc-bootstrap.json" 2>/dev/null
jq -e '.applied==false and .doctor.ok==true' "$WORK/svc-bootstrap.json" >/dev/null 2>&1 \
  && ok "bootstrap --check is read-only and reports readiness" || bad "bootstrap check"
( cd "$WORK/demo-order-service-management" && bash scripts/bootstrap-agent.sh --apply --json --platform claude ) > "$WORK/svc-bootstrap-apply.json" 2>/dev/null
jq -e '.applied==true and .doctor.ok==true' "$WORK/svc-bootstrap-apply.json" >/dev/null 2>&1 \
  && [ -f "$WORK/demo-order-service-management/.sdlc/agent-profile.json" ] \
  && ok "bootstrap --apply writes the local profile" || bad "bootstrap apply"
[ -f "$WORK/demo-order-service-management/CODEBUDDY.md" ] && [ -f "$WORK/demo-order-service-management/.codebuddy/settings.json" ] \
  && [ -d "$WORK/demo-order-service-management/.codebuddy/skills" ] && [ -d "$WORK/demo-order-service-management/.codebuddy/agents" ] \
  && ok "service repo ships the WorkBuddy adapter" || bad "service WorkBuddy adapter"
( cd "$WORK/demo-order-service-management" && bash scripts/agent-doctor.sh --platform workbuddy --json ) > "$WORK/svc-workbuddy.json" 2>/dev/null
jq -e '.ok==true and (.level|IN("C3","C4"))' "$WORK/svc-workbuddy.json" >/dev/null 2>&1 \
  && ok "agent-doctor reaches C3+ for WorkBuddy on a generated service" || bad "agent-doctor WorkBuddy service"
( cd "$WORK/demo-order-service-management" && bash scripts/bootstrap-agent.sh --check --json --platform workbuddy ) > "$WORK/svc-workbuddy-bootstrap.json" 2>/dev/null
jq -e '.doctor.ok==true' "$WORK/svc-workbuddy-bootstrap.json" >/dev/null 2>&1 \
  && ok "bootstrap --check recognizes WorkBuddy" || bad "bootstrap WorkBuddy"
[ -f "$WORK/demo-order-service-management/scripts/link-check.sh" ] \
  && ( cd "$WORK/demo-order-service-management" && bash scripts/link-check.sh --json | jq -e '.ok==true' >/dev/null ) \
  && ok "generated service repo docs have no broken links" || bad "link-check service"
FL="$WORK/fake-live"
mkdir -p "$FL/.agents/skills/probe" "$FL/scripts" "$FL/config"
printf '# AGENTS.md\n\nSDLC framework probe repo.\n' > "$FL/AGENTS.md"
printf -- '---\nname: probe\ndescription: probe skill\n---\n# Probe\n' > "$FL/.agents/skills/probe/SKILL.md"
cat > "$FL/scripts/sdlc" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = "--list-domains" ]; then
  printf '%s\n' '{"schema":"sdlc/domains/v1","repoRoot":".","domains":[]}'
  exit 0
fi
exit 0
EOF
chmod +x "$FL/scripts/sdlc"
cat > "$FL/config/agent-platforms.json" <<'EOF'
{"schema":"sdlc/agent-platforms/v1","platforms":{"fake":{"instructions":{"mode":"native","file":"AGENTS.md"},"skills":{"mode":"native","path":".agents/skills"},"subagents":{"mode":"unsupported"},"hooks":{"mode":"git-only"},"headless":{"cmd":"fake-agent {prompt}"}}}}
EOF
cat > "$FL/scripts/fake-agent" <<'EOF'
#!/usr/bin/env bash
prompt="$1"
path="$(printf '%s' "$prompt" | grep -o '\.sdlc/probe/[^ ]*\.json' | head -1)"
mkdir -p .sdlc/probe
cat > "$path" <<'JSON'
{"schema":"sdlc/agent-probe/v1","platform":"fake","probeId":"probe","repoRoot":".","stage":"audit","skillsRead":[".agents/skills/probe/SKILL.md"],"commands":["bash scripts/sdlc --list-domains --json"]}
JSON
echo "probe written"
EOF
chmod +x "$FL/scripts/fake-agent"
( cd "$FL" && git init -q && git add -A && git -c user.email=t@e -c user.name=t commit -qm init )
PATH="$FL/scripts:$PATH" bash "$ROOT/scripts/agent-doctor.sh" --repo "$FL" --platform fake --live --required C1 --json > "$WORK/fake-live-doctor.json" 2>/dev/null || true
jq -e '.checks[]|select(.id=="headless.probe" and .status=="pass")' "$WORK/fake-live-doctor.json" >/dev/null 2>&1 \
  && ok "agent-doctor --live validates a headless probe in a temp clone" || bad "agent-doctor live probe"
[ -f "$WORK/demo-order-service-management/.githooks/pre-commit" ] && [ -f "$WORK/demo-order-service-management/hooks/no-secrets.sh" ] \
  && ok "service repo ships the git hooks" || bad "git hooks shipped"
[ "$(git -C "$WORK/demo-order-service-management" config core.hooksPath 2>/dev/null)" = ".githooks" ] \
  && ok "service repo enables core.hooksPath" || bad "core.hooksPath"
if ns_out="$( cd "$WORK/demo-order-service-management" \
    && printf 'AKIA%s\n' 'ABCDEFGHIJKLMNOP' > leak.txt \
    && git add leak.txt && git commit -q -m "leak" 2>&1 )"; then
  bad "installed pre-commit blocks a secret"
else
  printf '%s' "$ns_out" | grep -q 'no-secrets' && ok "installed pre-commit blocks a secret" || bad "installed pre-commit blocks a secret"
fi
( cd "$WORK/demo-order-service-management" && git reset -q && rm -f leak.txt )
[ -f "$WORK/demo-order-service-management/scripts/install-hooks.sh" ] && [ -f "$WORK/demo-order-service-management/.claude/settings.json" ] \
  && ok "service repo ships install-hooks.sh and agent settings" || bad "service repo agent wiring"
git -C "$WORK/demo-order-service-management" config --unset core.hooksPath 2>/dev/null || true
( cd "$WORK/demo-order-service-management" && bash scripts/install-hooks.sh >/dev/null ) \
  && [ "$(git -C "$WORK/demo-order-service-management" config core.hooksPath 2>/dev/null)" = ".githooks" ] \
  && ok "install-hooks.sh enables the hooks" || bad "install-hooks.sh"
( cd "$WORK/demo-order-service-management" && bash scripts/install-hooks.sh >/dev/null ) \
  && ok "install-hooks.sh is idempotent" || bad "install-hooks.sh idempotent"
jq -e '.hooks.SessionStart[0].hooks[0].command | test("bootstrap-agent|install-hooks")' \
  "$WORK/demo-order-service-management/.claude/settings.json" >/dev/null 2>&1 \
  && ok "agent settings install the hooks on session start" || bad "session-start wiring"
[ -x "$WORK/demo-order-service-management/.githooks/commit-msg" ] \
  && ok "service repo ships the commit-msg gate" || bad "commit-msg shipped"
printf 'nope\n' > "$WORK/msg-bad.txt"
if ( cd "$WORK/demo-order-service-management" && bash .githooks/commit-msg "$WORK/msg-bad.txt" ) >/dev/null 2>&1; then
  bad "commit-msg rejects an untyped message"
else
  ok "commit-msg rejects an untyped message"
fi
printf '[AI-Agent] #N/A feat: add endpoint\n' > "$WORK/msg-good.txt"
( cd "$WORK/demo-order-service-management" && bash .githooks/commit-msg "$WORK/msg-good.txt" >/dev/null 2>&1 ) \
  && ok "commit-msg accepts the ticket-based format" || bad "commit-msg accepts the ticket-based format"
printf 'feat(speaker): legacy format\n' > "$WORK/msg-legacy.txt"
if ( cd "$WORK/demo-order-service-management" && bash .githooks/commit-msg "$WORK/msg-legacy.txt" ) >/dev/null 2>&1; then
  bad "commit-msg rejects the legacy type(scope) format"
else
  ok "commit-msg rejects the legacy type(scope) format"
fi
if printf '{"tool_input":{"command":"git commit -m \\"bad message\\""}}' | bash "$ROOT/hooks/commit-guard.sh" >/dev/null 2>&1; then
  bad "commit-guard blocks a bad subject before execution"
else
  ok "commit-guard blocks a bad subject before execution"
fi
printf '{"tool_input":{"command":"git commit -m \\"[AI-Agent] #N/A feat: ok\\""}}' | bash "$ROOT/hooks/commit-guard.sh" >/dev/null 2>&1 \
  && ok "commit-guard allows a conforming subject" || bad "commit-guard allows a conforming subject"
if printf '{"tool_input":{"command":"git commit -m bad"}}' | bash "$ROOT/hooks/commit-guard.sh" >/dev/null 2>&1; then
  bad "commit-guard blocks an unquoted bad subject"
else
  ok "commit-guard blocks an unquoted bad subject"
fi
if printf '{"tool_input":{"command":"git commit -am bad"}}' | bash "$ROOT/hooks/commit-guard.sh" >/dev/null 2>&1; then
  bad "commit-guard blocks a combined -am bad subject"
else
  ok "commit-guard blocks a combined -am bad subject"
fi
if printf '{"tool_input":{"command":"git commit --message=bad"}}' | bash "$ROOT/hooks/commit-guard.sh" >/dev/null 2>&1; then
  bad "commit-guard blocks a bare --message=bad subject"
else
  ok "commit-guard blocks a bare --message=bad subject"
fi
printf '{"tool_input":{"command":"git commit -am \\"[AI-Agent] #N/A feat: ok\\""}}' | bash "$ROOT/hooks/commit-guard.sh" >/dev/null 2>&1 \
  && ok "commit-guard allows a combined conforming subject" || bad "commit-guard allows a combined conforming subject"
# Branch policy: release* requires a PR; every other branch may be pushed directly.
mkdir -p "$WORK/gate-repo/.githooks"
cp "$ROOT/.githooks/pre-push" "$WORK/gate-repo/.githooks/pre-push"
( cd "$WORK/gate-repo" && git init -q && git checkout -q -b main \
  && git -c user.name=gate -c user.email=gate@example.com commit -q --allow-empty -m "chore: init" )
( cd "$WORK/gate-repo" && SDL_SKIP_VERIFY=1 SDL_SKIP_REASON=selftest bash .githooks/pre-push >/dev/null 2>&1 ) \
  && ok "pre-push allows a direct push to main" || bad "pre-push direct push to main"
( cd "$WORK/gate-repo" && git checkout -q -b release/1.0 )
if ( cd "$WORK/gate-repo" && SDL_SKIP_VERIFY=1 SDL_SKIP_REASON=selftest bash .githooks/pre-push >/dev/null 2>&1 ); then
  bad "pre-push requires a PR for release branches"
else
  ok "pre-push requires a PR for release branches"
fi
git -C "$WORK/gate-repo" checkout -q main
if ( cd "$WORK/gate-repo" && printf 'refs/heads/release/9.9 %s refs/heads/release/9.9 %s\n' \
    "$(git rev-parse main)" "" | SDL_SKIP_VERIFY=1 SDL_SKIP_REASON=selftest bash .githooks/pre-push ) >/dev/null 2>&1; then
  bad "pre-push blocks a release ref pushed from another branch"
else
  ok "pre-push blocks a release ref pushed from another branch"
fi
# skip-verify requires a reason and records the evidence file
if ( cd "$WORK/gate-repo" && SDL_SKIP_VERIFY=1 bash .githooks/pre-push >/dev/null 2>&1 ); then
  bad "skip-verify requires a reason"
else
  ok "skip-verify requires a reason"
fi
( cd "$WORK/gate-repo" && SDL_SKIP_VERIFY=1 SDL_SKIP_REASON=selftest bash .githooks/pre-push >/dev/null 2>&1 )
gate_sha="$(git -C "$WORK/gate-repo" rev-parse HEAD)"
[ "$(jq -r '.skipped' "$WORK/gate-repo/.sdlc/verify/$gate_sha.json" 2>/dev/null)" = "true" ] \
  && ok "skip-verify writes the verification record" || bad "verify record"
# Strict gate evidence is opt-in via loop/04-build/gates/strict.
DPACK="$WORK/demo-control-plane/knowledge/pack.json"
jq '.items += [{id:"P-demo-nogate",type:"constraint",scope:"project",title:"no gate probe",
  statement:"no gate probe",owner:"tester",status:"active",enforcement:"deterministic",
  provenance:[],path:"knowledge/constraints/P-demo-nogate.md"}]' "$DPACK" > "$WORK/dpack.tmp" && mv "$WORK/dpack.tmp" "$DPACK"
( cd "$WORK/demo-control-plane" && bash .githooks/pre-push </dev/null ) >/dev/null 2>&1 \
  && ok "pre-push warns without the strict marker" || bad "pre-push default gate evidence"
mkdir -p "$WORK/demo-control-plane/loop/04-build/gates"
printf 'strict\n' > "$WORK/demo-control-plane/loop/04-build/gates/strict"
if ( cd "$WORK/demo-control-plane" && bash .githooks/pre-push </dev/null ) >/dev/null 2>&1; then
  bad "pre-push strict fails on missing gate evidence"
else
  ok "pre-push strict fails on missing gate evidence"
fi
rm -f "$WORK/demo-control-plane/loop/04-build/gates/strict"
jq 'del(.items[]|select(.id=="P-demo-nogate"))' "$DPACK" > "$WORK/dpack.tmp" && mv "$WORK/dpack.tmp" "$DPACK"
[ -f "$WORK/demo-control-plane/scripts/intake.sh" ] && ok "management intake script" || bad "intake script"
( cd "$WORK/demo-control-plane" && bash scripts/intake.sh >/dev/null ) && \
  [ -n "$(ls "$WORK/demo-control-plane/intake/candidates/"*.md 2>/dev/null || true)" ] && \
  ok "intake clusters signals into candidates" || bad "intake candidate"
( cd "$WORK/demo-control-plane" && bash scripts/intake-signal.sh onboarding "Slack: signup slow" "body" >/dev/null )
sig="$(ls "$WORK/demo-control-plane/intake/signals/"*.md 2>/dev/null | grep -v 'README.md' | grep -v 'example-signal' | head -1 || true)"
[ -n "$sig" ] && ok "intake-signal writes a channel signal" || bad "intake-signal"
[ -f "$WORK/demo-web-portal-management/package.json" ] && ok "frontend-vue template has build content" || bad "frontend-vue build"

# 2. registry
[ "$(jq '.services|length' "$WORK/demo-control-plane/loop/04-build/services.json")" = "3" ] && ok "registry has 3 services" || bad "registry"
demo_pack_ver="$(jq -r '.metadata.version' "$WORK/demo-control-plane/knowledge/pack.json")"
[ "$(jq -r '.cognitionPack.version' "$WORK/demo-order-service-management/service.json")" = "$demo_pack_ver" ] \
  && ok "new service auto-pins the current cognition pack" || bad "new service auto-pin"
CTX="$WORK/demo-order-service-management"
[ -f "$CTX/sdlc/context-registry.json" ] && [ -f "$CTX/scripts/context-audit.sh" ] \
  && ok "service repo ships a context registry" || bad "context registry shipped"
[ -f "$CTX/scripts/sdlc" ] && [ -f "$CTX/scripts/sdlc.py" ] \
  && ok "service repo ships the sdlc entrypoint" || bad "sdlc entrypoint"
( cd "$CTX" && bash scripts/sdlc --help | grep -q 'task' ) \
  && ok "sdlc help lists domains" || bad "sdlc help"
( cd "$CTX" && bash scripts/sdlc context audit --strict --json | jq -e '.ok==true' >/dev/null ) \
  && ok "sdlc routes context audit" || bad "sdlc context route"
( cd "$CTX" && bash scripts/sdlc api validate --json | jq -e '.ok==true' >/dev/null ) \
  && ok "sdlc routes api validate" || bad "sdlc api route"
( cd "$CTX" && bash scripts/context-audit.sh . --strict --json | jq -e '.ok==true' >/dev/null ) \
  && ok "context audit passes on the template registry" || bad "context audit"
ctx1="$(cd "$CTX" && bash scripts/context-audit.sh . --snapshot --json | jq -r '.contextHash')"
ctx2="$(cd "$CTX" && bash scripts/context-audit.sh . --snapshot --json | jq -r '.contextHash')"
[ -n "$ctx1" ] && [ "$ctx1" = "$ctx2" ] \
  && ok "context snapshot is deterministic" || bad "context snapshot"
cp "$CTX/sdlc/context-registry.json" "$WORK/ctx-registry.json"
jq 'del(.entries[0].owner)' "$WORK/ctx-registry.json" > "$CTX/sdlc/context-registry.json.tmp" \
  && mv "$CTX/sdlc/context-registry.json.tmp" "$CTX/sdlc/context-registry.json"
if ( cd "$CTX" && bash scripts/context-audit.sh . --strict >/dev/null 2>&1 ); then
  bad "context audit rejects a missing owner"
else
  ok "context audit rejects a missing owner"
fi
jq '.entries[0].ttlDays=0' "$WORK/ctx-registry.json" > "$CTX/sdlc/context-registry.json.tmp" \
  && mv "$CTX/sdlc/context-registry.json.tmp" "$CTX/sdlc/context-registry.json"
if ( cd "$CTX" && bash scripts/context-audit.sh . --strict --now 2030-01-01T00:00:00Z >/dev/null 2>&1 ); then
  bad "context audit rejects a stale source in strict mode"
else
  ok "context audit rejects a stale source in strict mode"
fi
jq '.entries[0].trust="external" | .entries[0].load="always"' "$WORK/ctx-registry.json" > "$CTX/sdlc/context-registry.json.tmp" \
  && mv "$CTX/sdlc/context-registry.json.tmp" "$CTX/sdlc/context-registry.json"
if ( cd "$CTX" && bash scripts/context-audit.sh . --strict >/dev/null 2>&1 ); then
  bad "context audit forces external sources on-demand"
else
  ok "context audit forces external sources on-demand"
fi
cp "$WORK/ctx-registry.json" "$CTX/sdlc/context-registry.json"
( cd "$WORK/demo-control-plane" && bash scripts/context-audit.sh . --strict --json | jq -e '.ok==true' >/dev/null ) \
  && ok "control-plane context audit passes" || bad "control-plane context audit"
# Unified CognitionEntry: service scope + rendered MEMORY.
( cd "$CTX" && bash scripts/sdlc cognition add --scope service --type lesson \
    --statement "selftest memory lesson" --owner tester --json > "$WORK/cog-service.json" )
( cd "$CTX" && bash scripts/sdlc cognition list --scope service --json | jq -e '.[]|select(.statement=="selftest memory lesson" and .type=="lesson" and .status=="active")' >/dev/null ) \
  && ok "sdlc cognition adds an active service entry" || bad "cognition service add"
grep -q "selftest memory lesson" "$CTX/MEMORY.md" \
  && ok "active lesson renders into MEMORY.md" || bad "MEMORY render"
# HANDOFF is a plain file, not a cognition entry.
( cd "$CTX" && bash scripts/sdlc handoff write --task selftest-handoff --done "built" --next "test" \
    --blocked "none" --commands "make test" --evidence "report.json" >/dev/null )
[ -f "$CTX/HANDOFF.md" ] && [ -f "$CTX/sdlc/handoff/selftest-handoff.md" ] \
  && grep -q '## Done' "$CTX/HANDOFF.md" \
  && ok "sdlc handoff writes the task handoff" || bad "handoff write"
( cd "$CTX" && bash hooks/cognition-context.sh > "$WORK/handoff-hook.out" 2>&1 )
grep -q '任务交接' "$WORK/handoff-hook.out" \
  && ok "session start injects the handoff summary" || bad "handoff injection"

# 3. commit + collect twice (hash chain + candidates + session-log)
( cd "$WORK/demo-order-service-management" && mkdir -p sdlc/session-log \
  && printf '%s\n' '# session 20260101-0000' '' '## 人的指令' '- build the order status endpoint' '' '## 规则缺口' '- prefer RestClient over RestTemplate' > sdlc/session-log/20260101-0000.md \
  && echo "# demo" >> README.md && git add -A \
  && git commit -q -m "[AI-Agent] #N/A feat: order status [learn] prefer @ServiceConnection" \
  && bash .sdlc/collect.sh >/dev/null )
( cd "$WORK/demo-order-service-management" && echo "more" >> README.md && git add -A \
  && git commit -q -m "[AI-Agent] #N/A fix: null status [learn] prefer @ServiceConnection" && bash .sdlc/collect.sh >/dev/null )
REPORTS=( "$WORK/demo-control-plane/execution/build/order-service/reports/"*.json )
[ "${#REPORTS[@]}" -eq 2 ] && ok "two reports uploaded (idempotent)" || bad "reports count"
chain_ok=0
for f in "${REPORTS[@]}"; do [ -n "$(jq -r '.metadata.prevHash' "$f")" ] && chain_ok=1; done
[ "$chain_ok" -eq 1 ] && ok "hash chain: prevHash set" || bad "hash chain"
cand_total="$(jq '.spec.candidateKnowledge|length' "${REPORTS[@]}" | awk '{s+=$1} END{print s+0}')"
[ "$cand_total" -ge 1 ] && ok "candidate knowledge extracted" || bad "candidate knowledge"
session_ok=0
for f in "${REPORTS[@]}"; do
  jq -e '.spec.candidateKnowledge[]? | select(.evidenceRefs[]? | contains("session-log"))' "$f" >/dev/null 2>&1 && session_ok=1
done
[ "$session_ok" -eq 1 ] && ok "session-log derived candidate (D1)" || bad "session-log candidate"
( cd "$WORK/demo-order-service-management" && echo "no-learn" >> README.md && git add -A \
  && git commit -q -m "[AI-Agent] #N/A chore: no knowledge marker" && bash .sdlc/collect.sh >/dev/null )
no_learn_sha="$(git -C "$WORK/demo-order-service-management" rev-parse HEAD)"
no_learn_report="$(find "$WORK/demo-control-plane/execution" -name "$no_learn_sha.json" | head -1)"
[ -n "$no_learn_report" ] && [ "$(jq -r '.spec.stage' "$no_learn_report")" = "maintain" ] \
  && [ "$(jq '.candidateKnowledge|length' "$no_learn_report")" = "0" ] \
  && ok "commits without [learn] produce no candidate" || bad "candidate filter (no [learn])"
# Session-log guard (Stop hook): a work commit after the last log blocks once.
guard_rc=0
( cd "$WORK/demo-order-service-management" \
  && printf '{"stop_hook_active":false}\n' | CLAUDE_PROJECT_DIR="$PWD" bash hooks/session-log-guard.sh >/dev/null 2>&1 ) || guard_rc=$?
guard_active_rc=0
( cd "$WORK/demo-order-service-management" \
  && printf '{"stop_hook_active":true}\n' | CLAUDE_PROJECT_DIR="$PWD" bash hooks/session-log-guard.sh >/dev/null 2>&1 ) || guard_active_rc=$?
[ "$guard_rc" -eq 2 ] && [ "$guard_active_rc" -eq 0 ] \
  && ok "session-log guard blocks once when a session left no log" || bad "session-log guard"

# 4. analyze + validate
( cd "$WORK/demo-control-plane" && bash scripts/analyze-reports.sh . >/dev/null )
[ -f "$WORK/demo-control-plane/wiki/index.md" ] && ok "analyzer generates wiki" || bad "wiki"
prop="$(cd "$WORK/demo-control-plane" && ls knowledge/proposals/*.json 2>/dev/null | head -1 | xargs -n1 basename 2>/dev/null | sed 's/\.json$//' || true)"
[ -n "$prop" ] && ok "analyzer creates proposal (proposed, not active)" || bad "proposal"
rep_ok=0
for p in "$WORK/demo-control-plane/knowledge/proposals/"*.json; do
  [ -f "$p" ] || continue
  [ "$(jq -r '.repeat // false' "$p")" = "true" ] && rep_ok=1
done
[ "$rep_ok" -eq 1 ] && ok "distillation repeat detection (D4)" || bad "D4 repeat detection"
( cd "$WORK/demo-control-plane" && bash scripts/review-proposals.sh . >/dev/null )
review_file="$WORK/demo-control-plane/knowledge/reviews/$prop.json"
[ -f "$review_file" ] && [ -n "$(jq -r '.ai.suggestion // ""' "$review_file")" ] \
  && ok "AI proposal review generated" || bad "proposal review"
stats_out="$( cd "$WORK/demo-control-plane" && bash scripts/review-proposals.sh record "$prop" --decision promote-advisory --owner tester@example.com >/dev/null 2>&1; bash scripts/review-proposals.sh stats 2>&1 )"
printf '%s' "$stats_out" | grep -q "reviews with human decision: 1" \
  && ok "review decision recorded (agreement stats)" || { echo "  stats: $stats_out"; bad "review decision"; }
debt_id="$( cd "$WORK/demo-control-plane" && bash scripts/debt.sh add --kind tech --title "selftest debt" --priority P2 --due 2026-12-01 --owner tester --json | jq -r .id )"
( cd "$WORK/demo-control-plane" && bash scripts/debt.sh due --days 30 --json | jq -e --arg id "$debt_id" '.[]|select(.id==$id)' >/dev/null \
  && bash scripts/debt.sh close "$debt_id" --note selftest >/dev/null \
  && [ "$(jq -r --arg id "$debt_id" '.items[]|select(.id==$id)|.status' loop/07-maintain/debt/debt.json)" = "done" ] ) \
  && ok "debt registry add/due/close" || bad "debt registry"
( cd "$WORK/demo-control-plane" && bash scripts/validate-project.sh . >/dev/null ) && ok "validate-project passes" || bad "validate-project"

# 4b. report hash chain (prevHash + tamper detection)
( cd "$WORK/demo-control-plane" && bash scripts/verify-report-chain.sh . >/dev/null 2>&1 ) \
  && ok "report hash chain verifies" || bad "report hash chain"
chain_files="$(for f in "$WORK/demo-control-plane"/execution/*/*/reports/*.json; do
  printf '%s\t%s\n' "$(jq -r '.metadata.createdAt' "$f")" "$f"
done | sort | cut -f2)"
chain_first="$(printf '%s\n' "$chain_files" | head -1)"
if [ -n "$chain_first" ] && [ "$(printf '%s\n' "$chain_files" | grep -c .)" -ge 2 ]; then
  cp "$chain_first" "$WORK/chain.bak"
  jq '.spec.facts.commits=[]' "$chain_first" > "$WORK/chain.tmp" && mv "$WORK/chain.tmp" "$chain_first"
  if ( cd "$WORK/demo-control-plane" && bash scripts/verify-report-chain.sh . ) >/dev/null 2>&1; then
    bad "tampered report is detected"
  else
    ok "tampered report is detected"
  fi
  if ( cd "$WORK/demo-control-plane" && bash scripts/validate-project.sh . ) >/dev/null 2>&1; then
    bad "validate rejects a broken report chain"
  else
    ok "validate rejects a broken report chain"
  fi
  cp "$WORK/chain.bak" "$chain_first"
  [ -f "$WORK/demo-control-plane/execution/order-service/chain.jsonl" ] \
    && ok "chain ledger is generated" || bad "chain ledger"
  last_report="$(printf '%s\n' "$chain_files" | tail -1)"
  cp "$last_report" "$WORK/last.bak"
  jq '.spec.facts.commits=[]' "$last_report" > "$WORK/last.tmp" && mv "$WORK/last.tmp" "$last_report"
  if ( cd "$WORK/demo-control-plane" && bash scripts/validate-project.sh . ) >/dev/null 2>&1; then
    bad "validate detects a tampered newest report"
  else
    ok "validate detects a tampered newest report"
  fi
  cp "$WORK/last.bak" "$last_report"
  # Same-second reports must be ordered by fromSha, not timestamp/filename.
  TIE="$WORK/chain-tie"; mkdir -p "$TIE/execution/build/svc/reports"
  TA="$TIE/execution/build/svc/reports/zzzz.json"
  TB="$TIE/execution/build/svc/reports/aaaa.json"
  printf '%s\n' '{"apiVersion":"sdlc/v1","kind":"ExecutionReport","metadata":{"service":"svc","toSha":"zzzz","fromSha":"root","createdAt":"2026-01-01T00:00:00Z","prevHash":""},"spec":{"stage":"build"}}' > "$TA"
  TH="$(printf '%s' "$(cat "$TA")" | shasum -a 256 | awk '{print $1}')"
  printf '%s\n' '{"apiVersion":"sdlc/v1","kind":"ExecutionReport","metadata":{"service":"svc","toSha":"aaaa","fromSha":"zzzz","createdAt":"2026-01-01T00:00:00Z","prevHash":"'"$TH"'"},"spec":{"stage":"build"}}' > "$TB"
  ( cd "$TIE" && bash "$ROOT/scripts/verify-report-chain.sh" . >/dev/null 2>&1 ) \
    && ok "same-second reports are ordered by fromSha" || bad "same-second chain order"
  ( cd "$TIE" && bash "$ROOT/scripts/chain-ledger.sh" . --write >/dev/null 2>&1 \
    && bash "$ROOT/scripts/chain-ledger.sh" . --check >/dev/null 2>&1 ) \
    && ok "same-second ledger is deterministic" || bad "same-second ledger"
else
  bad "report chain fixture (need >=2 reports)"
fi
[ -f "$WORK/demo-control-plane/loop/05-test/results.md" ] && ok "test management results (E1)" || bad "test results (E1)"
[ -f "$WORK/demo-control-plane/wiki/dora.md" ] && ok "DORA metrics (E2)" || bad "dora (E2)"
# Simulate a deploy report to exercise DORA lead-time computation.
DEP_DIR="$WORK/demo-control-plane/execution/deploy/order-service/reports"
mkdir -p "$DEP_DIR"
cp "$(ls "$WORK/demo-control-plane/execution/build/order-service/reports/"*.json | head -1)" "$DEP_DIR/deploy.json"
( cd "$WORK/demo-control-plane" && bash scripts/analyze-reports.sh . >/dev/null )
grep -qE 'Lead time for changes \| [0-9]' "$WORK/demo-control-plane/wiki/dora.md" && ok "DORA lead time computed (P2)" || bad "dora lead time"
[ -f "$WORK/demo-control-plane/wiki/harness.md" ] \
  && ok "analyzer generates the harness scorecard" || bad "harness scorecard"
# Scorecard aggregation with explicit metrics (unknown is not zero).
SCORE="$WORK/score-cp"
mkdir -p "$SCORE/execution/build/svc/reports"
printf '%s\n' '{"apiVersion":"sdlc/v1","kind":"ExecutionReport","metadata":{"service":"svc","createdAt":"2026-01-01T00:00:00Z"},"spec":{"metrics":{"agentRunStatus":"passed","durationMs":1200,"gateFailures":[],"reviewAttempts":1,"reviewFails":0,"acceptanceCases":2}}}' \
  > "$SCORE/execution/build/svc/reports/a.json"
python3 "$ROOT/scripts/harness-score.py" "$SCORE" --json > "$WORK/score.json"
jq -e '.tasksWithMetrics==1 and .unknownMetrics==0 and .firstPassRate==100 and .acceptanceCases==2' "$WORK/score.json" >/dev/null \
  && ok "harness scorecard aggregates metrics" || bad "harness score aggregation"

# 5. cognition closed loop (D2/D3)
if [ -n "$prop" ]; then
  ( cd "$WORK/demo-control-plane" && bash scripts/promote-proposal.sh . "$prop" tester@example.com deterministic >/dev/null )
  ver="$(jq -r '.metadata.version' "$WORK/demo-control-plane/knowledge/pack.json")"
  [ "$ver" != "0.1.0" ] && ok "promote-proposal bumps pack version ($ver)" || bad "pack version bump"
  [ -f "$WORK/demo-control-plane/knowledge/guardrails/$prop.md" ] && ok "deterministic guardrail stub" || bad "guardrail stub"
  [ -f "$WORK/demo-control-plane/knowledge/constraints/$prop.json" ] && ok "promoted item lands in knowledge/constraints" || bad "constraint directory"
  GQ="$WORK/demo-control-plane/loop/04-build/gates/queue.json"
  jq -e --arg id "$prop" '.items[]|select(.proposalId==$id and .status=="open")' "$GQ" >/dev/null 2>&1 \
    && ok "deterministic sign-off enqueues a gate task" || bad "gate queue enqueue"
  gate_hook="$( cd "$WORK/demo-control-plane" && bash hooks/cognition-context.sh 2>&1 )"
  printf '%s' "$gate_hook" | grep -q "门禁待办" && ok "session hook surfaces pending gates" || bad "gate queue hook"
  if ( cd "$WORK/demo-control-plane" && bash scripts/validate-project.sh . --strict ) >/dev/null 2>&1; then
    bad "strict validate fails without gate evidence"
  else
    ok "strict validate fails without gate evidence"
  fi
  ( cd "$WORK/demo-control-plane" && bash scripts/gate-queue.sh done "G-$prop" --evidence "selftest gate" >/dev/null )
  ( cd "$WORK/demo-control-plane" && bash scripts/validate-project.sh . --strict ) >/dev/null 2>&1 \
    && ok "strict validate passes with gate evidence" || bad "strict validate evidence"
  YESTERDAY="$(date -u -v-1d +%Y-%m-%d 2>/dev/null || date -u -d '1 day ago' +%Y-%m-%d)"
  ( cd "$WORK/demo-control-plane" && bash scripts/gate-queue.sh add --proposal P-demo-due \
      --title "due probe" --due "$YESTERDAY" >/dev/null )
  [ "$(cd "$WORK/demo-control-plane" && bash scripts/gate-queue.sh due --json | jq 'length')" -ge 1 ] \
    && ok "gate queue lists due tasks" || bad "gate queue due"
  printf '%s' "$( cd "$WORK/demo-control-plane" && bash scripts/gate-queue.sh report )" | grep -q 'P-demo-due' \
    && ok "gate queue report includes overdue tasks" || bad "gate queue report"
  printf '%s' "$( cd "$WORK/demo-control-plane" && bash hooks/cognition-context.sh )" | grep -q '逾期' \
    && ok "session hook surfaces overdue gate tasks" || bad "gate queue overdue hook"
  ( cd "$WORK/demo-control-plane" && bash scripts/sync-cognition.sh . "$WORK/demo-order-service-management" >/dev/null )
  [ -f "$WORK/demo-order-service-management/.sdlc/cognition-pack.json" ] && ok "sync-cognition distributes pack" || bad "sync-cognition"
  grep -q "$prop" "$WORK/demo-order-service-management/CLAUDE.md" && ok "sync renders active cognition into CLAUDE.md" || bad "cognition block"
  [ "$(jq -r '.services[]|select(.name=="order-service")|.cognitionPack.version' "$WORK/demo-control-plane/loop/04-build/services.json")" = "$ver" ] \
    && ok "sync updates the registry cognition version" || bad "registry cognition version"
  REGJSON="$WORK/demo-control-plane/loop/04-build/services.json"
  jq '(.services[]|select(.name=="order-service")|.cognitionPack) |= (.version="0.0.0" | .pendingVersion="0.1.0" | .pendingPr="test")' \
    "$REGJSON" > "$WORK/reg-adopt.tmp" && mv "$WORK/reg-adopt.tmp" "$REGJSON"
  ( cd "$WORK/demo-control-plane" && bash scripts/adopt-cognition.sh . order-service --local >/dev/null )
  [ "$(jq -r '.services[]|select(.name=="order-service")|.cognitionPack.version' "$REGJSON")" = "$ver" ] \
    && ok "adopt-cognition records the actual pinned version" || bad "adopt version"
  [ "$(jq -r '.services[]|select(.name=="order-service")|.cognitionPack.pendingVersion // ""' "$REGJSON")" = "" ] \
    && ok "adopt-cognition clears pending fields" || bad "adopt pending"
  hook_out="$( cd "$WORK/demo-order-service-management" && bash hooks/cognition-context.sh 2>&1 )"
  printf '%s' "$hook_out" | grep -q "$prop" \
    && ok "session hook surfaces active cognition" || { echo "  hook: $hook_out"; bad "cognition hook"; }
  # Registry/local-clone drift must be visible to the validator, not silently tolerated.
  REG_JSON="$WORK/demo-control-plane/loop/04-build/services.json"
  cp "$REG_JSON" "$WORK/reg.bak"
  jq '(.services[]|select(.name=="order-service")|.cognitionPack.version)="0.0.0"' "$REG_JSON" > "$WORK/reg.tmp" && mv "$WORK/reg.tmp" "$REG_JSON"
  if ( cd "$WORK/demo-control-plane" && bash scripts/validate-project.sh . ) >/dev/null 2>&1; then
    bad "validate detects registry/local cognition drift"
  else
    ok "validate detects registry/local cognition drift"
  fi
  cp "$WORK/reg.bak" "$REG_JSON"
  # Semantic clustering: a reworded copy of an active rule is flagged for rejection.
  dup_id="P-order-service-semantic-dup"
  active_title="$(jq -r --arg id "$prop" '.items[]|select(.id==$id)|.title' "$WORK/demo-control-plane/knowledge/pack.json")"
  jq -n --arg id "$dup_id" --arg t "$active_title always" \
    '{apiVersion:"sdlc/v1",kind:"KnowledgeProposal",id:$id,
      title:$t,statement:$t,status:"proposed",provenance:[]}' \
    > "$WORK/demo-control-plane/knowledge/proposals/$dup_id.json"
  ( cd "$WORK/demo-control-plane" && bash scripts/review-proposals.sh cluster >/dev/null )
  jq -e --arg id "$dup_id" '.clusters[]|select(any(.members[]; .id==$id))' \
    "$WORK/demo-control-plane/knowledge/reviews/clusters.json" >/dev/null 2>&1 \
    && ok "cluster flags a reworded duplicate of an active item" || bad "proposal clustering"
  # Rejection flow: tombstone, decision record, no promotion, analyzer must not recreate it.
  jq -n --arg id "$prop" --arg t "$active_title" \
    '{apiVersion:"sdlc/v1",kind:"KnowledgeProposal",id:$id,type:"constraint",scope:"project",
      title:$t,statement:$t,status:"proposed",owner:"",provenance:[],repeatCount:1,repeat:false}' \
    > "$WORK/demo-control-plane/knowledge/proposals/$prop.json"
  ( cd "$WORK/demo-control-plane" && bash scripts/review-proposals.sh . >/dev/null )
  ( cd "$WORK/demo-control-plane" && bash scripts/review-proposals.sh reject "$prop" --owner tester --reason "duplicate probe" >/dev/null )
  [ "$(jq -r .status "$WORK/demo-control-plane/knowledge/proposals/$prop.json")" = "rejected" ] \
    && ok "reject tombstones the proposal" || bad "reject status"
  [ "$(jq -r '.human.decision' "$WORK/demo-control-plane/knowledge/reviews/$prop.json")" = "reject" ] \
    && ok "reject records the human decision" || bad "reject decision record"
  if ( cd "$WORK/demo-control-plane" && bash scripts/promote-proposal.sh . "$prop" tester deterministic ) >/dev/null 2>&1; then
    bad "promote refuses a rejected proposal"
  else
    ok "promote refuses a rejected proposal"
  fi
  ( cd "$WORK/demo-control-plane" && bash scripts/analyze-reports.sh . >/dev/null )
  [ "$(jq -r .status "$WORK/demo-control-plane/knowledge/proposals/$prop.json" 2>/dev/null)" = "rejected" ] \
    && ok "analyzer keeps the rejected tombstone" || bad "rejected tombstone"
else
  bad "no proposal to promote"
fi

# 5b. upload-report base detection (TODO-12)
printf '{"apiVersion":"sdlc/v1","kind":"ExecutionReport"}\n' > "$WORK/fake-report.json"
mkdir -p "$WORK/bin"
cat > "$WORK/bin/gh" <<'GHEOF'
#!/usr/bin/env bash
if [ "$1" = "repo" ] && [ "$2" = "view" ]; then echo master; exit 0; fi
echo "stub gh: unexpected $*" >&2; exit 1
GHEOF
chmod +x "$WORK/bin/gh"
ur_out="$(GH_TOKEN=dummy PATH="$WORK/bin:$PATH" bash "$ROOT/scripts/upload-report.sh" org/demo "$WORK/fake-report.json" build order-service abc123 --dry-run 2>&1)"
printf '%s' "$ur_out" | grep -q 'base=master' && ok "upload-report detects the default branch" || bad "upload-report base detection"
ur_json="$(GH_TOKEN=dummy PATH="$WORK/bin:$PATH" bash "$ROOT/scripts/upload-report.sh" org/demo "$WORK/fake-report.json" build order-service abc123 --base develop --dry-run --json 2>&1)"
[ "$(printf '%s' "$ur_json" | jq -r .base)" = "develop" ] && ok "upload-report honors --base" || bad "upload-report --base"

# 5c. guardrail sync to existing repos (TODO-07)
echo "# drift" >> "$WORK/demo-order-service-management/hooks/no-secrets.sh"
sg_out="$(bash "$ROOT/scripts/sync-guardrails.sh" "$WORK/demo-control-plane" --service order-service 2>&1)"
printf '%s' "$sg_out" | grep -q 'hooks/no-secrets.sh' && ok "sync-guardrails detects drift" || bad "sync-guardrails dry-run"
if bash "$ROOT/scripts/sync-guardrails.sh" "$WORK/demo-control-plane" --service order-service --check >/dev/null 2>&1; then
  bad "sync-guardrails --check fails on drift"
else
  ok "sync-guardrails --check fails on drift"
fi
bash "$ROOT/scripts/sync-guardrails.sh" "$WORK/demo-control-plane" --service order-service --write >/dev/null 2>&1
cmp -s "$ROOT/hooks/no-secrets.sh" "$WORK/demo-order-service-management/hooks/no-secrets.sh" \
  && ok "sync-guardrails --write restores the framework file" || bad "sync-guardrails --write"
bash "$ROOT/scripts/sync-guardrails.sh" "$WORK/demo-control-plane" --service order-service --check >/dev/null 2>&1 \
  && ok "sync-guardrails --check passes after --write" || bad "sync-guardrails post-write check"

# 5d. control-plane guardrail sync (same command, --target control-plane)
echo "# drift" >> "$WORK/demo-control-plane/AGENTS.md"
echo "# drift" >> "$WORK/demo-control-plane/hooks/no-secrets.sh"
cp_out="$(bash "$ROOT/scripts/sync-guardrails.sh" "$WORK/demo-control-plane" --target control-plane 2>&1)"
printf '%s' "$cp_out" | grep -q 'hooks/no-secrets.sh' \
  && ok "control-plane sync detects drift" || bad "control-plane sync dry-run"
printf '%s' "$cp_out" | grep -q 'AGENTS.md' \
  && bad "control-plane sync must not report content files" || ok "control-plane sync skips content files"
if bash "$ROOT/scripts/sync-guardrails.sh" "$WORK/demo-control-plane" --target control-plane --check >/dev/null 2>&1; then
  bad "control-plane --check fails on drift"
else
  ok "control-plane --check fails on drift"
fi
bash "$ROOT/scripts/sync-guardrails.sh" "$WORK/demo-control-plane" --target control-plane --write >/dev/null 2>&1
cmp -s "$ROOT/hooks/no-secrets.sh" "$WORK/demo-control-plane/hooks/no-secrets.sh" \
  && ok "control-plane --write restores the framework file" || bad "control-plane --write"
grep -q '# drift' "$WORK/demo-control-plane/AGENTS.md" \
  && ok "control-plane --write preserves content files" || bad "control-plane content file overwritten"
bash "$ROOT/scripts/sync-guardrails.sh" "$WORK/demo-control-plane" --target control-plane --check >/dev/null 2>&1 \
  && ok "control-plane --check passes after --write" || bad "control-plane post-write check"
cp_json="$(bash "$ROOT/scripts/sync-guardrails.sh" "$WORK/demo-control-plane" --target all --json 2>/dev/null)"
[ "$(printf '%s' "$cp_json" | jq -r '.target')" = "all" ] \
  && [ "$(printf '%s' "$cp_json" | jq -r '.controlPlane.path')" = "$WORK/demo-control-plane" ] \
  && ok "control-plane sync --json reports the target" || bad "control-plane sync --json"

# 5e. offline collect + replay (TODO-10/11)
cp -R "$WORK/demo-order-service-management" "$WORK/offline-svc"
( cd "$WORK/offline-svc" && echo "offline" >> README.md && git add -A \
  && git commit -q -m "[AI-Agent] #N/A chore: offline collect probe" )
offline_sha="$(git -C "$WORK/offline-svc" rev-parse HEAD)"
up_before="$(jq -r '.lastUploadedSha // ""' "$WORK/offline-svc/.sdlc/config.json")"
off_out="$( cd "$WORK/offline-svc" && SDL_MGMT_REPO="$WORK/no-such-mgmt" bash .sdlc/collect.sh 2>&1 )"
printf '%s' "$off_out" | grep -q 'management repo not found' && ok "collect warns when the management repo is absent" || bad "collect missing-mgmt warning"
[ -f "$WORK/offline-svc/sync/reports/$offline_sha.json" ] && ok "offline collect keeps the report locally" || bad "offline report"
[ "$(jq -r '.lastCollectedSha' "$WORK/offline-svc/.sdlc/config.json")" = "$offline_sha" ] \
  && ok "offline collect advances only the collect cursor" || bad "offline collect cursor"
[ "$(jq -r '.lastUploadedSha // ""' "$WORK/offline-svc/.sdlc/config.json")" = "$up_before" ] \
  && ok "offline collect leaves the upload cursor untouched" || bad "offline upload cursor"

res_sib="$( cd "$WORK/offline-svc" && bash .sdlc/collect.sh --resolve-mgmt 2>&1 )"
[ "$res_sib" = "$WORK/demo-control-plane" ] && ok "collect resolves the sibling control plane" || { echo "  resolve: $res_sib"; bad "collect sibling resolution"; }
res_env="$( cd "$WORK/offline-svc" && SDL_MGMT_REPO="$WORK/demo-control-plane" bash .sdlc/collect.sh --resolve-mgmt 2>&1 )"
[ "$res_env" = "$WORK/demo-control-plane" ] && ok "collect honors SDL_MGMT_REPO" || bad "collect env resolution"
res_rc=0
( cd "$WORK/offline-svc" && SDL_MGMT_REPO="$WORK/no-such-mgmt" bash .sdlc/collect.sh --resolve-mgmt ) >/dev/null 2>&1 || res_rc=$?
[ "$res_rc" -eq 1 ] && ok "collect fails loudly on a missing SDL_MGMT_REPO" || bad "collect missing env"

mkdir -p "$WORK/replay-mgmt"
rp_out="$( cd "$WORK/offline-svc" && bash scripts/replay-reports.sh "$WORK/replay-mgmt" 2>&1 )"
printf '%s' "$rp_out" | grep -q 'uploaded=[1-9]' && ok "replay uploads the backlog report" || { echo "  replay: $rp_out"; bad "replay upload"; }
[ -n "$(find "$WORK/replay-mgmt/execution" -name "$offline_sha.json" | head -1)" ] \
  && ok "replay lands in the management repo" || bad "replay destination"
[ "$(jq -r '.lastUploadedSha' "$WORK/offline-svc/.sdlc/config.json")" = "$offline_sha" ] \
  && ok "replay advances the upload cursor" || bad "replay cursor"
rp2_out="$( cd "$WORK/offline-svc" && bash scripts/replay-reports.sh "$WORK/replay-mgmt" 2>&1 )"
printf '%s' "$rp2_out" | grep -q 'uploaded=0' && ok "replay is idempotent" || bad "replay idempotent"

# 5e. service-local cognition (S1): statement stays local, evidence goes up.
SVC="$WORK/demo-order-service-management"
if ( cd "$SVC" && bash scripts/local-cognition.sh add --statement "local probe" --problem "why" \
      --enforcement deterministic ) >/dev/null 2>&1; then
  bad "local-cognition rejects deterministic without a gate"
else
  ok "local-cognition rejects deterministic without a gate"
fi
( cd "$SVC" && bash scripts/local-cognition.sh add \
    --statement "本地探针规则：order 名称必须非空" --problem "空名称导致下游失败" \
    --origin-type incident --origin-ref INC-1 --enforcement deterministic \
    --gate-type archunit --gate-name noEmptyOrderName --gate-path src/test/java/ArchitectureTest.java \
    --owner tester >/dev/null )
local_id="$( cd "$SVC" && bash scripts/local-cognition.sh list --json | jq -r '.[0].id' )"
case "$local_id" in L-*) ok "local-cognition adds an S1 item" ;; *) bad "local-cognition add" ;; esac
grep -q "$local_id" "$SVC/CLAUDE.md" && ok "local-cognition renders into CLAUDE.md" || bad "local-cognition render"
hook_local="$( cd "$SVC" && bash hooks/cognition-context.sh 2>&1 )"
printf '%s' "$hook_local" | grep -q "$local_id" && ok "session hook surfaces local cognition" || bad "local hook"
( cd "$SVC" && printf '\nlocal probe\n' >> README.md && git add -A \
  && git commit -q -m "[AI-Agent] #N/A chore: add a local cognition probe" && bash .sdlc/collect.sh >/dev/null )
local_sha="$(git -C "$SVC" rev-parse HEAD)"
local_report="$(find "$WORK/demo-control-plane/execution" -name "$local_sha.json" | head -1)"
[ -n "$local_report" ] && [ "$(jq '.spec.localCognition|length' "$local_report")" -ge 1 ] \
  && ok "collect reports local cognition evidence" || bad "local cognition report"
if grep -q "本地探针规则" "$local_report" 2>/dev/null; then
  bad "local statement is not uploaded"
else
  ok "local statement is not uploaded"
fi
# Layer facts must follow the current package layout (apis/domain/infrastructure/configuration).
mkdir -p "$SVC/src/main/java/com/example/app/domain"
printf 'package com.example.app.domain;\nclass LayerProbe {}\n' > "$SVC/src/main/java/com/example/app/domain/LayerProbe.java"
( cd "$SVC" && git add src/main/java/com/example/app/domain/LayerProbe.java \
  && git commit -q -m "[AI-Agent] #N/A chore: layer probe" && bash .sdlc/collect.sh >/dev/null )
layer_sha="$(git -C "$SVC" rev-parse HEAD)"
layer_report="$(find "$WORK/demo-control-plane/execution" -name "$layer_sha.json" | head -1)"
[ -n "$layer_report" ] && jq -e '.spec.facts.layers | contains(["domain"])' "$layer_report" >/dev/null 2>&1 \
  && ok "collect infers the domain layer from the new package layout" || bad "collect layer inference"
# S1 rollup + cross-service promotion signal + stale gate detection.
lcr="$( cd "$WORK/demo-control-plane" && bash scripts/local-cognition-report.sh . --json 2>/dev/null )"
[ "$(printf '%s' "$lcr" | jq -r '[.services[]|select(.service=="order-service")]|length')" = "1" ] \
  && ok "local cognition report includes the service" || bad "local cognition report service"
[ "$(printf '%s' "$lcr" | jq '.stale|length')" -ge 1 ] \
  && ok "stale local gate detected" || bad "stale local gate"
mkdir -p "$WORK/demo-control-plane/execution/build/web-portal/reports"
jq '.metadata.service="web-portal" | .metadata.toSha="web-portal-local" | .metadata.createdAt="2099-01-01T00:00:00Z"' \
  "$local_report" > "$WORK/demo-control-plane/execution/build/web-portal/reports/web-portal-local.json"
( cd "$WORK/demo-control-plane" && bash scripts/analyze-reports.sh . >/dev/null )
lcr2="$( cd "$WORK/demo-control-plane" && bash scripts/local-cognition-report.sh . --json 2>/dev/null )"
[ "$(printf '%s' "$lcr2" | jq '.promotionCandidates|length')" -ge 1 ] \
  && ok "cross-service gate produces a promotion candidate" || bad "promotion candidate"
pack_before="$(jq -r '.metadata.version' "$WORK/demo-control-plane/knowledge/pack.json")"
( cd "$WORK/demo-control-plane" && bash scripts/promote-local-cognition.sh . 0 --json > "$WORK/local-prop.json" )
jq -e '.scope=="project" and .status=="proposed" and .statement==""' "$WORK/local-prop.json" >/dev/null \
  && ok "local candidate becomes a draft S2 proposal" || bad "local promotion draft"
[ "$(jq -r '.metadata.version' "$WORK/demo-control-plane/knowledge/pack.json")" = "$pack_before" ] \
  && jq -e '[.items[]|select(.id|startswith("P-local-"))]|length==0' "$WORK/demo-control-plane/knowledge/pack.json" >/dev/null \
  && ok "local promotion does not activate a rule" || bad "local promotion activation"
# TODO-21: materialize skill/lesson/context; retire removes them.
jq '.items += [
  {id:"P-demo-skill",type:"skill",scope:"project",title:"Demo skill",statement:"Use the demo skill",status:"active",enforcement:"advisory",provenance:[]},
  {id:"P-demo-lesson",type:"lesson",scope:"project",title:"Demo lesson",statement:"Remember the demo lesson",status:"active",enforcement:"advisory",provenance:[]}
]' "$WORK/demo-control-plane/knowledge/pack.json" > "$WORK/pack.tmp" && mv "$WORK/pack.tmp" "$WORK/demo-control-plane/knowledge/pack.json"
( cd "$WORK/demo-control-plane" && bash scripts/sync-cognition.sh . "$SVC" >/dev/null )
[ -f "$SVC/.agents/skills/P-demo-skill/SKILL.md" ] && [ -f "$SVC/.claude/skills/P-demo-skill/SKILL.md" ] \
  && [ -f "$SVC/.codebuddy/skills/P-demo-skill/SKILL.md" ] \
  && [ -f "$SVC/docs/cognition/P-demo-lesson.md" ] \
  && ok "skill/lesson items materialize on sync" || bad "cognition materialization"
( cd "$SVC" && bash scripts/validate-skills.sh >/dev/null 2>&1 ) \
  && ok "materialized skill passes validate-skills" || bad "materialized skill validation"
jq '(.items[]|select(.id=="P-demo-skill" or .id=="P-demo-lesson")|.status)="retired"' \
  "$WORK/demo-control-plane/knowledge/pack.json" > "$WORK/pack.tmp" && mv "$WORK/pack.tmp" "$WORK/demo-control-plane/knowledge/pack.json"
( cd "$WORK/demo-control-plane" && bash scripts/sync-cognition.sh . "$SVC" >/dev/null )
[ ! -e "$SVC/.agents/skills/P-demo-skill" ] && [ ! -e "$SVC/.claude/skills/P-demo-skill" ] \
  && [ ! -e "$SVC/.codebuddy/skills/P-demo-skill" ] \
  && [ ! -e "$SVC/docs/cognition/P-demo-lesson.md" ] \
  && ok "retired cognition removes materialized assets" || bad "cognition retirement cleanup"
jq 'del(.items[]|select(.id=="P-demo-skill" or .id=="P-demo-lesson"))' \
  "$WORK/demo-control-plane/knowledge/pack.json" > "$WORK/pack.tmp" && mv "$WORK/pack.tmp" "$WORK/demo-control-plane/knowledge/pack.json"
( cd "$WORK/demo-control-plane" && bash scripts/sync-cognition.sh . "$SVC" >/dev/null )
# S2 gate distribution: control-plane guardrails -> appliesTo services (multi-service fixture).
"$ROOT/scripts/new-service-repo.sh" business billing-service "$WORK/demo-control-plane" "$WORK/demo-billing-service-management" >/dev/null
SVC2="$WORK/demo-billing-service-management"
mkdir -p "$WORK/demo-control-plane/guardrails/gate-demo/files"
printf 'gate demo\n' > "$WORK/demo-control-plane/guardrails/gate-demo/files/DemoGate.txt"
jq -n '{id:"gate-demo",proposalId:"P-demo",appliesTo:["order-service","billing-service"],
  files:[{src:"files/DemoGate.txt",dest:"sdlc/DemoGate.txt"}],evidence:"selftest"}' \
  > "$WORK/demo-control-plane/guardrails/gate-demo/manifest.json"
pg_out="$(bash "$ROOT/scripts/sync-project-gates.sh" "$WORK/demo-control-plane" 2>&1)"
printf '%s' "$pg_out" | grep -q 'DemoGate.txt' && ok "sync-project-gates detects drift" || bad "project gate dry-run"
bash "$ROOT/scripts/sync-project-gates.sh" "$WORK/demo-control-plane" --write >/dev/null 2>&1
[ -f "$SVC/sdlc/DemoGate.txt" ] && [ -f "$SVC2/sdlc/DemoGate.txt" ] \
  && ok "sync-project-gates writes the gate to every appliesTo service" || bad "project gate multi write"
rm -f "$SVC2/sdlc/DemoGate.txt"
if bash "$ROOT/scripts/sync-project-gates.sh" "$WORK/demo-control-plane" --check >/dev/null 2>&1; then
  bad "project gate check detects a missing appliesTo service"
else
  ok "project gate check detects a missing appliesTo service"
fi
bash "$ROOT/scripts/sync-project-gates.sh" "$WORK/demo-control-plane" --write >/dev/null 2>&1
bash "$ROOT/scripts/sync-project-gates.sh" "$WORK/demo-control-plane" --check >/dev/null 2>&1 \
  && ok "sync-project-gates --check passes after multi-service write" || bad "project gate multi check"
printf 'drift\n' >> "$SVC/sdlc/DemoGate.txt"
if ( cd "$WORK/demo-control-plane" && bash scripts/validate-project.sh . --strict ) >/dev/null 2>&1; then
  bad "strict validate fails on an unsynced project gate"
else
  ok "strict validate fails on an unsynced project gate"
fi
bash "$ROOT/scripts/sync-project-gates.sh" "$WORK/demo-control-plane" --write >/dev/null 2>&1
( cd "$WORK/demo-control-plane" && bash scripts/validate-project.sh . --strict ) >/dev/null 2>&1 \
  && ok "strict validate passes after gate sync" || bad "strict validate after sync"
# pre-push verification evidence flows into the execution report.
( cd "$SVC" && echo verify >> README.md && git add -A \
  && git commit -q -m "[AI-Agent] #N/A chore: verify probe" )
vsha="$(git -C "$SVC" rev-parse HEAD)"
( cd "$SVC" && SDL_SKIP_VERIFY=1 SDL_SKIP_REASON=selftest bash .githooks/pre-push >/dev/null 2>&1 )
( cd "$SVC" && bash .sdlc/collect.sh >/dev/null )
vrep="$(find "$WORK/demo-control-plane/execution" -name "$vsha.json" | head -1)"
[ "$(jq -r '.spec.verify.skipped' "$vrep" 2>/dev/null)" = "true" ] \
  && [ "$(jq -r '.spec.verify.reason' "$vrep" 2>/dev/null)" = "selftest" ] \
  && ok "collect records the verify summary" || bad "verify summary in report"
# Change scope manifest (declared paths; tests/docs auto-allowed).
( cd "$SVC" && bash scripts/change.sh start --id selftest-scope --paths "src/main/**" --owner tester >/dev/null )
mkdir -p "$SVC/src/main" "$SVC/config" "$SVC/docs"
printf 'x\n' > "$SVC/src/main/probe.txt"
( cd "$SVC" && git add src/main/probe.txt && bash scripts/change.sh check --staged --quiet ) \
  && ok "change scope allows declared paths" || bad "change scope declared"
printf 'x\n' > "$SVC/config/probe.txt"
if ( cd "$SVC" && git add config/probe.txt && bash scripts/change.sh check --staged --quiet ) >/dev/null 2>&1; then
  bad "change scope blocks undeclared paths"
else
  ok "change scope blocks undeclared paths"
fi
( cd "$SVC" && git reset -q )
printf 'x\n' > "$SVC/docs/probe.md"
( cd "$SVC" && git add docs/probe.md && bash scripts/change.sh check --staged --quiet ) \
  && ok "change scope auto-allows docs" || bad "change scope docs"
( cd "$SVC" && git reset -q && rm -f src/main/probe.txt config/probe.txt docs/probe.md \
  && bash scripts/change.sh close selftest-scope >/dev/null )
# Red-first evidence (assertion failure only; compile errors do not count).
( cd "$SVC" && bash scripts/red-check.sh run --task selftest-red -- \
  bash -c 'echo "AssertionError: expected 1"; exit 1' >/dev/null )
[ -f "$SVC/.sdlc/red/selftest-red.json" ] && ok "red-check records assertion evidence" || bad "red evidence file"
if ( cd "$SVC" && bash scripts/red-check.sh run --task selftest-compile -- \
  bash -c 'echo "cannot find symbol"; exit 1' ) >/dev/null 2>&1; then
  bad "red-check rejects compile errors"
else
  ok "red-check rejects compile errors"
fi
( cd "$SVC" && bash scripts/red-check.sh check --task selftest-red --quiet ) \
  && ok "red-check finds the evidence" || bad "red-check check"
# A red record from an unrelated commit must not satisfy the gate.
red_file="$SVC/.sdlc/red/selftest-red.json"
cp "$red_file" "$WORK/red-backup.json"
side_commit="$(git -C "$SVC" commit-tree "$(git -C "$SVC" rev-parse HEAD^{tree})" \
  -p "$(git -C "$SVC" rev-parse HEAD)" -m "side red probe")"
jq --arg h "$side_commit" '.head=$h' "$red_file" > "$WORK/red-side.json" && mv "$WORK/red-side.json" "$red_file"
if ( cd "$SVC" && bash scripts/red-check.sh check --task selftest-red --quiet ) >/dev/null 2>&1; then
  bad "red-check rejects evidence from an unrelated commit"
else
  ok "red-check rejects evidence from an unrelated commit"
fi
cp "$WORK/red-backup.json" "$red_file"
( cd "$SVC" && SDL_FIX_TASK=selftest-red SDL_SKIP_VERIFY=1 SDL_SKIP_REASON=selftest \
  bash .githooks/pre-push ) >/dev/null 2>&1 \
  && ok "pre-push accepts red evidence" || bad "pre-push red evidence"
if ( cd "$SVC" && SDL_FIX_TASK=selftest-missing SDL_SKIP_VERIFY=1 SDL_SKIP_REASON=selftest \
  bash .githooks/pre-push ) >/dev/null 2>&1; then
  bad "pre-push blocks a fix task without red evidence"
else
  ok "pre-push blocks a fix task without red evidence"
fi
# Task-scoped execution evidence (agent-run-lite).
[ -f "$SVC/scripts/agent-run.sh" ] && ok "service repo ships agent-run" || bad "agent-run shipped"
( cd "$SVC" && bash scripts/agent-run.sh start --id selftest-agent-run --paths "src/main/**" \
    --tests "src/test/**" --baseline-cmd true --test-cmd true --lint-cmd true --json >/dev/null ) \
  && ok "agent-run start records a baseline" || bad "agent-run start"
printf 'red\n' > "$SVC/src/test/agent-run-red.txt"
( cd "$SVC" && bash scripts/agent-run.sh red --item 1 -- \
    bash -c 'echo "AssertionError: expected 1"; exit 1' >/dev/null ) \
  && ok "agent-run red records assertion evidence" || bad "agent-run red"
printf 'change\n' > "$SVC/src/main/agent-run.txt"
( cd "$SVC" && bash scripts/agent-run.sh item 1 >/dev/null ) \
  && ok "agent-run item passes inside the declared scope" || bad "agent-run item scope"
printf 'violation\n' > "$SVC/config/agent-run.txt"
if ( cd "$SVC" && bash scripts/agent-run.sh item 1 >/dev/null 2>&1 ); then
  bad "agent-run item rejects an undeclared path"
else
  ok "agent-run item rejects an undeclared path"
fi
rm -f "$SVC/config/agent-run.txt"
( cd "$SVC" && bash scripts/agent-run.sh item 1 >/dev/null )
( cd "$SVC" && bash scripts/agent-run.sh final >/dev/null && bash scripts/agent-run.sh verify --id selftest-agent-run >/dev/null ) \
  && ok "agent-run final + verify pass" || bad "agent-run final/verify"
jq -e '(.contextVersion // "" | length > 0) and (.contextHash // "" | length > 0)' \
  "$SVC/.sdlc/run/selftest-agent-run/report.json" >/dev/null 2>&1 \
  && ok "agent-run report records the context version" || bad "agent-run context snapshot"
jq -e '.metrics.agentRunStatus=="passed" and (.metrics.durationMs >= 0) and (.metrics.gateFailures|type=="array")' \
  "$SVC/.sdlc/run/selftest-agent-run/report.json" >/dev/null 2>&1 \
  && ok "agent-run report records task metrics" || bad "agent-run metrics"
[ -f "$SVC/sdlc/handoff/selftest-agent-run.md" ] \
  && ok "agent-run final writes a task handoff" || bad "agent-run auto handoff"
( cd "$SVC" && SDL_RUN_ID=selftest-agent-run SDL_AGENT_RUN_MODE=block SDL_SKIP_VERIFY=1 SDL_SKIP_REASON=selftest \
  bash .githooks/pre-push >/dev/null ) \
  && ok "pre-push accepts current agent-run evidence" || bad "pre-push agent-run current"
printf 'changed\n' >> "$SVC/src/main/agent-run.txt"
if ( cd "$SVC" && bash scripts/agent-run.sh verify --id selftest-agent-run >/dev/null 2>&1 ); then
  bad "agent-run verify rejects a stale digest"
else
  ok "agent-run verify rejects a stale digest"
fi
if ( cd "$SVC" && SDL_RUN_ID=selftest-agent-run SDL_AGENT_RUN_MODE=block SDL_SKIP_VERIFY=1 SDL_SKIP_REASON=selftest \
  bash .githooks/pre-push >/dev/null 2>&1 ); then
  bad "pre-push blocks a stale agent-run report in block mode"
else
  ok "pre-push blocks a stale agent-run report in block mode"
fi
# New-lint-only: the baseline line is allowed, the added line fails.
mkdir -p "$SVC/docs"
printf 'old lint\n' > "$SVC/docs/agent-run-lint.txt"
( cd "$SVC" && bash scripts/agent-run.sh start --id selftest-agent-run-lint --paths "src/main/**" \
    --tests "src/test/**" --baseline-cmd true --test-cmd true --lint-cmd "cat docs/agent-run-lint.txt" >/dev/null ) \
  && ( cd "$SVC" && bash scripts/agent-run.sh item 1 >/dev/null ) \
  && ok "agent-run allows baseline lint" || bad "agent-run baseline lint"
printf 'new lint\n' >> "$SVC/docs/agent-run-lint.txt"
if ( cd "$SVC" && bash scripts/agent-run.sh item 1 >/dev/null 2>&1 ); then
  bad "agent-run fails on newly introduced lint"
else
  ok "agent-run fails on newly introduced lint"
fi
rm -f "$SVC/src/main/agent-run.txt" "$SVC/src/test/agent-run-red.txt" "$SVC/docs/agent-run-lint.txt"
# Review PASS binding: low-risk changes do not need review; high-risk ones do.
[ -f "$SVC/scripts/review-record.sh" ] && ok "service repo ships review-record" || bad "review-record shipped"
[ -f "$SVC/sdlc/review-policy.json" ] && ok "service repo ships the review policy" || bad "review policy shipped"
( cd "$SVC" && bash scripts/agent-run.sh start --id selftest-review-low --paths "src/main/**" \
    --tests "src/test/**" --baseline-cmd true --test-cmd true --lint-cmd true >/dev/null )
printf 'low\n' > "$SVC/src/main/LowRiskProbe.txt"
( cd "$SVC" && bash scripts/agent-run.sh item 1 >/dev/null && bash scripts/agent-run.sh final >/dev/null )
( cd "$SVC" && bash scripts/review-record.sh verify --task selftest-review-low --json | jq -e '.ok==true and .required==false' >/dev/null ) \
  && ok "review-record leaves low-risk changes alone" || bad "review low-risk"
( cd "$SVC" && bash scripts/agent-run.sh start --id selftest-review --paths "src/main/**" \
    --tests "src/test/**" --baseline-cmd true --test-cmd true --lint-cmd true >/dev/null )
mkdir -p "$SVC/src/main/resources/db/migration"
printf 'select 1;\n' > "$SVC/src/main/resources/db/migration/V2026_12_01_00_00__Review.sql"
( cd "$SVC" && bash scripts/agent-run.sh item 1 >/dev/null && bash scripts/agent-run.sh final >/dev/null )
if ( cd "$SVC" && bash scripts/review-record.sh verify --task selftest-review >/dev/null 2>&1 ); then
  bad "review-record blocks a high-risk change without review"
else
  ok "review-record blocks a high-risk change without review"
fi
if ( cd "$SVC" && bash scripts/review-record.sh record --task selftest-review --verdict PASS \
    --reviewer same --author same --independent \
    --checks '{"files-symbols":"verified","method-logic":"verified","design-requirements":"verified","refactoring":"verified"}' ) >/dev/null 2>&1; then
  bad "review-record rejects author self-review"
else
  ok "review-record rejects author self-review"
fi
if ( cd "$SVC" && bash scripts/review-record.sh record --task selftest-review --verdict PASS \
    --reviewer reviewer --author author --independent --checks '{}' ) >/dev/null 2>&1; then
  bad "review-record PASS requires all four groups"
else
  ok "review-record PASS requires all four groups"
fi
for _ in 1 2 3 4 5; do
  ( cd "$SVC" && bash scripts/review-record.sh record --task selftest-review --verdict FAIL \
      --reviewer reviewer --author author --checks '{}' >/dev/null )
done
if ( cd "$SVC" && bash scripts/review-record.sh record --task selftest-review --verdict FAIL \
    --reviewer reviewer --author author --checks '{}' ) >/dev/null 2>&1; then
  bad "review-record enforces the 5-FAIL budget"
else
  ok "review-record enforces the 5-FAIL budget"
fi
( cd "$SVC" && bash scripts/review-record.sh record --task selftest-review --verdict PASS \
    --reviewer reviewer --author author --independent \
    --checks '{"files-symbols":"verified","method-logic":"verified","design-requirements":"verified","refactoring":"verified"}' >/dev/null )
( cd "$SVC" && bash scripts/review-record.sh verify --task selftest-review --json | jq -e '.ok==true' >/dev/null ) \
  && ok "review-record accepts a current high-risk PASS" || bad "review PASS verify"
printf 'select 2;\n' >> "$SVC/src/main/resources/db/migration/V2026_12_01_00_00__Review.sql"
if ( cd "$SVC" && bash scripts/review-record.sh verify --task selftest-review >/dev/null 2>&1 ); then
  bad "review-record rejects a PASS after code changes"
else
  ok "review-record rejects a PASS after code changes"
fi
rm -f "$SVC/src/main/LowRiskProbe.txt" "$SVC/src/main/resources/db/migration/V2026_12_01_00_00__Review.sql"
# A service-scoped proposal can never be promoted into the project pack.
jq -n --arg id "P-order-service-scope-guard" \
  '{apiVersion:"sdlc/v1",kind:"KnowledgeProposal",id:$id,type:"constraint",scope:"service",
    title:"service scope probe",statement:"service scope probe",status:"proposed",provenance:[]}' \
  > "$WORK/demo-control-plane/knowledge/proposals/P-order-service-scope-guard.json"
if ( cd "$WORK/demo-control-plane" && bash scripts/promote-proposal.sh . P-order-service-scope-guard tester deterministic ) >/dev/null 2>&1; then
  bad "promote refuses a service-scoped proposal"
else
  ok "promote refuses a service-scoped proposal"
fi
rm -f "$WORK/demo-control-plane/knowledge/proposals/P-order-service-scope-guard.json"
# The validator rejects S1 scope leaking into the pack.
PACK_JSON="$WORK/demo-control-plane/knowledge/pack.json"; cp "$PACK_JSON" "$WORK/pack.bak"
jq '(.items[0].scope)="service"' "$PACK_JSON" > "$WORK/pack.tmp" && mv "$WORK/pack.tmp" "$PACK_JSON"
if ( cd "$WORK/demo-control-plane" && bash scripts/validate-project.sh . ) >/dev/null 2>&1; then
  bad "validate rejects S1 scope in the pack"
else
  ok "validate rejects S1 scope in the pack"
fi
cp "$WORK/pack.bak" "$PACK_JSON"
# The analyzer marks new proposals as project scope.
( cd "$SVC" && echo learn >> README.md && git add -A \
  && git commit -q -m "[AI-Agent] #N/A feat: scope probe [learn] prefer scope probe" \
  && bash .sdlc/collect.sh >/dev/null )
( cd "$WORK/demo-control-plane" && bash scripts/analyze-reports.sh . >/dev/null )
scope_prop="$WORK/demo-control-plane/knowledge/proposals/P-order-service-prefer-scope-probe.json"
[ "$(jq -r '.scope // ""' "$scope_prop" 2>/dev/null)" = "project" ] \
  && ok "analyzer marks proposals as project scope" || bad "proposal scope"
# Retirement: item stops rendering, linked gate is retired and pruned, strict still passes.
mkdir -p "$WORK/demo-control-plane/guardrails/gate-$prop/files"
printf 'retire me\n' > "$WORK/demo-control-plane/guardrails/gate-$prop/files/RetireGate.txt"
jq -n --arg id "$prop" '{id:("gate-"+$id),proposalId:$id,appliesTo:["order-service","billing-service"],
  files:[{src:"files/RetireGate.txt",dest:"sdlc/RetireGate.txt"}],status:"active"}' \
  > "$WORK/demo-control-plane/guardrails/gate-$prop/manifest.json"
bash "$ROOT/scripts/sync-project-gates.sh" "$WORK/demo-control-plane" --write >/dev/null 2>&1
( cd "$WORK/demo-control-plane" && bash scripts/retire-cognition.sh . "$prop" tester --reason "selftest retirement" >/dev/null )
[ "$(jq -r --arg id "$prop" '.items[]|select(.id==$id)|.status' "$WORK/demo-control-plane/knowledge/pack.json")" = "retired" ] \
  && ok "retire-cognition marks the item retired" || bad "retire status"
[ "$(jq -r '.status' "$WORK/demo-control-plane/guardrails/gate-$prop/manifest.json")" = "retired" ] \
  && ok "retire retires the linked gate manifest" || bad "retire manifest"
( cd "$WORK/demo-control-plane" && bash scripts/sync-cognition.sh . "$SVC" >/dev/null )
if grep -q "$prop" "$SVC/CLAUDE.md"; then
  bad "retired item leaves service blocks"
else
  ok "retired item leaves service blocks"
fi
if ( cd "$WORK/demo-control-plane" && bash scripts/sync-project-gates.sh . --check ) >/dev/null 2>&1; then
  bad "retired gate is not pruned"
else
  ok "retired gate is detected before pruning"
fi
( cd "$WORK/demo-control-plane" && bash scripts/sync-project-gates.sh . --write >/dev/null 2>&1 )
[ ! -f "$SVC/sdlc/RetireGate.txt" ] && [ ! -f "$SVC2/sdlc/RetireGate.txt" ] && ok "retired gate is pruned from every service" || bad "retired gate file"
( cd "$WORK/demo-control-plane" && bash scripts/sync-project-gates.sh . --check >/dev/null 2>&1 ) \
  && ok "gate sync check passes after pruning" || bad "retired gate check"
( cd "$WORK/demo-control-plane" && bash scripts/validate-project.sh . --strict >/dev/null 2>&1 ) \
  && ok "strict validate passes after retirement" || bad "retire strict validate"
# Gate artifacts must exist (TODO-15).
printf 'probe\n' > "$WORK/demo-control-plane/guardrails/artifact-probe.txt"
jq '.items += [{id:"P-demo-artifact",type:"constraint",scope:"project",title:"artifact probe",
  statement:"artifact probe",owner:"tester",status:"active",enforcement:"deterministic",
  provenance:[],path:"knowledge/constraints/P-demo-artifact.md",
  implementation:{repo:"control-plane",status:"synced",artifacts:["guardrails/artifact-probe.txt"]}}]' \
  "$WORK/demo-control-plane/knowledge/pack.json" > "$WORK/ap.tmp" && mv "$WORK/ap.tmp" "$WORK/demo-control-plane/knowledge/pack.json"
( cd "$WORK/demo-control-plane" && bash scripts/validate-project.sh . --strict >/dev/null 2>&1 ) \
  && ok "artifact existence passes when present" || bad "artifact existence present"
rm -f "$WORK/demo-control-plane/guardrails/artifact-probe.txt"
if ( cd "$WORK/demo-control-plane" && bash scripts/validate-project.sh . --strict ) >/dev/null 2>&1; then
  bad "strict fails on a missing artifact"
else
  ok "strict fails on a missing artifact"
fi
jq 'del(.items[]|select(.id=="P-demo-artifact"))' "$WORK/demo-control-plane/knowledge/pack.json" > "$WORK/ap.tmp" \
  && mv "$WORK/ap.tmp" "$WORK/demo-control-plane/knowledge/pack.json"

# 6. deterministic guard hooks (agent mode works; stdin can never hang them)
printf 'clean\n' > "$WORK/clean.txt"
if ns_out="$(printf '{"tool_input":{"file_path":"%s"}}' "$WORK/clean.txt" | "$ROOT/hooks/no-secrets.sh" 2>&1)"; then
  printf '%s\n' "$ns_out" | grep -qx 'no-secrets: clean' && ok "no-secrets hook scans agent stdin JSON" || bad "no-secrets agent mode"
else
  bad "no-secrets agent mode"
fi
# Build the fake secret at runtime so this fixture does not trip the hook itself.
printf 'AKIA%s\n' 'ABCDEFGHIJKLMNOP' > "$WORK/leak.txt"
if ns_out="$(printf '{"tool_input":{"file_path":"%s"}}' "$WORK/leak.txt" | "$ROOT/hooks/no-secrets.sh" 2>&1)"; then
  bad "no-secrets blocks a secret from agent stdin"
else
  printf '%s' "$ns_out" | grep -q 'AKIA' && ok "no-secrets blocks a secret from agent stdin" || bad "no-secrets blocks a secret from agent stdin"
fi
# An open pipe with no data must not block the hook (watchdog kills it otherwise).
( "$ROOT/hooks/no-secrets.sh" < <(sleep 5) >"$WORK/no-secrets.out" 2>&1 ) & ns_pid=$!
( for _ in 1 2 3 4 5 6 7 8; do sleep 1; kill -0 "$ns_pid" 2>/dev/null || exit 0; done; kill "$ns_pid" 2>/dev/null ) &
if wait "$ns_pid" 2>/dev/null; then ns_rc=0; else ns_rc=$?; fi
[ "$ns_rc" -le 1 ] && [ -s "$WORK/no-secrets.out" ] && ok "no-secrets hook does not block on an open stdin pipe" || bad "no-secrets stdin hang"

# 6b. endpoint heuristic scans the real source tree (not a non-existent services/).
mkdir -p "$WORK/ep/src/main/java/com/example/apis"
cat > "$WORK/ep/src/main/java/com/example/apis/BadController.java" <<'EOF'
package com.example.apis;
import org.springframework.web.bind.annotation.*;
@RestController
class BadController {
  @PostMapping("/x")
  void x(@RequestBody String body) {}
}
EOF
ep_rc=0
ep_out="$(bash "$ROOT/scripts/check-endpoints.sh" "$WORK/ep" 2>&1)" || ep_rc=$?
[ "$ep_rc" -eq 1 ] && printf '%s' "$ep_out" | grep -q 'BadController.java' \
  && ok "check-endpoints finds a controller without @Valid" || bad "check-endpoints missing @Valid"
ep_json="$(bash "$ROOT/scripts/check-endpoints.sh" --json "$WORK/ep" 2>/dev/null || true)"
[ "$(printf '%s' "$ep_json" | jq -r '.ok')" = "false" ] \
  && ok "check-endpoints --json reports the finding" || bad "check-endpoints --json"
cat > "$WORK/ep/src/main/java/com/example/apis/GoodController.java" <<'EOF'
package com.example.apis;
import org.springframework.web.bind.annotation.*;
@RestController
class GoodController {
  @PostMapping("/x")
  void x(@Valid @RequestBody String body) {}
}
EOF
rm -f "$WORK/ep/src/main/java/com/example/apis/BadController.java"
bash "$ROOT/scripts/check-endpoints.sh" "$WORK/ep" >/dev/null 2>&1 \
  && ok "check-endpoints passes when @Valid is present" || bad "check-endpoints @Valid"

# 6c. production gate: mutating + production, but read-only/dev commands pass.
pg_rc=0
printf '{"tool_input":{"command":"kubectl apply -f overlays/prod"}}' | bash "$ROOT/hooks/production-gate.sh" >/dev/null 2>&1 || pg_rc=$?
[ "$pg_rc" -eq 2 ] && ok "production-gate blocks a prod mutation" || bad "production-gate prod mutation"
printf '{"tool_input":{"command":"kubectl get pods -n prod"}}' | bash "$ROOT/hooks/production-gate.sh" >/dev/null 2>&1 \
  && ok "production-gate allows prod read-only" || bad "production-gate prod read"
printf '{"tool_input":{"command":"kubectl apply -f overlays/dev"}}' | bash "$ROOT/hooks/production-gate.sh" >/dev/null 2>&1 \
  && ok "production-gate allows a dev mutation" || bad "production-gate dev"
printf '{"tool_input":{"command":"helm upgrade app ./chart -n production"}}' \
  | RELEASE_APPROVAL=tester bash "$ROOT/hooks/production-gate.sh" >/dev/null 2>&1 \
  && ok "production-gate allows an explicitly approved prod mutation" || bad "production-gate approval"

# 6c-bis. Three-tier permission gate + human push approval.
mkdir -p "$WORK/push-home"
( cd "$SVC" && HOME="$WORK/push-home" bash scripts/push-approval.sh approve --owner tester --ttl 120 --json > "$WORK/push-approval.json" )
push_token="$(jq -r '.token' "$WORK/push-approval.json")"
[ -n "$push_token" ] && [ -f "$WORK/push-home/.sdlc/push-approval.json" ] \
  && ok "push-approval issues a token" || bad "push-approval issue"
( cd "$SVC" && HOME="$WORK/push-home" bash scripts/push-approval.sh verify --json | jq -e '.ok==true' >/dev/null ) \
  && ok "push-approval verifies the current HEAD" || bad "push-approval verify"
forged="${push_token%?}x"
if ( cd "$SVC" && HOME="$WORK/push-home" bash scripts/push-approval.sh verify --token "$forged" >/dev/null 2>&1 ); then
  bad "push-approval rejects a forged token"
else
  ok "push-approval rejects a forged token"
fi
( cd "$SVC" && HOME="$WORK/push-home" bash scripts/push-approval.sh approve --owner tester --ttl -1 --json >/dev/null )
if ( cd "$SVC" && HOME="$WORK/push-home" bash scripts/push-approval.sh verify >/dev/null 2>&1 ); then
  bad "push-approval rejects an expired token"
else
  ok "push-approval rejects an expired token"
fi
# Refresh a valid token for the gate tests.
( cd "$SVC" && HOME="$WORK/push-home" bash scripts/push-approval.sh approve --owner tester --ttl 120 --json > "$WORK/push-approval.json" )
push_token="$(jq -r '.token' "$WORK/push-approval.json")"
( cd "$SVC" && HOME="$WORK/push-home-empty" bash hooks/permission-gate.sh <<< '{"tool_input":{"command":"git push origin master"}}' >/dev/null 2>&1 ) \
  && ok "permission-gate allows a non-release push without approval" || bad "gate non-release push"
if ( cd "$SVC" && HOME="$WORK/push-home-empty" bash hooks/permission-gate.sh <<< '{"tool_input":{"command":"git push --force origin master"}}' >/dev/null 2>&1 ); then
  bad "permission-gate blocks an unapproved force push"
else
  ok "permission-gate blocks an unapproved force push"
fi
( cd "$SVC" && HOME="$WORK/push-home" SDL_PUSH_APPROVAL="$push_token" bash hooks/permission-gate.sh <<< '{"tool_input":{"command":"git push --force origin master"}}' >/dev/null 2>&1 ) \
  && ok "permission-gate allows an approved force push" || bad "gate approved force push"
if ( cd "$SVC" && HOME="$WORK/push-home-empty" bash hooks/permission-gate.sh <<< '{"tool_input":{"command":"git push origin master --no-verify"}}' >/dev/null 2>&1 ); then
  bad "permission-gate blocks --no-verify pushes"
else
  ok "permission-gate blocks --no-verify pushes"
fi
( cd "$SVC" && bash hooks/permission-gate.sh <<< '{"tool_input":{"command":"ls -la"}}' >/dev/null 2>&1 ) \
  && ok "permission-gate allows read-only commands" || bad "gate read-only"
if ( cd "$SVC" && bash hooks/permission-gate.sh <<< '{"tool_input":{"command":"npm install left-pad"}}' >/dev/null 2>&1 ); then
  bad "permission-gate asks for package install"
else
  ok "permission-gate asks for package install"
fi
if ( cd "$SVC" && bash hooks/permission-gate.sh <<< '{"tool_input":{"command":"sudo rm -rf /"}}' >/dev/null 2>&1 ); then
  bad "permission-gate blocks a never-tier command"
else
  ok "permission-gate blocks a never-tier command"
fi
# Isolated repo for the pre-push approval branch (no other gates interfere).
PA="$WORK/push-repo"
mkdir -p "$PA/scripts" "$PA/.githooks"
cp "$ROOT/.githooks/pre-push" "$PA/.githooks/"
cp "$ROOT/scripts/push-approval.sh" "$ROOT/scripts/push-approval.py" "$PA/scripts/"
( cd "$PA" && git init -q && git config user.email t@e && git config user.name t \
  && echo init > README.md && git add -A && git commit -qm init )
( cd "$PA" && HOME="$WORK/push-home" bash scripts/push-approval.sh approve --owner tester --ttl 120 --json > "$WORK/pa-token.json" )
pa_token="$(jq -r '.token' "$WORK/pa-token.json")"
( cd "$PA" && HOME="$WORK/push-home-empty" SDL_AGENT_CONTEXT=1 SDL_SKIP_VERIFY=1 SDL_SKIP_REASON=selftest bash .githooks/pre-push >/dev/null 2>&1 ) \
  && ok "pre-push allows an agent non-release push without approval" || bad "pre-push agent non-release"
if ( cd "$PA" && HOME="$WORK/push-home-empty" SDL_AGENT_CONTEXT=1 SDL_PUSH_REQUIRE_APPROVAL=1 SDL_SKIP_VERIFY=1 SDL_SKIP_REASON=selftest bash .githooks/pre-push >/dev/null 2>&1 ); then
  bad "SDL_PUSH_REQUIRE_APPROVAL=1 blocks an unapproved agent push"
else
  ok "SDL_PUSH_REQUIRE_APPROVAL=1 blocks an unapproved agent push"
fi
( cd "$PA" && HOME="$WORK/push-home" SDL_PUSH_APPROVAL="$pa_token" SDL_AGENT_CONTEXT=1 SDL_PUSH_REQUIRE_APPROVAL=1 SDL_SKIP_VERIFY=1 SDL_SKIP_REASON=selftest bash .githooks/pre-push >/dev/null 2>&1 ) \
  && ok "SDL_PUSH_REQUIRE_APPROVAL=1 allows an approved agent push" || bad "pre-push opt-in approval"
( cd "$PA" && HOME="$WORK/push-home-empty" SDL_SKIP_VERIFY=1 SDL_SKIP_REASON=selftest bash .githooks/pre-push >/dev/null 2>&1 ) \
  && ok "pre-push keeps human terminals working" || bad "pre-push human"

# 6d. schema subset validator is actually wired into control-plane validation.
python3 "$ROOT/scripts/validate-schema.py" "$ROOT/schemas/service-registry.schema.json" \
  "$WORK/demo-control-plane/loop/04-build/services.json" >/dev/null 2>&1 \
  && ok "schema validator accepts the registry" || bad "schema validator registry"
jq 'del(.services)' "$WORK/demo-control-plane/loop/04-build/services.json" > "$WORK/bad-registry.json"
if python3 "$ROOT/scripts/validate-schema.py" "$ROOT/schemas/service-registry.schema.json" "$WORK/bad-registry.json" >/dev/null 2>&1; then
  bad "schema validator rejects a missing required field"
else
  ok "schema validator rejects a missing required field"
fi
if ( cd "$WORK/demo-control-plane" && cp loop/04-build/services.json "$WORK/registry-backup.json" \
  && cp "$WORK/bad-registry.json" loop/04-build/services.json \
  && bash scripts/validate-project.sh . >/dev/null 2>&1 ); then
  bad "validate-project fails on a schema-invalid registry"
else
  ok "validate-project fails on a schema-invalid registry"
fi
cp "$WORK/registry-backup.json" "$WORK/demo-control-plane/loop/04-build/services.json"

# 6e. eval runner works without PyYAML/API keys (--verify-only).
mkdir -p "$WORK/eval-task"
cat > "$WORK/eval-task/probe.md" <<'EOF'
---
name: probe
prompt: |
  noop
verify:
  - cmd: "true"
    expect: ""
---
EOF
python3 "$ROOT/evals/run.py" --verify-only --tasks-dir "$WORK/eval-task" --threshold 1.0 >/dev/null 2>&1 \
  && ok "evals run locally with --verify-only" || bad "evals --verify-only"

# 6f. skill examples must use the commit format enforced by commit-msg.
if grep -rqE '`(intent|spec|plan)\(<slug>\):' "$ROOT/.agents/skills" 2>/dev/null; then
  bad "skill commit examples avoid the legacy intent()/spec()/plan() form"
else
  ok "skill commit examples avoid the legacy intent()/spec()/plan() form"
fi

# 6f-bis. API contract: validate, approve, and invalidate on change.
[ -f "$SVC/scripts/api-contract.sh" ] && ok "service repo ships api-contract" || bad "api-contract shipped"
[ -f "$SVC/docs/api/openapi.json" ] && ok "service repo ships an OpenAPI contract" || bad "openapi shipped"
( cd "$SVC" && bash scripts/api-contract.sh validate --json | jq -e '.ok==true' >/dev/null ) \
  && ok "api-contract validates the template contract" || bad "api-contract validate"
( cd "$SVC" && bash scripts/api-contract.sh verify --base HEAD --json | jq -e '.ok==true and .required==false' >/dev/null ) \
  && ok "api-contract ignores a change with no API impact" || bad "api-contract no change"
mkdir -p "$SVC/src/main/java/com/example/app/apis"
printf 'package com.example.app.apis;\nclass ApiProbeController {}\n' > "$SVC/src/main/java/com/example/app/apis/ApiProbeController.java"
if ( cd "$SVC" && bash scripts/api-contract.sh verify --base HEAD >/dev/null 2>&1 ); then
  bad "api-contract blocks an unapproved API change"
else
  ok "api-contract blocks an unapproved API change"
fi
printf '{"openapi":"3.1.0","info":{"title":"x","version":"1"},"paths":{"/x":{"get":{"operationId":"a","responses":{"200":{}}},"post":{"operationId":"a","responses":{"200":{}}}}}}' > "$WORK/bad-openapi.json"
if ( cd "$SVC" && bash scripts/api-contract.sh validate --file "$WORK/bad-openapi.json" >/dev/null 2>&1 ); then
  bad "api-contract rejects duplicate operationId"
else
  ok "api-contract rejects duplicate operationId"
fi
( cd "$SVC" && bash scripts/api-contract.sh approve --owner tester >/dev/null )
( cd "$SVC" && bash scripts/api-contract.sh verify --base HEAD --json | jq -e '.ok==true' >/dev/null ) \
  && ok "api-contract accepts a current approval" || bad "api-contract approval"
printf '\n' >> "$SVC/docs/api/openapi.json"
if ( cd "$SVC" && bash scripts/api-contract.sh verify --base HEAD >/dev/null 2>&1 ); then
  bad "api-contract invalidates approval after a contract edit"
else
  ok "api-contract invalidates approval after a contract edit"
fi
( cd "$SVC" && git checkout -- docs/api/openapi.json && rm -f src/main/java/com/example/app/apis/ApiProbeController.java sdlc/api-contract/approval.json )

# 6f-ter. QA-lite acceptance evidence: high-risk required, low-risk optional.
[ -f "$SVC/scripts/acceptance.sh" ] && ok "service repo ships acceptance" || bad "acceptance shipped"
# Checkpoint prior test artifacts so acceptance starts from a clean baseline.
( cd "$SVC" && git add -A && git commit -q -m "[AI-Agent] #N/A test: checkpoint before acceptance" 2>/dev/null || true )
( cd "$SVC" && bash scripts/agent-run.sh start --id selftest-accept-low --paths "src/main/**" \
    --tests "src/test/**" --baseline-cmd true --test-cmd true --lint-cmd true >/dev/null )
printf 'low\n' > "$SVC/src/main/AcceptLow.txt"
( cd "$SVC" && bash scripts/agent-run.sh item 1 >/dev/null && bash scripts/agent-run.sh final >/dev/null )
( cd "$SVC" && bash scripts/acceptance.sh check --task selftest-accept-low --json | jq -e '.ok==true and .required==false' >/dev/null ) \
  && ok "acceptance leaves low-risk changes alone" || bad "acceptance low-risk"
mkdir -p "$SVC/src/main/resources/db/migration"
printf 'select 3;\n' > "$SVC/src/main/resources/db/migration/V2026_12_03_00_00__Accept.sql"
( cd "$SVC" && bash scripts/agent-run.sh start --id selftest-accept --paths "src/main/**" \
    --tests "src/test/**" --baseline-cmd true --test-cmd true --lint-cmd true >/dev/null )
( cd "$SVC" && bash scripts/agent-run.sh item 1 >/dev/null && bash scripts/agent-run.sh final >/dev/null )
if ( cd "$SVC" && bash scripts/acceptance.sh check --task selftest-accept >/dev/null 2>&1 ); then
  bad "acceptance blocks a high-risk change without evidence"
else
  ok "acceptance blocks a high-risk change without evidence"
fi
( cd "$SVC" && bash scripts/acceptance.sh add --task selftest-accept --ac AC-1 --case "migration applies" \
    --expected "schema updated" --actual "schema updated" --evidence "migrate output" --json >/dev/null )
( cd "$SVC" && bash scripts/acceptance.sh check --task selftest-accept --json | jq -e '.ok==true' >/dev/null ) \
  && ok "acceptance accepts a current high-risk case" || bad "acceptance high-risk pass"
printf 'select 4;\n' >> "$SVC/src/main/resources/db/migration/V2026_12_03_00_00__Accept.sql"
if ( cd "$SVC" && bash scripts/acceptance.sh check --task selftest-accept >/dev/null 2>&1 ); then
  bad "acceptance rejects evidence after code changes"
else
  ok "acceptance rejects evidence after code changes"
fi
rm -f "$SVC/src/main/AcceptLow.txt" "$SVC/src/main/resources/db/migration/V2026_12_03_00_00__Accept.sql"

# 6f-quater. Bug lifecycle: red before fix, retest before close, follow-up on failure.
[ -f "$SVC/scripts/bug.sh" ] && ok "service repo ships bug.sh" || bad "bug.sh shipped"
( cd "$SVC" && bash scripts/bug.sh create --id BUG-SELFTEST-1 --title "selftest bug" >/dev/null )
( cd "$SVC" && bash scripts/bug.sh start --id BUG-SELFTEST-1 >/dev/null )
if ( cd "$SVC" && bash scripts/bug.sh fix --id BUG-SELFTEST-1 >/dev/null 2>&1 ); then
  bad "bug fix requires red evidence"
else
  ok "bug fix requires red evidence"
fi
( cd "$SVC" && bash scripts/bug.sh red --id BUG-SELFTEST-1 \
    --command 'bash -c "echo AssertionError: expected 1; exit 1"' >/dev/null )
( cd "$SVC" && bash scripts/bug.sh fix --id BUG-SELFTEST-1 --commit deadbeef >/dev/null )
if ( cd "$SVC" && bash scripts/bug.sh close --id BUG-SELFTEST-1 --reason "no retest" >/dev/null 2>&1 ); then
  bad "bug close requires a passed retest"
else
  ok "bug close requires a passed retest"
fi
if ( cd "$SVC" && bash scripts/bug.sh retest --id BUG-SELFTEST-1 \
    --command 'bash -c "echo still broken; exit 1"' >/dev/null 2>&1 ); then
  bad "bug failed retest returns non-zero"
else
  ok "bug failed retest returns non-zero"
fi
( cd "$SVC" && bash scripts/bug.sh list --json | jq -e '.bugs[]|select(.id=="BUG-SELFTEST-1-R2" and .status=="backlog")' >/dev/null ) \
  && ok "bug failed retest creates a follow-up" || bad "bug follow-up"
( cd "$SVC" && bash scripts/bug.sh validate --json | jq -e '.ok==true' >/dev/null ) \
  && ok "bug evidence validates" || bad "bug validate"
( cd "$SVC" && bash scripts/bug.sh create --id BUG-SELFTEST-2 --title "pass path" >/dev/null \
  && bash scripts/bug.sh start --id BUG-SELFTEST-2 >/dev/null \
  && bash scripts/bug.sh red --id BUG-SELFTEST-2 --command 'bash -c "echo AssertionError: x; exit 1"' >/dev/null \
  && bash scripts/bug.sh fix --id BUG-SELFTEST-2 >/dev/null \
  && bash scripts/bug.sh retest --id BUG-SELFTEST-2 --command true >/dev/null \
  && bash scripts/bug.sh close --id BUG-SELFTEST-2 --reason "verified" >/dev/null ) \
  && ok "bug pass path reaches fixed/closed" || bad "bug pass path"
rm -rf "$SVC/sdlc/bugs"

# 6f-quinquies. Scoped bug commit only includes the bug dir and declared paths.
BC="$WORK/bug-commit-repo"
mkdir -p "$BC/scripts" "$BC/src/main"
cp "$ROOT/scripts/bug.py" "$ROOT/scripts/bug-commit.sh" "$BC/scripts/"
( cd "$BC" && git init -q && git config user.email t@e && git config user.name t \
  && echo init > README.md && git add -A && git commit -qm init \
  && python3 scripts/bug.py create --id BUG-COMMIT --title "scoped" >/dev/null \
  && python3 scripts/bug.py start --id BUG-COMMIT >/dev/null \
  && python3 scripts/bug.py red --id BUG-COMMIT --command 'bash -c "echo AssertionError: x; exit 1"' >/dev/null \
  && python3 scripts/bug.py fix --id BUG-COMMIT >/dev/null )
printf 'fix\n' > "$BC/src/main/fix.txt"
( cd "$BC" && bash scripts/bug-commit.sh BUG-COMMIT --paths "src/main/**" >/dev/null ) \
  && git -C "$BC" log -1 --format=%s | grep -q '#BUG-COMMIT' \
  && ok "bug-commit commits the bug + declared paths" || bad "bug-commit scoped"
printf 'outside\n' > "$BC/other.txt"
( cd "$BC" && git add other.txt )
if ( cd "$BC" && bash scripts/bug-commit.sh BUG-COMMIT --paths "src/main/**" >/dev/null 2>&1 ); then
  bad "bug-commit rejects an unrelated staged file"
else
  ok "bug-commit rejects an unrelated staged file"
fi

# 6g. CI authoritative gate + published evidence.
[ -f "$SVC/scripts/ci-verify.sh" ] && ok "service repo ships ci-verify" || bad "ci-verify shipped"
# Checkpoint prior test artifacts so the CI run starts from a clean baseline.
( cd "$SVC" && git add -A && git commit -q -m "[AI-Agent] #N/A test: checkpoint before ci" 2>/dev/null || true )
mkdir -p "$SVC/src/main/resources/db/migration"
printf 'select 1;\n' > "$SVC/src/main/resources/db/migration/V2026_12_02_00_00__Ci.sql"
( cd "$SVC" && bash scripts/agent-run.sh start --id selftest-ci --paths "src/main/**" \
    --tests "src/test/**" --baseline-cmd true --test-cmd true --lint-cmd true >/dev/null )
( cd "$SVC" && bash scripts/agent-run.sh item 1 >/dev/null && bash scripts/agent-run.sh final --publish >/dev/null )
( cd "$SVC" && bash scripts/review-record.sh record --task selftest-ci --verdict PASS \
    --reviewer reviewer --author author --independent \
    --checks '{"files-symbols":"verified","method-logic":"verified","design-requirements":"verified","refactoring":"verified"}' --publish >/dev/null )
( cd "$SVC" && bash scripts/acceptance.sh add --task selftest-ci --ac AC-1 --case "ci migration" \
    --expected "schema updated" --actual "schema updated" --evidence "ci migrate output" --publish >/dev/null )
( cd "$SVC" && git add -A && git commit -q -m "[AI-Agent] #N/A test: ci evidence" )
ci_base="$(git -C "$SVC" rev-parse HEAD~1)"
( cd "$SVC" && CI_SKIP_BUILD=1 CI_BASE_REF="$ci_base" bash scripts/ci-verify.sh >/dev/null ) \
  && ok "ci-verify accepts published high-risk evidence" || bad "ci-verify high-risk evidence"
rm -rf "$SVC/sdlc/evidence/selftest-ci"
if ( cd "$SVC" && CI_SKIP_BUILD=1 CI_BASE_REF="$ci_base" bash scripts/ci-verify.sh >/dev/null 2>&1 ); then
  bad "ci-verify blocks a high-risk change without evidence"
else
  ok "ci-verify blocks a high-risk change without evidence"
fi
( cd "$SVC" && CI_SKIP_BUILD=1 CI_BASE_REF=HEAD bash scripts/ci-verify.sh >/dev/null ) \
  && ok "ci-verify passes a low-risk change without evidence" || bad "ci-verify low-risk"
# 6h. Report retention: archive aged reports, preserve source titles, prune local copies.
ARCH="$WORK/archive-cp"
cp -R "$WORK/demo-control-plane" "$ARCH"
mkdir -p "$ARCH/loop/04-build"
printf '%s\n' '{"reports":{"hotDays":30,"bundleAfterDays":30,"coldDays":40,"purgeAfterDays":70}}' \
  > "$ARCH/loop/04-build/retention.json"
archive_title="$(find "$ARCH/execution" -path '*/reports/*.json' -exec jq -r '.spec.candidateKnowledge[]?.title' {} \; 2>/dev/null | head -1)"
( cd "$ARCH" && bash scripts/analyze-reports.sh . >/dev/null )
# Use a future clock instead of mutating reports: preserves the report hashes/chain.
( cd "$ARCH" && bash scripts/archive-reports.sh . --write --now 2030-01-01T00:00:00Z --json > "$WORK/archive.json" )
[ "$(jq '.actions|length' "$WORK/archive.json")" -ge 1 ] \
  && ok "archive-reports dry-run/write finds aged groups" || bad "archive groups"
[ -n "$(find "$ARCH/execution" -path '*/archive/reports-*.jsonl.gz' -type f | head -1)" ] \
  && [ -n "$(find "$ARCH" -name 'reports-*.manifest.json' | head -1)" ] \
  && ok "archive writes bundle + manifest" || bad "archive bundle"
[ -n "$(find "$ARCH/knowledge/sources" -name '*.jsonl' -type f 2>/dev/null | head -1)" ] \
  && ok "archive preserves a source title index" || bad "archive source index"
( cd "$ARCH" && bash scripts/chain-ledger.sh . --check --include-archive >/dev/null 2>&1 ) \
  && ok "ledger verifies with archived bundles" || bad "archive ledger"
( cd "$ARCH" && bash scripts/verify-report-chain.sh . --include-archive >/dev/null 2>&1 ) \
  && ok "report chain verifies with archived bundles" || bad "archive chain"
if [ -n "$archive_title" ]; then
  grep -qF "$archive_title" "$ARCH/knowledge/sources/"*.jsonl 2>/dev/null \
    && ok "archived candidate title remains in the source index" || bad "archive title index"
fi
# Local prune: only ancestors of lastUploadedSha, never the uploaded head.
( cd "$SVC" && mkdir -p sync/reports && old="$(git rev-parse HEAD~1)" && cur="$(git rev-parse HEAD)" \
  && printf '%s\n' '{}' > "sync/reports/$old.json" && printf '%s\n' '{}' > "sync/reports/$cur.json" \
  && jq --arg h "$cur" '.lastUploadedSha=$h' .sdlc/config.json > "$WORK/cfg.tmp" && mv "$WORK/cfg.tmp" .sdlc/config.json \
  && bash scripts/prune-local-reports.sh . --keep 0 --write >/dev/null )
( cd "$SVC" && old="$(git rev-parse HEAD~1)" && [ ! -f "sync/reports/$old.json" ] && [ -f "sync/reports/$(git rev-parse HEAD).json" ] ) \
  && ok "local prune deletes only uploaded ancestors" || bad "local prune"

# 6i. Ratchet: failure -> proposed rule -> originFailure -> recurrence report.
RCP="$WORK/ratchet-control-plane"
bash "$ROOT/scripts/new-project.sh" ratchet "$RCP" >/dev/null
printf '%s\n' '2026-12-07T00:00:00Z ERROR: timeout calling downstream' 'at Service.java:42' > "$WORK/ratchet.log"
( cd "$RCP" && bash scripts/ratchet.sh . capture --stage pre-push --command "bash scripts/app-verify.sh test" \
    --log "$WORK/ratchet.log" --exit-code 1 --json > "$WORK/ratchet-prop.json" )
ratchet_id="$(jq -r '.id' "$WORK/ratchet-prop.json")"
jq -e --arg id "$ratchet_id" '.id==$id and .status=="proposed" and .scope=="project" and .statement=="" and (.originFailure.signature|length>0)' \
  "$RCP/knowledge/proposals/$ratchet_id.json" >/dev/null \
  && ok "ratchet turns a failure into a proposed rule" || bad "ratchet capture"
( cd "$RCP" && bash scripts/ratchet.sh . capture --stage pre-push --command "bash scripts/app-verify.sh test" \
    --log "$WORK/ratchet.log" --exit-code 1 >/dev/null )
[ "$(jq -r '.originFailure.occurrences' "$RCP/knowledge/proposals/$ratchet_id.json")" = "2" ] \
  && ok "ratchet deduplicates a repeated failure" || bad "ratchet recurrence"
( cd "$RCP" && bash scripts/promote-proposal.sh . "$ratchet_id" tester deterministic >/dev/null )
sleep 1
( cd "$RCP" && bash scripts/ratchet.sh . capture --stage pre-push --command "bash scripts/app-verify.sh test" \
    --log "$WORK/ratchet.log" --exit-code 1 >/dev/null )
( cd "$RCP" && bash scripts/ratchet.sh . report --json > "$WORK/ratchet-report.json" )
jq -e --arg id "$ratchet_id" '.candidateRetire[]|select(.id==$id and .recurrencesAfterActivation>=1)' \
  "$WORK/ratchet-report.json" >/dev/null \
  && ok "ratchet flags a rule whose failure recurred after activation" || bad "ratchet retire signal"
jq -e '.missingOriginFailure|type=="array"' "$WORK/ratchet-report.json" >/dev/null \
  && ok "ratchet report lists missing originFailure" || bad "ratchet missing origin"
# Project scope: proposal -> human verify -> active pack entry.
( cd "$RCP" && bash scripts/sdlc cognition add --scope project --type context \
    --statement "project memory probe" --owner tester --json > "$WORK/cog-project.json" )
cog_id="$(jq -r '.id' "$WORK/cog-project.json")"
jq -e '.status=="proposed" and .scope=="project"' "$RCP/knowledge/proposals/$cog_id.json" >/dev/null \
  && ok "project cognition starts as a proposal" || bad "project cognition proposal"
( cd "$RCP" && bash scripts/sdlc cognition verify "$cog_id" --owner tester >/dev/null )
jq -e --arg id "$cog_id" '.items[]|select(.id==$id and .status=="active")' "$RCP/knowledge/pack.json" >/dev/null \
  && ok "project cognition activates after human verify" || bad "project cognition active"

# 6j. Context slimming, directory rules and generated counts.
[ -f "$ROOT/docs/context-budget.md" ] && [ -f "$ROOT/docs/stage-handbook.md" ] && [ -f "$ROOT/docs/stack-rules.md" ] \
  && ok "context budget/stage/stack docs exist" || bad "context docs"
[ "$(wc -l < "$ROOT/AGENTS.md" | tr -d ' ')" -le 220 ] \
  && ok "AGENTS.md stays within the context budget" || bad "AGENTS.md budget"
bash "$ROOT/scripts/doc-counts.sh" --check >/dev/null \
  && ok "doc counts are generated and current" || bad "doc counts"
[ -f "$CTX/.claude/rules/apis.md" ] && [ -f "$CTX/.claude/rules/domain.md" ] \
  && [ -f "$CTX/.claude/rules/infrastructure.md" ] && [ -f "$CTX/.claude/rules/tests.md" ] \
  && ok "service repo ships directory rules" || bad "directory rules"

# 6k. Eval suite + behavior harness.
[ "$(find "$ROOT/evals/tasks" -maxdepth 1 -name '*.md' | wc -l | tr -d ' ')" -ge 20 ] \
  && ok "eval suite has at least 20 tasks" || bad "eval task count"
python3 "$ROOT/evals/run.py" --verify-only --threshold 1.0 --report "$WORK/eval-report.json" >/dev/null 2>&1 \
  && jq -e '.verifyOnly==true and .passRate==1 and (.results|length)>=20' "$WORK/eval-report.json" >/dev/null \
  && ok "eval runner writes a passing baseline report" || bad "eval baseline report"
# Test quality: coverage threshold and flaky runs (synthetic fixtures).
TQ="$WORK/test-quality"
mkdir -p "$TQ/build/reports/jacoco/test" "$TQ/sdlc"
printf '%s\n' '{"flakyRuns":2,"coverageMin":50,"mutationEnabled":false}' > "$TQ/sdlc/test-quality.json"
printf '%s\n' '<report><counter type="LINE" missed="40" covered="60"/></report>' > "$TQ/build/reports/jacoco/test/jacocoTestReport.xml"
( cd "$TQ" && bash "$ROOT/scripts/test-quality.sh" . --coverage-only --json | jq -e '.ok==true' >/dev/null ) \
  && ok "test-quality accepts coverage above the threshold" || bad "test-quality coverage pass"
printf '%s\n' '<report><counter type="LINE" missed="90" covered="10"/></report>' > "$TQ/build/reports/jacoco/test/jacocoTestReport.xml"
if ( cd "$TQ" && bash "$ROOT/scripts/test-quality.sh" . --coverage-only >/dev/null 2>&1 ); then
  bad "test-quality rejects coverage below the threshold"
else
  ok "test-quality rejects coverage below the threshold"
fi
printf '%s\n' '<report><counter type="LINE" missed="40" covered="60"/></report>' > "$TQ/build/reports/jacoco/test/jacocoTestReport.xml"
( cd "$TQ" && bash "$ROOT/scripts/test-quality.sh" . --test-cmd true --flaky-runs 2 --json | jq -e '.checks[]|select(.check=="flaky" and .ok==true)' >/dev/null ) \
  && ok "test-quality accepts stable repeated runs" || bad "test-quality flaky pass"
# Test weakening guard: removing an assertion requires explicit approval.
TW="$WORK/test-weakening"
mkdir -p "$TW/src/test/java" "$TW/.githooks" "$TW/hooks"
cp "$ROOT/hooks/test-weakening-guard.sh" "$TW/hooks/"
( cd "$TW" && git init -q && git config user.email t@e && git config user.name t \
  && printf 'class ProbeTest { void x() { assert true; } }\n' > src/test/java/ProbeTest.java \
  && git add -A && git commit -qm init \
  && printf 'class ProbeTest { void x() { } }\n' > src/test/java/ProbeTest.java && git add -A )
if ( cd "$TW" && bash hooks/test-weakening-guard.sh >/dev/null 2>&1 ); then
  bad "test-weakening guards removed assertions"
else
  ok "test-weakening guards removed assertions"
fi
( cd "$TW" && SDL_TEST_CHANGE_APPROVED=1 SDL_TEST_CHANGE_REASON=refactor bash hooks/test-weakening-guard.sh >/dev/null 2>&1 ) \
  && ok "test-weakening accepts an approved change" || bad "test-weakening approval"
[ -f "$ROOT/docs/behavior-harness.md" ] && [ -f "$CTX/src/itest/resources/fixtures/README.md" ] \
  && ok "behavior harness docs and fixture policy exist" || bad "behavior harness docs"

# 7. framework skills config
"$ROOT/scripts/validate-skills.sh" >/dev/null && ok "validate-skills passes" || bad "validate-skills"

echo ""
echo "selftest: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
