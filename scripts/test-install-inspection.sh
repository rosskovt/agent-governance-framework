#!/usr/bin/env bash
# test-install-inspection.sh — focused checks for verify-install.sh and the
# quoted Claude hook commands. Every fixture is disposable and isolated.
set -uo pipefail
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/agf-inspection.XXXXXX"); trap 'rm -rf "$WORK"' EXIT
VERIFY="$SRC/scripts/verify-install.sh"
SNIP="$SRC/hooks/settings.snippet.json"
fails=0
pass() { echo "  ok: $1"; }
fail() { echo "  FAIL: $1"; fails=$((fails+1)); }
has_out() { grep -qF -- "$1" <<<"$OUT" && pass "$2" || fail "$2"; }
B=${1:-$(command -v bash)}
OUT=""; RC=0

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

echo "== clean positive control"
BASE="$WORK/base project"
setup_full "$BASE"
verify advanced
[[ $RC -eq 0 ]] && pass "clean level 3 install exits 0" || { fail "clean install exit $RC"; echo "$OUT"; }
has_out 'STATIC INSTALL VERIFIED' "clean output labels static verification"
has_out 'RUNTIME NOT TESTED' "clean output states runtime is untested"
has_out 'matches the framework copy' "clean hooks match known copies"

echo "== target config is never sourced"
CONFIG_SENTINEL="$WORK/config-was-sourced"
copy_fixture "$WORK/reg-config"
printf "\ntouch '%s'\n" "$CONFIG_SENTINEL" >> .claude/hooks.config
touch_line=$(wc -l < .claude/hooks.config | tr -d ' ')
cfg_sum=$(cksum < .claude/hooks.config)
verify advanced
[[ $RC -eq 1 ]] && pass "static verifier reports the extra config command" || fail "config command verdict was $RC"
has_out "UNVERIFIED: .claude/hooks.config line(s) $touch_line: not a plain KEY=value line" "extra config command is reported unverified"
[[ ! -e "$CONFIG_SENTINEL" ]] && pass "target hooks.config was not sourced" || fail "target hooks.config executed"
[[ "$(cksum < .claude/hooks.config)" == "$cfg_sum" ]] && pass "target hooks.config stayed unchanged" || fail "target hooks.config changed"
! grep -q 'STATIC INSTALL VERIFIED' <<<"$OUT" && pass "no static success with an extra config command" || fail "false static success"

echo "== config lines that are not plain KEY=value"
for bad in "DESTRUCTIVE_PATTERNS ='x'" "unset DESTRUCTIVE_PATTERNS" \
           "true; DESTRUCTIVE_PATTERNS=''" "if true; then DESTRUCTIVE_PATTERNS=''; fi" \
           "source ./other" 'eval "X=1"' "DESTRUCTIVE_PATTERNS+='x'" "A=1 B=2" \
           'OTHER="${DESTRUCTIVE_PATTERNS:=x}"' 'OTHER="a\"; X=1 #"' 'OTHER="a\\"'; do
  copy_fixture "$WORK/reg-nonplain"
  printf '\n%s\n' "$bad" >> .claude/hooks.config
  badline=$(wc -l < .claude/hooks.config | tr -d ' ')
  verify advanced
  [[ $RC -eq 1 ]] && pass "non-plain line is unverified: $bad" || fail "non-plain line passed: $bad (exit $RC)"
  has_out "UNVERIFIED: .claude/hooks.config line(s) $badline: not a plain KEY=value line" "line $badline is named: $bad"
  ! grep -q 'STATIC INSTALL VERIFIED' <<<"$OUT" && pass "no static success: $bad" || fail "false static success: $bad"
  cd "$WORK" && rm -rf "$WORK/reg-nonplain"
done

copy_fixture "$WORK/reg-crlf"
awk '{ printf "%s\r\n", $0 }' .claude/hooks.config > cfg.tmp && mv cfg.tmp .claude/hooks.config
verify advanced
[[ $RC -eq 1 ]] && pass "CRLF config is unverified" || fail "CRLF config passed (exit $RC)"
has_out 'UNVERIFIED: .claude/hooks.config line(s) 1, 2' "CRLF line numbers are named"
! grep -q 'STATIC INSTALL VERIFIED' <<<"$OUT" && pass "no static success with CRLF" || fail "false static success with CRLF"
cd "$WORK" && rm -rf "$WORK/reg-crlf"

