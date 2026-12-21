#!/usr/bin/env bash
# test-destructive-scan.sh — tests for hooks/pre-write-destructive-scan.sh.
#
# A destructive Write is blocked unless one line carries the per-project
# bypass phrase plus a reason on that same line. An allowed call prints
# NOTHING (ADR-0013); a blocked call prints hookSpecificOutput with
# permissionDecision "deny". The hook exits 0 in both cases.
#
# The allow/deny list runs in three parser modes: jq (when installed),
# python3 only, and neither (the hook then scans the raw JSON payload).
# Payloads are built with an absolute python3 path, so limiting PATH for the
# hook cannot remove the JSON builder.
#
# Usage: bash scripts/test-destructive-scan.sh   (from the framework repo root)
# Set SCAN_HOOK=<path> to test another copy of the hook (for example the
# previous release); the project config still comes from the shipped example.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOOK="${SCAN_HOOK:-$ROOT/hooks/pre-write-destructive-scan.sh}"
SALT=cafe0123
T="$(mktemp -d "${TMPDIR:-/tmp}/agf-dscan.XXXXXX")"
trap 'rm -rf "$T"' EXIT
fails=0

if ! command -v python3 >/dev/null 2>&1; then
  echo "FAIL - python3 is required to build the payloads"; exit 1
fi
PY3="$(python3 -c 'import sys; print(sys.executable)')"

P="$T/proj"
mkdir -p "$P/.claude" "$P/src" "$P/docs" "$P/memory"
CFG="$P/.claude/hooks.config"
CFG_RE="$P/.claude/hooks-regex.config"
# The shipped patterns and exempt paths stay as they are; only the salt line
# changes, so the test reads the same config a user would.
sed "s/^BYPASS_SALT=.*/BYPASS_SALT='$SALT'/" "$ROOT/hooks/hooks.config.example" > "$CFG"
sed "s/^BYPASS_SALT=.*/BYPASS_SALT='a.b*c'/" "$ROOT/hooks/hooks.config.example" > "$CFG_RE"
if ! grep -q '^DESTRUCTIVE_PATTERNS=' "$CFG" || ! grep -q '^SCAN_EXEMPT_PATHS=' "$CFG"; then
  echo "FAIL - hooks/hooks.config.example lacks the scan settings"; exit 1
fi

# payload <tool_name> <file_path> <content>: PreToolUse JSON via json.dumps.
payload() {
  "$PY3" -c 'import json,sys; print(json.dumps({"tool_name":sys.argv[1],"tool_input":{"file_path":sys.argv[2],"content":sys.argv[3]}}, ensure_ascii=False))' "$1" "$2" "$3"
}
# payload_key <tool_name> <key> <value>: for tools that take another field.
payload_key() {
  "$PY3" -c 'import json,sys; print(json.dumps({"tool_name":sys.argv[1],"tool_input":{sys.argv[2]:sys.argv[3]}}, ensure_ascii=False))' "$1" "$2" "$3"
}

# Two bins with only the tools the hook needs: one with python3, one without.
BIN_PY="$T/bin-py"
BIN_BASE="$T/bin-base"
mkdir -p "$BIN_PY" "$BIN_BASE"
for b in cat grep sed tr head dirname; do
  ln -s "$(command -v "$b")" "$BIN_PY/$b"
  ln -s "$(command -v "$b")" "$BIN_BASE/$b"
done
ln -s "$PY3" "$BIN_PY/python3"
SCAN_PATH="$PATH"
MODE=jq
OUT=""
RC=0
run() { # run <payload> [config]
  local cfg="${2:-$CFG}"
  OUT="$(cd "$P" && printf '%s' "$1" | env PATH="$SCAN_PATH" CLAUDE_PROJECT_DIR="$P" HOOKS_CONFIG="$cfg" "${BASH:-/bin/bash}" "$HOOK" 2>/dev/null)"
  RC=$?
}
denied() { printf '%s' "$1" | grep -q '"permissionDecision":"deny"'; }
expect_deny() { # expect_deny <name> <payload> [config]
  local name="$1" cfg="${3:-$CFG}"
  run "$2" "$cfg"
  if [ "$RC" -eq 0 ] && denied "$OUT"; then
    echo "ok - $MODE/$name"
  else
    echo "FAIL - $MODE/$name (exit $RC, expected deny, got: ${OUT:-<empty>})"
    fails=$((fails+1))
  fi
}
expect_allow() { # expect_allow <name> <payload> [config]: allowed means empty stdout
  local name="$1" cfg="${3:-$CFG}"
  run "$2" "$cfg"
  if [ "$RC" -eq 0 ] && [ -z "$OUT" ]; then
    echo "ok - $MODE/$name"
  else
    echo "FAIL - $MODE/$name (exit $RC, expected no output, got: ${OUT:-<empty>})"
    fails=$((fails+1))
  fi
}

DEST="DROP TABLE users;"
PHRASE="destructive-justified($SALT):"
NL=$'\n'
CR=$'\r'
TAB=$'\t'

