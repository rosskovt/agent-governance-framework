#!/usr/bin/env bash
# session-handoff-nudge.sh — Claude Code hook (UserPromptSubmit + PostToolUse).
#
# Purpose  : Long sessions degrade — planning slows, decisions get forgotten,
#            and the agent grinds on instead of handing off. This hook is
#            optional and off by default: without a positive
#            HANDOFF_TOKEN_THRESHOLD it prints nothing and writes no marker.
#            When it is on, it watches one number: the live context of the
#            transcript. The first time it crosses the threshold in a session
#            it injects one instruction: finish the current work unit, write
#            a complete handoff. If work then runs on past the
#            autoCompactWindow ceiling, Claude Code compacts and
#            post-compact-resume.sh reloads that handoff (see COMPACTION.md).
#            It fires ONCE per session — a repeated nudge is noise the agent
#            learns to ignore.
# Config   : HANDOFF_TOKEN_THRESHOLD (default off: unset, empty, 0 or a
#            non-numeric value keeps the hook silent) and HANDOFF_DIR (default
#            handoffs, relative to the project root) from .claude/hooks.config
#            (or $HOOKS_CONFIG). A positive whole number turns the nudge on.
#            Missing config is not an error: the defaults are exactly what a
#            project without the key gets.
# Input    : hook JSON on stdin — transcript_path, hook_event_name, session_id.
#            Any of the three missing or unreadable => silent exit 0.
# Live ctx : the LAST transcript line carrying .message.usage:
#            input_tokens + cache_read_input_tokens + cache_creation_input_tokens.
#            Only the tail (80 lines) is read; the transcript can be large.
#            Note: this approximates the live context from the last usage block.
#            It is a reminder, not a budget meter — raising the threshold is
#            always allowed, and nothing here blocks work.
# Output   : nothing when off or below the threshold; otherwise one JSON object:
#            {"hookSpecificOutput":{"hookEventName":"<event>","additionalContext":"<message>"}}
# State    : ${TMPDIR:-/tmp}/session-handoff-nudge-<session_id> marks "already
#            nudged" for that session, and is created only when the nudge
#            fires; deleting it re-arms the nudge.
# Parsing  : jq -> python3 -> silent exit 0 (no JSON parser, no nudge).
set -u

INPUT="$(cat)"

field() {
  if command -v jq >/dev/null 2>&1; then
    printf '%s' "$INPUT" | jq -r --arg k "$1" '.[$k] // ""' 2>/dev/null
  elif command -v python3 >/dev/null 2>&1; then
    printf '%s' "$INPUT" | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
v = d.get(sys.argv[1]) if isinstance(d, dict) else None
print(v if isinstance(v, str) else "")' "$1" 2>/dev/null
  else
    exit 0
  fi
}

TRANSCRIPT="$(field transcript_path)"
EVENT="$(field hook_event_name)"
SESSION="$(field session_id)"

[ -n "$TRANSCRIPT" ] || exit 0
[ -f "$TRANSCRIPT" ] || exit 0
[ -r "$TRANSCRIPT" ] || exit 0
[ -n "$EVENT" ] || exit 0
SESSION="$(printf '%s' "$SESSION" | tr -cd 'A-Za-z0-9._-')"
[ -n "$SESSION" ] || exit 0

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CONFIG=""
for c in "${HOOKS_CONFIG:-}" "${CLAUDE_PROJECT_DIR:-}/.claude/hooks.config" \
         "$SCRIPT_DIR/../hooks.config" "$SCRIPT_DIR/hooks.config"; do
  if [ -n "$c" ] && [ -f "$c" ]; then CONFIG="$c"; break; fi
done
if [ -n "$CONFIG" ]; then
  # shellcheck source=/dev/null
  . "$CONFIG" 2>/dev/null || exit 0
fi

THRESHOLD="${HANDOFF_TOKEN_THRESHOLD:-0}"
case "$THRESHOLD" in ''|*[!0-9]*) THRESHOLD=0 ;; esac
# 10 digits or more is no real context size and can overflow the shell: off.
while [ "${THRESHOLD#0}" != "$THRESHOLD" ] && [ "${#THRESHOLD}" -gt 1 ]; do THRESHOLD="${THRESHOLD#0}"; done
[ "${#THRESHOLD}" -gt 9 ] && exit 0
# 00 and 000 are 0 (off). 10# keeps the compare decimal whatever the leading zeros.
THRESHOLD=$((10#$THRESHOLD))
[ "$THRESHOLD" -le 0 ] && exit 0
HANDOFF_DIR="${HANDOFF_DIR:-handoffs}"
HANDOFF_DIR="${HANDOFF_DIR%/}"
[ -n "$HANDOFF_DIR" ] || HANDOFF_DIR=handoffs

MARKER="${TMPDIR:-/tmp}/session-handoff-nudge-$SESSION"
[ -e "$MARKER" ] && exit 0

# Live context = the last line of the transcript tail that has a usage block.
TOKENS=""
if command -v jq >/dev/null 2>&1; then
  TOKENS="$(tail -n 80 "$TRANSCRIPT" 2>/dev/null \
    | jq -r 'select(.message?.usage? != null) | ((.message.usage.input_tokens // 0) + (.message.usage.cache_read_input_tokens // 0) + (.message.usage.cache_creation_input_tokens // 0))' 2>/dev/null \
    | tail -n 1)"
elif command -v python3 >/dev/null 2>&1; then
  TOKENS="$(tail -n 80 "$TRANSCRIPT" 2>/dev/null | python3 -c '
import json, sys

def num(v):
    return v if isinstance(v, (int, float)) and not isinstance(v, bool) else 0

last = ""
for line in sys.stdin:
    line = line.strip()
    if not line:
        continue
    try:
        d = json.loads(line)
    except Exception:
        continue
    m = d.get("message") if isinstance(d, dict) else None
    u = m.get("usage") if isinstance(m, dict) else None
    if isinstance(u, dict):
        last = int(num(u.get("input_tokens")) + num(u.get("cache_read_input_tokens")) + num(u.get("cache_creation_input_tokens")))
print(last)' 2>/dev/null)"
else
  exit 0
fi

case "$TOKENS" in ''|*[!0-9]*) exit 0 ;; esac
[ "$TOKENS" -ge "$THRESHOLD" ] || exit 0

# Claim the once-per-session marker atomically; if another hook call already
# claimed it (or TMPDIR is unwritable), stay silent.
if ! ( set -o noclobber; : > "$MARKER" ) 2>/dev/null; then
  exit 0
fi

TODAY="$(date +%Y-%m-%d)"
MSG="Context threshold crossed (~$TOKENS tokens of live context, threshold $THRESHOLD). Finish the current work unit — do not abandon it mid-task. Then write a session handoff to $HANDOFF_DIR/$TODAY.md (never overwrite an existing handoff; add a numeric suffix, e.g. -2). Make it complete — open task, next step, user decisions, files changed: if work continues past the auto-compact ceiling, Claude Code compacts the context automatically and you resume from this handoff alone. If the work finishes first, no compaction happens. Do not stop because of this notice; recommend a fresh session for large remaining work. Handoff sections and the standing rule: .claude/rules/session-handoff.md"

esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr -d '\n\r\t'; }
printf '{"hookSpecificOutput":{"hookEventName":"%s","additionalContext":"%s"}}\n' "$(esc "$EVENT")" "$(esc "$MSG")"
exit 0