copy_fixture "$WORK/reg-nul"
cp .claude/hooks.config cfg.keep
{ printf "DESTRUCTIVE_PATTERNS=''\n# \000\n"; cat cfg.keep; } > .claude/hooks.config
verify advanced
[[ $RC -eq 1 ]] && pass "NUL byte is unverified" || fail "NUL byte passed (exit $RC)"
has_out 'UNVERIFIED: .claude/hooks.config holds a NUL byte' "NUL byte is named"
! grep -q 'STATIC INSTALL VERIFIED' <<<"$OUT" && pass "no static success with a NUL byte" || fail "false static success with a NUL byte"
cd "$WORK" && rm -rf "$WORK/reg-nul"

echo "== plain KEY=value lines still pass"
copy_fixture "$WORK/reg-plain-control"
verify advanced
[[ $RC -eq 0 ]] && pass "unchanged config stays verified" || fail "unchanged config failed (exit $RC)"
has_out '.claude/hooks.config holds only plain KEY=value lines' "plain config is named"
cd "$WORK" && rm -rf "$WORK/reg-plain-control"
for good in "  export EXTRA='a b; unset X \$HOME'" 'EXTRA="plain text"' "EXTRA=0" "EXTRA=" \
            "EXTRA=1   # note" "# DESTRUCTIVE_PATTERNS=''" 'ENV_BLOCK_PATTERN="\.env"'; do
  copy_fixture "$WORK/reg-plain"
  printf '\n%s\n' "$good" >> .claude/hooks.config
  verify advanced
  [[ $RC -eq 0 ]] && pass "plain line stays verified: $good" || fail "plain line broke the install: $good (exit $RC)"
  has_out 'STATIC INSTALL VERIFIED' "plain line is a static pass: $good"
  cd "$WORK" && rm -rf "$WORK/reg-plain"
done

copy_fixture "$WORK/reg-nonplain-content"
printf "\nDESTRUCTIVE_PATTERNS ='x'\n" >> .claude/hooks.config
badline=$(wc -l < .claude/hooks.config | tr -d ' ')
verify advanced
has_out "line(s) $badline:" "the message names the right line number"
! grep -qF "DESTRUCTIVE_PATTERNS ='x'" <<<"$OUT" && pass "the message does not echo the line" || fail "the message echoed the line"
cd "$WORK" && rm -rf "$WORK/reg-nonplain-content"

echo "== target memory checker is never run"
MEMORY_SENTINEL="$WORK/memory-script-was-run"
copy_fixture "$WORK/reg-memory"
cat > scripts/check-memory-index.sh <<EOF
#!/usr/bin/env bash
touch '$MEMORY_SENTINEL'
exit 0
EOF
chmod +x scripts/check-memory-index.sh
mem_sum=$(cksum < scripts/check-memory-index.sh)
verify advanced
[[ $RC -eq 1 ]] && pass "custom memory checker leaves the install unverified" || fail "custom memory checker verdict was $RC"
[[ ! -e "$MEMORY_SENTINEL" ]] && pass "target memory checker was not executed" || fail "target memory checker executed"
[[ "$(cksum < scripts/check-memory-index.sh)" == "$mem_sum" ]] && pass "custom memory checker stayed unchanged" || fail "custom memory checker changed"
has_out 'check-memory-index.sh differs from the framework copy' "custom memory checker is reported unverified"
has_out 'memory hub content matches its index' "trusted framework memory checker ran"
! grep -q 'STATIC INSTALL VERIFIED' <<<"$OUT" && pass "no static success with a custom target checker" || fail "false static success"

echo "== executable inert hooks are not accepted by existence"
HOOK_SENTINEL="$WORK/hook-was-run"
copy_fixture "$WORK/reg-hooks"
for h in pre-write-destructive-scan session-start-inject-memory pre-read-env-rewrite \
         session-handoff-nudge pre-compact-snapshot post-compact-resume; do
  cat > ".claude/hooks/$h.sh" <<EOF
