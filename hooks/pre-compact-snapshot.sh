#!/usr/bin/env bash
# pre-compact-snapshot.sh — Claude Code hook (PreCompact, matchers auto + manual).
#
# Purpose  : When a session runs past the auto-compact ceiling, Claude Code
#            replaces the conversation with a summary. Anything the summary
#            drops is gone. This hook runs just before that happens and does
#            two things:
#              1. writes a small state snapshot file next to the handoffs
#                 (time, cwd, git branch, git status --short, live context,
#                 newest handoff file and whether it is stale);
#              2. prints summary instructions on stdout — Claude Code adds
#                 them to the compaction prompt — so the summary keeps the
#                 handoff path, the snapshot path, the open task and every
#                 user decision.
#            The SessionStart(compact) partner, post-compact-resume.sh, points
#            the agent back at both files after compaction.
# Config   : HANDOFF_DIR (relative to the project root; when unset the first
#            existing of handoffs/ and docs/handoffs/, else handoffs/) and
#            HANDOFF_STALE_MINUTES (default 60) from .claude/hooks.config (or
#            $HOOKS_CONFIG). Missing config is not an error.
# Input    : hook JSON on stdin — session_id, transcript_path, cwd, trigger.
#            Missing fields degrade the snapshot; they never stop the hook.
# Output   : summary instructions on stdout (plain text).
# Snapshot : <HANDOFF_DIR>/.compact-snapshot-<session_id>.md (overwritten at
#            each compaction of that session). With no HANDOFF_DIR key and no
#            handoff dir on disk: ${TMPDIR:-/tmp}/claude-compact-snapshots/. Gitignore the pattern
#            .compact-snapshot-*.md if HANDOFF_DIR is tracked.
# Exit     : ALWAYS 0. Exit 2 from a PreCompact hook blocks compaction, and a
#            blocked auto-compaction can stall a session at a full context.
#            Nothing in this script may change that.
# Parsing  : jq -> python3 -> fields left empty (snapshot still written).
set -u
trap 'exit 0' EXIT

INPUT="$(cat 2>/dev/null || true)"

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
  fi
}

# Live context = the last transcript line (tail) that carries a usage block.
live_tokens() {
  [ -n "$1" ] && [ -r "$1" ] || return 0
  if command -v jq >/dev/null 2>&1; then
    tail -n 80 "$1" 2>/dev/null \
      | jq -r 'select(.message?.usage? != null) | ((.message.usage.input_tokens // 0) + (.message.usage.cache_read_input_tokens // 0) + (.message.usage.cache_creation_input_tokens // 0))' 2>/dev/null \
      | tail -n 1
  elif command -v python3 >/dev/null 2>&1; then
    tail -n 80 "$1" 2>/dev/null | python3 -c '
import json, sys
def num(v):
    return v if isinstance(v, (int, float)) and not isinstance(v, bool) else 0
last = ""
for line in sys.stdin:
    try:
        d = json.loads(line)
    except Exception:
        continue
    m = d.get("message") if isinstance(d, dict) else None
    u = m.get("usage") if isinstance(m, dict) else None
    if isinstance(u, dict):
        last = int(num(u.get("input_tokens")) + num(u.get("cache_read_input_tokens")) + num(u.get("cache_creation_input_tokens")))
print(last)' 2>/dev/null
  fi
}

SESSION="$(field session_id | tr -cd 'A-Za-z0-9._-')"
[ -n "$SESSION" ] || SESSION=unknown
TRANSCRIPT="$(field transcript_path)"
TRIGGER="$(field trigger)"
[ -n "$TRIGGER" ] || TRIGGER=unknown
CWD="$(field cwd)"
[ -n "$CWD" ] || CWD="$(pwd)"

ROOT="${CLAUDE_PROJECT_DIR:-$CWD}"

SCRIPT_DIR="$(cd "$(dirname "$0")" 2>/dev/null && pwd)"
for c in "${HOOKS_CONFIG:-}" "$ROOT/.claude/hooks.config" \
         "$SCRIPT_DIR/../hooks.config" "$SCRIPT_DIR/hooks.config"; do
  if [ -n "$c" ] && [ -f "$c" ]; then
    # shellcheck source=/dev/null
    . "$c" 2>/dev/null || true
    break
  fi
