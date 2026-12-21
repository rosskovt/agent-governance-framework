#!/usr/bin/env bash
# test-install-settings.sh — verify-install.sh and the real destructive-write
# hook must agree about settings in .claude/hooks.config. Fixtures are disposable.
set -uo pipefail
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/agf-settings.XXXXXX"); trap 'rm -rf "$WORK"' EXIT
VERIFY="$SRC/scripts/verify-install.sh"
B=${1:-$(command -v bash)}
fails=0
pass() { echo "  ok: $1"; }
fail() { echo "  FAIL: $1"; fails=$((fails+1)); }
OUT=""; RC=0; HOOK_RC=0; HOOK_OUT=""; N=0; BASE_LINES=0
if ! command -v python3 >/dev/null 2>&1; then
  echo "FAIL - python3 is required to build the payloads"; exit 1
fi
PY3=$(command -v python3)

newrepo() {
  mkdir -p "$1" && cd "$1" && git init -q -b main . &&
    git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m init
}
verify() {
  OUT=$("$B" "$VERIFY" --level "$1" --target . 2>&1); RC=$?
}
copy_fixture() {
  mkdir -p "$1" && cp -R "$BASE/." "$1/" && cd "$1"
}
newcase() { # newcase <name>
  cd "$WORK" && copy_fixture "$WORK/$1 case"
  N=$BASE_LINES
}
append_line() { # append_line <config line>
  printf '%s\n' "$1" >> .claude/hooks.config
  N=$(wc -l < .claude/hooks.config | tr -d ' ')
}
setup_full() {
  local n
  newrepo "$1"
  OUT=$(AGF_SOURCE="$SRC" "$B" -s < "$SRC/get.sh" 2>&1); RC=$?
  [[ $RC -eq 0 ]] || { fail "Beginner fixture failed: $OUT"; return 1; }
  for n in 1 2 3; do
    OUT=$("$B" "$SRC/scripts/install.sh" --level "$n" --target . 2>&1); RC=$?
    [[ $RC -eq 0 ]] || { fail "level $n fixture failed: $OUT"; return 1; }
  done
  chmod +x .claude/hooks/*.sh scripts/*.sh .githooks/pre-commit .githooks/pre-push
  git config core.hooksPath .githooks
  cp .claude/hooks/settings.snippet.json .claude/settings.json
  sed 's/{{GENERATED_AT_INSTALL}}/test-salt/' .claude/hooks.config > .claude/hooks.config.tmp &&
    mv .claude/hooks.config.tmp .claude/hooks.config
  sed -e 's|{{HOOK_PATH}}|session-handoff-nudge.sh|g' \
      -e 's|{{HANDOFF_DIR}}|docs/handoffs|g' \
      -e 's|{{HANDOFF_TEMPLATE}}|docs/handoffs/TEMPLATE.md|g' \
      -e 's|{{YYYY-MM-DD}}|2026-12-13|g' \
      -e 's|{{STATE_FILE}}|SPRINT_STATE.md|g' \
      .claude/rules/session-handoff.md > .claude/rules/session-handoff.tmp &&
    mv .claude/rules/session-handoff.tmp .claude/rules/session-handoff.md
  printf '\n- [Example](feedback_example.md) — test memory\n' >> memory/MEMORY.md
  cat > memory/feedback_example.md <<'EOF'
---
name: Example
description: Test memory
type: feedback
---
Test.
EOF
}

has_out() { grep -qF -- "$1" <<<"$OUT" && pass "$2" || fail "$2"; }
has_line() { grep -qxF -- "$1" <<<"$OUT" && pass "$2" || fail "$2"; }
no_out() { ! grep -qF -- "$1" <<<"$OUT" && pass "$2" || fail "$2"; }
no_value() { # no_value <value> <label>
  if grep -qF -- "$1" <<<"$OUT"; then fail "$2: value appeared in output"; else pass "$2: value not in output"; fi
}
no_static() { # no_static <label>
  if grep -qF 'STATIC INSTALL VERIFIED' <<<"$OUT"; then fail "$1: false static success"; else pass "$1: no static success"; fi
}
check_verdict() { # check_verdict <verified|unverified|failed> <label>
  local want="$1" label="$2"
  case "$want" in
    verified)
      [[ $RC -eq 0 ]] && pass "$label: exit 0" || fail "$label: exit $RC (expected 0)"
      has_line 'STATIC INSTALL VERIFIED (level 0-3); RUNTIME NOT TESTED' "$label: static install verified" ;;
    unverified)
      [[ $RC -eq 1 ]] && pass "$label: exit 1" || fail "$label: exit $RC (expected 1)"
      has_line 'INSTALL VERIFICATION HAS UNVERIFIED ITEMS (level 0-3); RUNTIME NOT TESTED' "$label: unverified verdict"
      no_static "$label" ;;
    failed)
      [[ $RC -eq 1 ]] && pass "$label: exit 1" || fail "$label: exit $RC (expected 1)"
      has_line 'INSTALL VERIFICATION FAILED (level 0-3); RUNTIME NOT TESTED' "$label: failed verdict"
      no_static "$label" ;;
  esac
}
check_not_verified() { # check_not_verified <label>
  [[ $RC -eq 1 ]] && pass "$1: exit 1" || fail "$1: exit $RC (expected 1)"
  no_static "$1"
  if grep -qF 'INSTALL VERIFICATION HAS UNVERIFIED ITEMS' <<<"$OUT" || grep -qF 'INSTALL VERIFICATION FAILED' <<<"$OUT"; then
    pass "$1: verifier reports not verified"
  else fail "$1: no not-verified verdict"; fi
}
run_hook() { # run_hook <file_path> <content>
  local payload
  payload=$("$PY3" -c 'import json,sys; print(json.dumps({"tool_name":"Write","tool_input":{"file_path":sys.argv[1],"content":sys.argv[2]}}))' "$1" "$2")
  HOOK_OUT=$(printf '%s' "$payload" | (unset HOOKS_CONFIG; CLAUDE_PROJECT_DIR="$PWD" "$B" .claude/hooks/pre-write-destructive-scan.sh) 2>/dev/null)
  HOOK_RC=$?
}
expect_hook() { # expect_hook <deny|allow> <label>
  local want="$1" label="$2"
  if [[ $HOOK_RC -ne 0 ]]; then fail "$label: hook exit $HOOK_RC"; return; fi
  if [[ "$want" == deny ]]; then
    grep -q '"permissionDecision":"deny"' <<<"$HOOK_OUT" && pass "$label: real hook denies" || fail "$label: real hook did not deny"
  else
    [[ -z "$HOOK_OUT" ]] && pass "$label: real hook allows" || fail "$label: real hook did not allow"
  fi
}
hook_destructive() { # hook_destructive <deny|allow> <label>
  run_hook "$PWD/src/a.sql" 'DROP TABLE demo'
  expect_hook "$1" "$2"
}

echo "== clean Advanced fixture in a path with spaces"
BASE="$WORK/base project"
setup_full "$BASE" || exit 1
BASE_LINES=$(wc -l < "$BASE/.claude/hooks.config" | tr -d ' ')

echo "== no extra line"
newcase clean
verify advanced
check_verdict verified "no extra line"
has_line '  ok: SCAN_EXEMPT_PATHS does not match the sample code paths' "no extra line: exempt pattern checked"
hook_destructive deny "no extra line"
run_hook "$PWD/src/a.sql" 'SELECT 1;'
expect_hook allow "no extra line harmless Write"

echo "== PATH=/nonexistent"
newcase path-nonexistent
line='PATH=/nonexistent'
append_line "$line"
verify advanced
check_verdict unverified "PATH=/nonexistent"
has_line "  UNVERIFIED: .claude/hooks.config line $N (PATH): sets a reserved shell name, which can stop the hooks from working; inspect by hand" "PATH=/nonexistent: names line and PATH"
no_out "$line" "PATH=/nonexistent: line not echoed"
no_value '/nonexistent' "PATH=/nonexistent"
hook_destructive allow "PATH=/nonexistent"

echo "== UID=5"
newcase uid
line='UID=5'
append_line "$line"
verify advanced
check_verdict unverified "UID=5"
has_line "  UNVERIFIED: .claude/hooks.config line $N (UID): sets a reserved shell name, which can stop the hooks from working; inspect by hand" "UID=5: names line and UID"
no_out "$line" "UID=5: line not echoed"
hook_destructive allow "UID=5"

echo "== SCAN_EXEMPT_PATHS='.'"
newcase exempt-dot
line="SCAN_EXEMPT_PATHS='.'"
append_line "$line"
verify advanced
check_verdict failed "SCAN_EXEMPT_PATHS='.'"
has_line '  FAIL: SCAN_EXEMPT_PATHS matches every sample path, so the destructive-write hook skips all files' "SCAN_EXEMPT_PATHS='.': fail message"
no_out "$line" "SCAN_EXEMPT_PATHS='.': line not echoed"
hook_destructive allow "SCAN_EXEMPT_PATHS='.'"

echo "== SCAN_EXEMPT_PATHS='.*'"
newcase exempt-dotstar
line="SCAN_EXEMPT_PATHS='.*'"
append_line "$line"
verify advanced
check_verdict failed "SCAN_EXEMPT_PATHS='.*'"
has_line '  FAIL: SCAN_EXEMPT_PATHS matches every sample path, so the destructive-write hook skips all files' "SCAN_EXEMPT_PATHS='.*': fail message"
no_out "$line" "SCAN_EXEMPT_PATHS='.*': line not echoed"
no_value '.*' "SCAN_EXEMPT_PATHS='.*'"
hook_destructive allow "SCAN_EXEMPT_PATHS='.*'"

echo "== export SCAN_EXEMPT_PATHS=\".\""
newcase exempt-export-dot
line='export SCAN_EXEMPT_PATHS="."'
append_line "$line"
verify advanced
check_verdict failed "export SCAN_EXEMPT_PATHS=dot"
has_line '  FAIL: SCAN_EXEMPT_PATHS matches every sample path, so the destructive-write hook skips all files' "export SCAN_EXEMPT_PATHS=dot: fail message"
no_out "$line" "export SCAN_EXEMPT_PATHS=dot: line not echoed"
hook_destructive allow "export SCAN_EXEMPT_PATHS=dot"

echo "== SCAN_EXEMPT_PATHS='docs/|' (empty alternative)"
newcase exempt-empty-alt
line="SCAN_EXEMPT_PATHS='docs/|'"
append_line "$line"
verify advanced
no_out "$line" "docs/|: line not echoed"
no_value 'docs/|' "docs/|"
run_hook "$PWD/src/a.sql" 'DROP TABLE demo'
if [[ $HOOK_RC -ne 0 ]]; then
  fail "docs/|: hook exit $HOOK_RC"
elif [[ -z "$HOOK_OUT" ]]; then
  pass "docs/|: real hook allows on this grep"
  check_not_verified "docs/|"
else
  grep -q '"permissionDecision":"deny"' <<<"$HOOK_OUT" && pass "docs/|: real hook denies on this grep" || fail "docs/|: unexpected hook output"
  grep -E 'docs/|' </dev/null >/dev/null 2>&1; grep_rc=$?
  if [[ $grep_rc -gt 1 ]]; then
    check_verdict failed "docs/|"
    has_line '  FAIL: SCAN_EXEMPT_PATHS is not a valid extended regex' "docs/|: invalid regex reported on this grep"
  else
    if grep -qF 'matches every sample path' <<<"$OUT"; then fail "docs/|: verifier claims every path matched but hook denied"; else pass "docs/|: verifier did not claim every path matched"; fi
  fi
fi

echo "== PATH='/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin'"
newcase path-usable
line="PATH='/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin'"
append_line "$line"
verify advanced
check_verdict unverified "usable PATH"
has_line "  UNVERIFIED: .claude/hooks.config line $N (PATH): sets a reserved shell name, which can stop the hooks from working; inspect by hand" "usable PATH: names line and PATH"
no_out "$line" "usable PATH: line not echoed"
no_value '/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin' "usable PATH"
if grep -qi 'broken' <<<"$OUT"; then fail "usable PATH: text says broken"; else pass "usable PATH: no broken wording"; fi
hook_destructive deny "usable PATH"

echo "== export BASH_ENV=/zq"
newcase bash-env
line='  export BASH_ENV=/zq'
append_line "$line"
verify advanced
check_verdict unverified "BASH_ENV"
has_line "  UNVERIFIED: .claude/hooks.config line $N (BASH_ENV): sets a reserved shell name, which can stop the hooks from working; inspect by hand" "BASH_ENV: names line and BASH_ENV"
no_out "$line" "BASH_ENV: line not echoed"
no_value '/zq' "BASH_ENV"
hook_destructive deny "BASH_ENV"

echo "== SCAN_EXEMPT_PATHS='\.sql$'"
newcase exempt-sql
line="SCAN_EXEMPT_PATHS='\.sql\$'"
append_line "$line"
verify advanced
check_verdict unverified "exempt sql"
has_line '  UNVERIFIED: SCAN_EXEMPT_PATHS matches ordinary code paths in this project; the destructive-write hook skips those files, inspect by hand' "exempt sql: ordinary paths message"
no_out "$line" "exempt sql: line not echoed"
no_value '\.sql$' "exempt sql"
hook_destructive allow "exempt sql"

echo "== SCAN_EXEMPT_PATHS='docs/|vendor/fixtures/'"
newcase exempt-good
line="SCAN_EXEMPT_PATHS='docs/|vendor/fixtures/'"
append_line "$line"
verify advanced
check_verdict verified "good exempt pattern"
has_line '  ok: SCAN_EXEMPT_PATHS does not match the sample code paths' "good exempt pattern: checked"
no_out "$line" "good exempt pattern: line not echoed"
no_value 'docs/|vendor/fixtures/' "good exempt pattern"
hook_destructive deny "good exempt pattern"

echo "== SCAN_EXEMPT_PATHS=''"
newcase exempt-empty
line="SCAN_EXEMPT_PATHS=''"
append_line "$line"
verify advanced
check_verdict verified "empty exempt pattern"
has_line '  ok: SCAN_EXEMPT_PATHS inspected as a literal assignment' "empty exempt pattern: inspected"
no_out "$line" "empty exempt pattern: line not echoed"
hook_destructive deny "empty exempt pattern"

echo "== SCAN_EXEMPT_PATHS='.' then SCAN_EXEMPT_PATHS='docs/'"
newcase exempt-last-good
line1="SCAN_EXEMPT_PATHS='.'"
line2="SCAN_EXEMPT_PATHS='docs/'"
append_line "$line1"
append_line "$line2"
verify advanced
check_verdict verified "last assignment wins (good)"
has_line '  ok: SCAN_EXEMPT_PATHS does not match the sample code paths' "last assignment wins (good): docs checked"
no_out "$line1" "last good: first line not echoed"
no_out "$line2" "last good: last line not echoed"
hook_destructive deny "last assignment wins (good)"

echo "== SCAN_EXEMPT_PATHS='docs/' then SCAN_EXEMPT_PATHS='.'"
newcase exempt-last-bad
line1="SCAN_EXEMPT_PATHS='docs/'"
line2="SCAN_EXEMPT_PATHS='.'"
append_line "$line1"
append_line "$line2"
verify advanced
check_verdict failed "last assignment wins (bad)"
has_line '  FAIL: SCAN_EXEMPT_PATHS matches every sample path, so the destructive-write hook skips all files' "last assignment wins (bad): fail message"
no_out "$line1" "last bad: first line not echoed"
no_out "$line2" "last bad: last line not echoed"
hook_destructive allow "last assignment wins (bad)"

echo "== SCAN_EXEMPT_PATHS='['"
newcase exempt-invalid
line="SCAN_EXEMPT_PATHS='['"
append_line "$line"
verify advanced
check_verdict failed "invalid regex"
has_line '  FAIL: SCAN_EXEMPT_PATHS is not a valid extended regex' "invalid regex: fail message"
no_out "$line" "invalid regex: line not echoed"
hook_destructive deny "invalid regex"

echo "== SCAN_EXEMPT_PATHS='-e.'"
newcase exempt-option
line="SCAN_EXEMPT_PATHS='-e.'"
append_line "$line"
verify advanced
check_verdict failed "leading dash"
has_line "  FAIL: SCAN_EXEMPT_PATHS starts with '-', which grep -E would read as an option" "leading dash: fail message"
no_out "$line" "leading dash: line not echoed"
no_value '-e.' "leading dash"
hook_destructive allow "leading dash"

echo "== MY_OWN_SETTING=1"
newcase own-setting
line='MY_OWN_SETTING=1'
append_line "$line"
verify advanced
check_verdict verified "unrelated setting"
no_out "$line" "unrelated setting: line not echoed"
if grep -qF 'sets a reserved shell name' <<<"$OUT"; then fail "unrelated setting: flagged as reserved"; else pass "unrelated setting: not flagged"; fi
hook_destructive deny "unrelated setting"

echo "== PATH=/zq plus DESTRUCTIVE_PATTERNS=''"
newcase path-and-empty-pattern
line1='PATH=/zq'
line2="DESTRUCTIVE_PATTERNS=''"
append_line "$line1"
n1=$N
append_line "$line2"
verify advanced
check_verdict failed "PATH plus empty DESTRUCTIVE_PATTERNS"
has_line "  UNVERIFIED: .claude/hooks.config line $n1 (PATH): sets a reserved shell name, which can stop the hooks from working; inspect by hand" "PATH item still listed"
has_line '  FAIL: DESTRUCTIVE_PATTERNS is empty or missing' "empty DESTRUCTIVE_PATTERNS fails"
no_out "$line1" "PATH plus empty pattern: PATH line not echoed"
no_out "$line2" "PATH plus empty pattern: pattern line not echoed"
no_value '/zq' "PATH plus empty DESTRUCTIVE_PATTERNS"
hook_destructive allow "PATH plus empty DESTRUCTIVE_PATTERNS"

echo "== intermediate with PATH=/zq"
newcase intermediate-path
line='PATH=/zq'
append_line "$line"
verify intermediate
[[ $RC -eq 1 ]] && pass "intermediate PATH=/zq: exit 1" || fail "intermediate PATH=/zq: exit $RC (expected 1)"
has_line "  UNVERIFIED: .claude/hooks.config line $N (PATH): sets a reserved shell name, which can stop the hooks from working; inspect by hand" "intermediate PATH=/zq: PATH message"
has_line 'INSTALL VERIFICATION HAS UNVERIFIED ITEMS (level 0-2); RUNTIME NOT TESTED' "intermediate PATH=/zq: unverified verdict"
no_static "intermediate PATH=/zq"
no_out "$line" "intermediate PATH=/zq: line not echoed"
no_value '/zq' "intermediate PATH=/zq"

echo
if [[ $fails -eq 0 ]]; then echo "INSTALL SETTINGS TESTS PASSED"; exit 0; fi
echo "INSTALL SETTINGS TESTS FAILED ($fails)"; exit 1
