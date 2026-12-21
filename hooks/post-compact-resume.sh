#!/usr/bin/env bash
# post-compact-resume.sh — Claude Code hook (SessionStart, matcher compact).
#
# Purpose  : Right after an auto-compaction the agent holds only a summary.
#            This hook tells it where the full state is: the newest handoff
#            and the snapshot that pre-compact-snapshot.sh wrote, then tells
#            it to continue the open task on its own. With no handoff it says
#            so and points the agent at the snapshot, git and the summary.
# Config   : HANDOFF_DIR and HANDOFF_STALE_MINUTES — same keys, same
#            defaults and same lookup as pre-compact-snapshot.sh.
# Input    : hook JSON on stdin — session_id, cwd, source. A source other than
#            "compact" (hook wired without the matcher) => silent exit 0.
# Output   : plain text on stdout; Claude Code adds SessionStart stdout to the
#            agent's context.
# Exit     : always 0 — a context hint must never break session start.
# Parsing  : jq -> python3 -> fields left empty (generic hint still printed).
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

SOURCE="$(field source)"
if [ -n "$SOURCE" ] && [ "$SOURCE" != compact ]; then exit 0; fi

SESSION="$(field session_id | tr -cd 'A-Za-z0-9._-')"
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

NEWEST=""
for f in "$HPATH"/*.md; do
  [ -f "$f" ] || continue
  [ "${f##*/}" = TEMPLATE.md ] && continue
  if [ -z "$NEWEST" ] || [ "$f" -nt "$NEWEST" ]; then NEWEST="$f"; fi
done

SNAP=""
for d in "$SNAPDIR" "$HPATH" "${TMPDIR:-/tmp}/claude-compact-snapshots"; do
  if [ -n "$SESSION" ] && [ -f "${d%/}/.compact-snapshot-$SESSION.md" ]; then
    SNAP="${d%/}/.compact-snapshot-$SESSION.md"; break
  fi
done
if [ -z "$SNAP" ] && [ -d "$SNAPDIR" ]; then
  # Session id missing or changed: fall back to the newest snapshot.
  for f in "$SNAPDIR"/.compact-snapshot-*.md; do
    [ -f "$f" ] || continue
    if [ -z "$SNAP" ] || [ "$f" -nt "$SNAP" ]; then SNAP="$f"; fi
  done
fi

echo "Context was just compacted automatically. The summary above is partial. Restore full state before doing anything else:"
n=1
if [ -n "$NEWEST" ]; then
  if [ -n "$(find "$NEWEST" -mmin +"$STALE_MIN" 2>/dev/null)" ]; then
    echo "$n. Read the newest handoff: $NEWEST. It is older than $STALE_MIN minutes, so it may be from an earlier session: trust it only where it matches the summary and the snapshot."
  else
    echo "$n. Read the newest handoff in full: $NEWEST"
  fi
else
  echo "$n. No handoff file was found in $HPATH. Rebuild state from the snapshot, git (status, diff, log) and the summary instead."
fi
n=$((n + 1))
if [ -n "$SNAP" ]; then
  echo "$n. Read the compaction snapshot: $SNAP"
else
  echo "$n. No compaction snapshot was found; run git status and git log -5 yourself."
fi
n=$((n + 1))
echo "$n. Continue the open task from its next step, on your own, to the end. Do not ask the user to confirm the resume. Stop only for a question the user has not yet answered or an action that needs their approval."
exit 0