#!/usr/bin/env bash
touch '$HOOK_SENTINEL'
exit 0
EOF
  chmod +x ".claude/hooks/$h.sh"
done
hooks_before=$(find .claude/hooks -maxdepth 1 -type f -print | sort | xargs cksum)
verify advanced
[[ $RC -eq 1 && ! -e "$HOOK_SENTINEL" ]] && pass "inert hooks are neither run nor accepted" \
  || fail "inert hook regression (exit $RC)"
has_out 'session-start-inject-memory.sh differs from the framework copy' "altered hook is reported unverified"
[[ "$(find .claude/hooks -maxdepth 1 -type f -print | sort | xargs cksum)" == "$hooks_before" ]] \
  && pass "custom hook files stayed unchanged" || fail "custom hook files changed"

echo "== managed sections stay checked"
copy_fixture "$WORK/reg-managed"
grep -v '^<!-- /agf:level-3 -->$' AGENTS.md > AGENTS.tmp && mv AGENTS.tmp AGENTS.md
sum_before=$(cksum < AGENTS.md)
verify advanced
sum_after=$(cksum < AGENTS.md)
[[ $RC -eq 1 && "$sum_before" == "$sum_after" ]] && pass "damaged section fails and stays unchanged" \
  || fail "damaged managed section was accepted or changed"
has_out 'FAIL: AGENTS.md has no complete level 3 rules' "damaged level 3 section is reported"
has_out 'ok: CLAUDE.md has level 3 rules' "other managed sections are still checked"

echo "== an unmarked one-line AGENTS file is unverified"
copy_fixture "$WORK/reg-unmarked"
printf 'Read SPRINT_STATE.md first.\n' > AGENTS.md
verify advanced
[[ $RC -eq 1 ]] && pass "unmarked custom rules do not pass" || fail "unmarked rules passed"
has_out 'UNVERIFIED: AGENTS.md has custom rules without an agf:levels marker' "unmarked custom rules are named"

echo "== user template syntax is never treated as an AGF placeholder"
copy_fixture "$WORK/reg-user-template"
printf 'Read SPRINT_STATE.md first.\nTemplate example: {{customer_name}}\n' > CLAUDE.md
sum_before=$(cksum < CLAUDE.md)
verify beginner
[[ $RC -eq 1 ]] && pass "(a) user template syntax does not pass" || fail "(a) user template syntax passed (exit $RC)"
[[ "$(cksum < CLAUDE.md)" == "$sum_before" ]] && pass "(a) CLAUDE.md stayed unchanged" || fail "(a) CLAUDE.md changed"
has_out 'HAS UNVERIFIED ITEMS' "(a) the verdict is unverified"
! grep -q 'VERIFICATION FAILED' <<<"$OUT" && pass "(a) no verification failed" || fail "(a) printed VERIFICATION FAILED"
! grep -q 'FAIL:' <<<"$OUT" && pass "(a) no FAIL line" || fail "(a) printed a FAIL line"
has_out 'UNVERIFIED: CLAUDE.md holds 1 line(s) with {{...}} text' "(a) user template syntax is named"

copy_fixture "$WORK/reg-agf-user-ph"
printf 'Template example: {{customer_name}}\n' >> CLAUDE.md
verify beginner
[[ $RC -eq 0 ]] && pass "(b) AGF file with a user placeholder exits 0" || fail "(b) exit $RC"
has_out 'info: CLAUDE.md has 1 other {{...}} name(s)' "(b) user placeholder is left alone"
! grep -q 'FAIL: CLAUDE.md' <<<"$OUT" && pass "(b) user placeholder is not a FAIL" || fail "(b) user placeholder failed"

copy_fixture "$WORK/reg-agf-known-ph"
printf '{{PROJECT_NAME}}\n' >> CLAUDE.md
verify beginner
[[ $RC -eq 1 ]] && pass "(c) leftover AGF placeholder fails" || fail "(c) leftover AGF placeholder passed"
has_out 'FAIL: CLAUDE.md still has 1 line(s)' "(c) AGF placeholder is named as a FAIL"

