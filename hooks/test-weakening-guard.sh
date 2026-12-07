#!/usr/bin/env bash
# hooks/test-weakening-guard.sh — block silent weakening of tests/lint in a commit.
#
# It looks only at staged changes to test and test-quality configuration paths:
# removing @Test/assertions/expect/verify, adding @Disabled/ignoreFailures/
# continueOnFailure, or deleting a test file. A deliberate change requires
# SDL_TEST_CHANGE_APPROVED=1 and SDL_TEST_CHANGE_REASON=<why>.
set -uo pipefail
root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$root"
paths=(src/test src/itest config/checkstyle build.gradle.kts settings.gradle.kts gradle/libs.versions.toml sdlc/test-quality.json)
diff="$(git diff --cached --unified=0 -- "${paths[@]}" 2>/dev/null || true)"
[ -n "$diff" ] || exit 0

findings=()
while IFS= read -r line; do
  case "$line" in
    -*@Test*|-*assert*|-*Assertions.*|-*expect\(*|-*verify\(*) findings+=("removed test/assertion: ${line#-}") ;;
    +*@Disabled*|+*ignoreFailures*|+*continueOnFailure*|+*failFast*false*|+*--continue*) findings+=("disabled/weakened tests: ${line#+}") ;;
  esac
done <<< "$diff"
if printf '%s\n' "$diff" | grep -qE '^deleted file mode'; then
  findings+=("test file deleted")
fi
[ "${#findings[@]}" -eq 0 ] && exit 0

if [ "${SDL_TEST_CHANGE_APPROVED:-0}" = "1" ] && [ -n "${SDL_TEST_CHANGE_REASON:-}" ]; then
  echo "test-weakening-guard: approved test change (${SDL_TEST_CHANGE_REASON})" >&2
  exit 0
fi
echo "test-weakening-guard: staged test/lint changes look like weakening:" >&2
printf '  - %s\n' "${findings[@]}" >&2
echo "  If intentional, commit with SDL_TEST_CHANGE_APPROVED=1 SDL_TEST_CHANGE_REASON='why'." >&2
exit 1