done

STALE_MIN="${HANDOFF_STALE_MINUTES:-60}"
case "$STALE_MIN" in ''|*[!0-9]*) STALE_MIN=60 ;; esac

if [ -n "${HANDOFF_DIR:-}" ]; then
  HDIR="${HANDOFF_DIR%/}"
else
  HDIR=handoffs
  for d in handoffs docs/handoffs; do
    if [ -d "$ROOT/$d" ]; then HDIR="$d"; break; fi
  done
fi
case "$HDIR" in /*) HPATH="$HDIR" ;; *) HPATH="$ROOT/$HDIR" ;; esac
# Snapshot dir: the handoff dir when it is configured or exists; otherwise a
# temp dir, so a project without handoffs never gets a new folder from us.
SNAPDIR="$HPATH"
if [ -z "${HANDOFF_DIR:-}" ] && [ ! -d "$HPATH" ]; then
  SNAPDIR="${TMPDIR:-/tmp}"; SNAPDIR="${SNAPDIR%/}/claude-compact-snapshots"
fi

# Newest handoff = newest *.md in the handoff dir, minus the template (the
# glob skips the dot-named snapshots).
NEWEST=""
for f in "$HPATH"/*.md; do
  [ -f "$f" ] || continue
  [ "${f##*/}" = TEMPLATE.md ] && continue
  if [ -z "$NEWEST" ] || [ "$f" -nt "$NEWEST" ]; then NEWEST="$f"; fi
done
if [ -z "$NEWEST" ]; then
  HANDOFF_LINE="none found in $HPATH"
  STALE=n/a
elif [ -n "$(find "$NEWEST" -mmin +"$STALE_MIN" 2>/dev/null)" ]; then
  HANDOFF_LINE="$NEWEST"
  STALE="yes (older than $STALE_MIN min — may be from an earlier session)"
else
  HANDOFF_LINE="$NEWEST"
  STALE="no (written in the last $STALE_MIN min)"
fi

TOKENS="$(live_tokens "$TRANSCRIPT")"
case "$TOKENS" in ''|*[!0-9]*) TOKENS=unknown ;; esac

BRANCH="$(git -C "$CWD" symbolic-ref --short HEAD 2>/dev/null \
  || git -C "$CWD" rev-parse --short HEAD 2>/dev/null \
  || echo 'not a git repo')"
STATUS="$(git -C "$CWD" status --short 2>/dev/null | head -n 50)"
[ -n "$STATUS" ] || STATUS="(clean or not a git repo)"

SNAP="$SNAPDIR/.compact-snapshot-$SESSION.md"
SNAP_NOTE="$SNAP"
if mkdir -p "$SNAPDIR" 2>/dev/null && {
  printf '# Compaction snapshot\n\n'
  printf -- '- time: %s\n' "$(date '+%Y-%m-%d %H:%M:%S %z')"
  printf -- '- trigger: %s\n' "$TRIGGER"
  printf -- '- session: %s\n' "$SESSION"
  printf -- '- live context before compaction: %s tokens\n' "$TOKENS"
  printf -- '- cwd: %s\n' "$CWD"
  printf -- '- git branch: %s\n' "$BRANCH"
  printf -- '- newest handoff: %s\n' "$HANDOFF_LINE"
  printf -- '- handoff stale: %s\n' "$STALE"
  printf '\n## git status --short\n\n```\n%s\n```\n' "$STATUS"
} > "$SNAP" 2>/dev/null; then
  :
else
  SNAP_NOTE="(could not write snapshot to $SNAP)"
fi

cat <<EOF
Compaction instructions (from pre-compact-snapshot hook). The summary MUST keep, word for word where it is a path or a decision:
1. Handoff file: $HANDOFF_LINE (stale: $STALE).
2. Snapshot file: $SNAP_NOTE
3. The open task: what the user asked for, the exact next step, and what "done" means for it.
4. Every decision and instruction the user gave in this session, and any question still waiting for the user.
5. Files changed in this session and anything not yet committed or verified.
After compaction the agent will read the handoff and the snapshot and continue the open task.
EOF
exit 0