copy_fixture "$WORK/reg-user-known-ph"
printf 'Read SPRINT_STATE.md first.\n{{PROJECT_NAME}}\n' > CLAUDE.md
verify beginner
[[ $RC -eq 1 ]] && pass "(d) user file with an AGF name is unverified" || fail "(d) exit $RC"
has_out 'UNVERIFIED: CLAUDE.md holds 1 line(s)' "(d) user file is named UNVERIFIED"
! grep -q 'FAIL: CLAUDE.md' <<<"$OUT" && pass "(d) user file is not a FAIL" || fail "(d) user file failed"

copy_fixture "$WORK/reg-agf-sprint-ph"
printf '\n{{BRANCH}}\n' >> SPRINT_STATE.md
verify beginner
[[ $RC -eq 1 ]] && pass "(e) leftover SPRINT_STATE placeholder fails" || fail "(e) exit $RC"
has_out 'FAIL: SPRINT_STATE.md still has 1 line(s)' "(e) SPRINT_STATE placeholder is named"

copy_fixture "$WORK/reg-user-sprint-ph"
printf '# My own state\n\n{{customer_name}}\n' > SPRINT_STATE.md
verify beginner
[[ $RC -eq 1 ]] && pass "(f) user SPRINT_STATE is unverified" || fail "(f) exit $RC"
has_out 'UNVERIFIED: SPRINT_STATE.md holds 1 line(s)' "(f) user SPRINT_STATE is named"
! grep -q 'FAIL: SPRINT_STATE.md' <<<"$OUT" && pass "(f) user SPRINT_STATE is not a FAIL" || fail "(f) user SPRINT_STATE failed"

copy_fixture "$WORK/reg-agf-and-user"
printf 'Read SPRINT_STATE.md first.\nTemplate example: {{customer_name}}\n' > AGENTS.md
printf '{{PROJECT_NAME}}\n' >> CLAUDE.md
verify beginner
[[ $RC -eq 1 ]] && pass "(g) mixed AGF and user files are judged separately" || fail "(g) exit $RC"
has_out 'FAIL: CLAUDE.md still has 1 line(s)' "(g) the AGF file fails"
has_out 'UNVERIFIED: AGENTS.md holds 1 line(s)' "(g) the user file is unverified"
! grep -q 'FAIL: AGENTS.md' <<<"$OUT" && pass "(g) the user file is not judged as AGF" || fail "(g) the user file failed"

echo "== overrides, empty controls and disabled hooks"
copy_fixture "$WORK/reg-empty"
printf '\nPRECOMMIT_SOURCE_PATTERN=""\n' >> .claude/hooks.config
verify advanced
[[ $RC -eq 1 ]] && pass "last assignment wins" || fail "empty override accepted"
has_out 'PRECOMMIT_SOURCE_PATTERN is empty' "empty pattern named"
copy_fixture "$WORK/reg-dynamic"
printf '\nDESTRUCTIVE_PATTERNS="$CUSTOM_PATTERN"\n' >> .claude/hooks.config
verify advanced
[[ $RC -eq 1 ]] && pass "dynamic values unverified" || fail "dynamic control accepted"
has_out "UNVERIFIED: DESTRUCTIVE_PATTERNS" "dynamic assignment named"
copy_fixture "$WORK/reg-memory-settings"
printf "\nINJECT_FILES='absent.md'\nBACKUP_DIR='docs/reports'\n" >> .claude/hooks.config
verify advanced
has_out 'memory/absent.md missing' "missing injection named"
has_out 'retire legacy BACKUP_DIR' "legacy backup location flagged"