run_main() {
  local f="$P/src/a.sql"
  # Deny: no prefix, or a prefix with no reason on its line.
  expect_deny  no-prefix "$(payload Write "$f" "$DEST")"
  expect_deny  wrong-salt-with-reason "$(payload Write "$f" "# destructive-justified(deadbeef): reason${NL}${DEST}")"
  expect_deny  no-salt-with-reason "$(payload Write "$f" "# destructive-justified: reason${NL}${DEST}")"
  expect_deny  phrase-at-end "$(payload Write "$f" "${DEST}${NL}# ${PHRASE}")"
  expect_deny  phrase-spaces-tabs-only "$(payload Write "$f" "# ${PHRASE}   ${TAB}${TAB}${NL}${DEST}")"
  expect_deny  phrase-newline-unrelated "$(payload Write "$f" "# ${PHRASE}${NL}some unrelated notes${NL}${DEST}")"
  expect_deny  phrase-crlf-unrelated "$(payload Write "$f" "# ${PHRASE}${CR}${NL}some unrelated notes${CR}${NL}${DEST}")"
  expect_deny  phrase-spaces-newline "$(payload Write "$f" "# ${PHRASE}   ${NL}${DEST}")"
  # Allow: a reason follows the phrase on the same line.
  expect_allow reason-then-destructive "$(payload Write "$f" "# ${PHRASE} approved purge, backup verified${NL}${DEST}")"
  expect_allow reason-comment-middle "$(payload Write "$f" "SELECT 1;${NL}-- ${PHRASE} reason${NL}${DEST}")"
  expect_allow reason-crlf "$(payload Write "$f" "# ${PHRASE} reason${CR}${NL}${DEST}")"
  expect_allow reason-utf8 "$(payload Write "$f" "# ${PHRASE} причина, бекап перевірено${NL}${DEST}")"
  expect_allow empty-then-reason "$(payload Write "$f" "# ${PHRASE}${NL}${DEST}${NL}# ${PHRASE} reason${NL}")"
  expect_allow harmless-no-prefix "$(payload Write "$f" "SELECT 1;")"
  expect_allow harmless-empty-prefix "$(payload Write "$f" "SELECT 1;${NL}# ${PHRASE}")"
  expect_allow exempt-docs "$(payload Write "$P/docs/x.sh" "$DEST")"
  expect_allow exempt-memory "$(payload Write "$P/memory/x.sh" "$DEST")"
  expect_allow exempt-markdown "$(payload Write "$P/notes.md" "$DEST")"
  # The salt is a literal match, never a regex.
  expect_allow regex-salt-reason "$(payload Write "$f" "# destructive-justified(a.b*c): reason${NL}${DEST}")" "$CFG_RE"
  expect_deny  regex-salt-other-text "$(payload Write "$f" "# destructive-justified(axbbc): reason${NL}${DEST}")" "$CFG_RE"
  # Out of scope: the hook reads Write calls only.
  expect_allow edit-out-of-scope "$(payload_key Edit content "$DEST")"
  expect_allow bash-out-of-scope "$(payload_key Bash command "$DEST")"
  # The deny message names the full phrase and the same-line rule, and is JSON.
  run "$(payload Write "$f" "$DEST")"
  local msg_ok=1
  printf '%s' "$OUT" | grep -qF "$PHRASE" || msg_ok=0
  printf '%s' "$OUT" | grep -q 'on the same line' || msg_ok=0
  printf '%s' "$OUT" | "$PY3" -c 'import json,sys; d=json.load(sys.stdin); assert d["hookSpecificOutput"]["permissionDecision"]=="deny"' 2>/dev/null || msg_ok=0
  if [ "$msg_ok" -eq 1 ] && [ "$RC" -eq 0 ]; then
    echo "ok - $MODE/deny-message"
  else
    echo "FAIL - $MODE/deny-message (exit $RC, got: ${OUT:-<empty>})"
    fails=$((fails+1))
  fi
}

run_neither_raw() {
  # In raw mode the phrase is followed by JSON syntax, not by file text: a
  # backslash starts an escape such as \n and a double quote closes the string.
  local f="$P/src/a.sql"
  expect_deny  raw-phrase-then-escape "$(payload Write "$f" "${DEST}${NL}# ${PHRASE}${NL}unrelated")"
  expect_deny  raw-phrase-then-quote "$(payload Write "$f" "${DEST}${NL}# ${PHRASE}")"
  expect_allow raw-phrase-reason "$(payload Write "$f" "${DEST}${NL}# ${PHRASE} reason")"
}

for mode in jq python3 neither; do
  MODE="$mode"
  case "$mode" in
    jq)
      if ! command -v jq >/dev/null 2>&1; then
        echo "skip - jq mode (jq not installed)"; continue
      fi
      SCAN_PATH="$PATH" ;;
    python3) SCAN_PATH="$BIN_PY" ;;
    neither) SCAN_PATH="$BIN_BASE" ;;
  esac
  run_main
  if [ "$mode" = "neither" ]; then run_neither_raw; fi
done

if [ "$fails" -eq 0 ]; then echo "DESTRUCTIVE SCAN TESTS PASSED"; exit 0; fi
echo "DESTRUCTIVE SCAN TESTS FAILED: $fails"; exit 1