echo "== level 3 required settings and regex syntax"
copy_fixture "$WORK/reg-env-empty"
printf "\nENV_BLOCK_PATTERN=''\n" >> .claude/hooks.config
verify advanced
[[ $RC -eq 1 ]] && pass "empty ENV_BLOCK_PATTERN fails" || fail "empty ENV_BLOCK_PATTERN passed"
has_out 'FAIL: ENV_BLOCK_PATTERN is empty or missing' "empty ENV_BLOCK_PATTERN is named"
copy_fixture "$WORK/reg-env-missing"
grep -v '^ENV_BLOCK_PATTERN=' .claude/hooks.config > cfg.tmp && mv cfg.tmp .claude/hooks.config
verify advanced
[[ $RC -eq 1 ]] && pass "missing ENV_BLOCK_PATTERN fails" || fail "missing ENV_BLOCK_PATTERN passed"
has_out 'FAIL: ENV_BLOCK_PATTERN is empty or missing' "missing ENV_BLOCK_PATTERN is named"
copy_fixture "$WORK/reg-destructive-bracket"
printf "\nDESTRUCTIVE_PATTERNS='['\n" >> .claude/hooks.config
verify advanced
[[ $RC -eq 1 ]] && pass "malformed DESTRUCTIVE_PATTERNS fails" || fail "malformed DESTRUCTIVE_PATTERNS passed"
has_out 'FAIL: DESTRUCTIVE_PATTERNS is not a valid extended regex' "malformed DESTRUCTIVE_PATTERNS is named"
if grep -qF -- 'ok: DESTRUCTIVE_PATTERNS' <<<"$OUT"; then
  fail "malformed DESTRUCTIVE_PATTERNS also printed ok"
else
  pass "malformed DESTRUCTIVE_PATTERNS has no ok line"
fi
copy_fixture "$WORK/reg-env-bracket"
printf "\nENV_BLOCK_PATTERN='('\n" >> .claude/hooks.config
verify advanced
[[ $RC -eq 1 ]] && pass "malformed ENV_BLOCK_PATTERN fails" || fail "malformed ENV_BLOCK_PATTERN passed"
has_out 'FAIL: ENV_BLOCK_PATTERN is not a valid extended regex' "malformed ENV_BLOCK_PATTERN is named"
copy_fixture "$WORK/reg-env-option"
printf "\nENV_BLOCK_PATTERN='-x'\n" >> .claude/hooks.config
verify advanced
[[ $RC -eq 1 ]] && pass "a pattern starting with - fails" || fail "a pattern starting with - passed"
has_out "FAIL: ENV_BLOCK_PATTERN starts with '-'" "a leading - is reported as a grep option"
copy_fixture "$WORK/reg-env-dynamic"
printf '\nENV_BLOCK_PATTERN="$SECRET_PATTERN"\n' >> .claude/hooks.config
verify advanced
[[ $RC -eq 1 ]] && pass "dynamic ENV_BLOCK_PATTERN is unverified" || fail "dynamic ENV_BLOCK_PATTERN passed"
has_out 'UNVERIFIED: ENV_BLOCK_PATTERN is dynamic' "dynamic ENV_BLOCK_PATTERN is named"
copy_fixture "$WORK/reg-env-escaped"
cat >> .claude/hooks.config <<'EOF'

ENV_BLOCK_PATTERN="a\\b"
EOF
verify advanced
[[ $RC -eq 1 ]] && pass "escaped double-quoted ENV_BLOCK_PATTERN is unverified" || fail "escaped double-quoted ENV_BLOCK_PATTERN passed"
has_out 'UNVERIFIED: ENV_BLOCK_PATTERN needs manual inspection' "escaped double-quoted value is named"
# The text between two double-quoted words is shell code, not one literal.
for value in '"" # "disabled"' '"[" # "todo]"' '"a"; true # "b"'; do
  copy_fixture "$WORK/reg-env-interior-quote"
  printf '\nENV_BLOCK_PATTERN=%s\n' "$value" >> .claude/hooks.config
  verify advanced
  [[ $RC -eq 1 ]] && pass "interior quote is unverified: $value" || fail "interior quote passed: $value"
  has_out 'UNVERIFIED: ENV_BLOCK_PATTERN needs manual inspection' "interior quote is named: $value"
  cd "$WORK" && rm -rf "$WORK/reg-env-interior-quote"
done
copy_fixture "$WORK/reg-custom-regex"
printf "\nENV_BLOCK_PATTERN='(^|/)secrets?[.]env$'\nDESTRUCTIVE_PATTERNS='drop database [a-z]+'\n" >> .claude/hooks.config
verify advanced
[[ $RC -eq 0 ]] && pass "valid custom regex literals still pass" || fail "valid custom regex literals failed (exit $RC)"
has_out 'STATIC INSTALL VERIFIED' "valid custom regex output is a static pass"
copy_fixture "$WORK/reg-disabled"
printf '%s\n' '{"disableAllHooks":true}' > .claude/settings.local.json
verify advanced
[[ $RC -eq 1 ]] && pass "disabled hooks rejected" || fail "disabled hooks passed"
copy_fixture "$WORK/reg-no-instructions"
rm CLAUDE.md AGENTS.md
verify advanced
has_out 'INSTALL VERIFICATION FAILED' "empty instruction set produces a verdict"

echo "== settings compare event, matcher and command"
copy_fixture "$WORK/reg-event"
jq '.hooks.PreCompactChanged = .hooks.PreCompact | del(.hooks.PreCompact)' .claude/settings.json > s.tmp && mv s.tmp .claude/settings.json
verify advanced
[[ $RC -eq 1 ]] && pass "changed event is rejected" || fail "changed event was accepted"
has_out 'hook not wired: PreCompact [auto]' "changed event is named"
copy_fixture "$WORK/reg-matcher"
jq '(.hooks.SessionStart[] | select(.matcher == "compact") | .matcher) = "automatic"' .claude/settings.json > s.tmp && mv s.tmp .claude/settings.json
verify advanced
[[ $RC -eq 1 ]] && pass "changed matcher is rejected" || fail "changed matcher was accepted"
has_out 'hook not wired: SessionStart [compact]' "changed matcher is named"
copy_fixture "$WORK/reg-command"
jq '(.hooks.SessionStart[] | .hooks[] | select(.command | contains("post-compact-resume")) | .command) = "wrong-command"' .claude/settings.json > s.tmp && mv s.tmp .claude/settings.json
verify advanced
[[ $RC -eq 1 ]] && pass "changed command is rejected" || fail "changed command was accepted"
has_out 'hook not wired: SessionStart [compact]' "changed command is named"

write_hooks() {
  local dir=$1 h
  mkdir -p "$dir/.claude/hooks"
  for h in pre-write-destructive-scan session-start-inject-memory pre-read-env-rewrite \
           session-handoff-nudge pre-compact-snapshot post-compact-resume; do
    cat > "$dir/.claude/hooks/$h.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$0" >> "$CALL_LOG"
EOF
    chmod +x "$dir/.claude/hooks/$h.sh"
  done
}
run_commands() {
  local dir=$1 log=$2 cmd ok=1
  : > "$log"
  while IFS= read -r cmd; do
    CLAUDE_PROJECT_DIR="$dir" CALL_LOG="$log" sh -c "$cmd" >/dev/null 2>&1 || ok=0
  done < <(jq -r '.hooks | to_entries[] | .value[].hooks[]? | select(.command) | .command' "$SNIP")
  [[ $ok -eq 1 && $(wc -l < "$log" | tr -d ' ') -eq 8 ]]
}
echo "== quoted commands run from a spaced path and linked worktree"
SPACED="$WORK/space project"
mkdir -p "$SPACED"; write_hooks "$SPACED"
run_commands "$SPACED" "$WORK/space.log" && pass "all 8 commands ran from a spaced directory" || fail "spaced-path commands failed"
[[ $(grep -c "^$SPACED/.claude/hooks/" "$WORK/space.log") -eq 8 ]] \
  && pass "spaced paths stayed one shell word" || fail "spaced paths were split"
GITBASE="$WORK/path base"; newrepo "$GITBASE"
LINKED="$WORK/linked worktree"; git worktree add -q "$LINKED" HEAD
write_hooks "$LINKED"
run_commands "$LINKED" "$WORK/linked.log" && pass "all 8 commands ran from a linked worktree" || fail "linked-worktree commands failed"
[[ $(grep -c "^$LINKED/.claude/hooks/" "$WORK/linked.log") -eq 8 ]] \
  && pass "linked-worktree paths stayed one shell word" || fail "linked-worktree paths were split"

echo
[[ $fails -eq 0 ]] && echo "INSTALL INSPECTION TESTS PASSED" || echo "INSTALL INSPECTION TESTS FAILED ($fails)"
exit $(( fails > 0 ))
