#!/usr/bin/env bash
# next-backlog-id.sh — print the next collision-free ID for the shared backlog.
#
# Why: agents run in parallel from different checkouts. Two of them once minted
# the same row ID on the same day from stale branches, and the collision only
# surfaced at merge time. This script never guesses: it reads every copy of the
# backlog it can reach — the remote default branch, the working copy, and every
# local branch tip — then prints max+1.
#
# Usage: scripts/next-backlog-id.sh [--file PATH] [--prefix B-]
#   --file PATH    backlog file (default: BACKLOG_FILE, else BACKLOG.md)
#   --prefix PRE   row-ID prefix (default: BACKLOG_ID_PREFIX, else B-)
#
# Config: .claude/hooks.config (or $HOOKS_CONFIG) — keys BACKLOG_FILE,
#         BACKLOG_ID_PREFIX. A missing config is not an error: the built-in
#         defaults are used and a warning says so.
# Output: one line — the next ID (e.g. B-12). Warnings go to stderr.
# Exit:   0 ok · 2 usage.
set -u

warn() { printf '[next-backlog-id] %s\n' "$1" >&2; }
usage() { printf 'usage: %s [--file PATH] [--prefix PRE]\n' "$(basename "$0")" >&2; }

FILE_ARG="" PREFIX_ARG=""
while [ $# -gt 0 ]; do
  case "$1" in
    --file)
      [ $# -ge 2 ] || { usage; exit 2; }
      FILE_ARG="$2"; shift 2 ;;
    --prefix)
      [ $# -ge 2 ] || { usage; exit 2; }
      PREFIX_ARG="$2"; PREFIX_SET=1; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) warn "unknown argument: $1"; usage; exit 2 ;;
  esac
done

# --- repo + config ---------------------------------------------------------
GIT=0
ROOT="$PWD"
if T="$(git rev-parse --show-toplevel 2>/dev/null)" && [ -n "$T" ]; then
  GIT=1; ROOT="$T"
fi

CONFIG=""
for c in "${HOOKS_CONFIG:-}" "$ROOT/.claude/hooks.config" "$PWD/.claude/hooks.config"; do
  if [ -n "$c" ] && [ -f "$c" ]; then CONFIG="$c"; break; fi
done
if [ -n "$CONFIG" ]; then
  # shellcheck source=/dev/null
  . "$CONFIG" || warn "failed to source $CONFIG — using built-in defaults"
else
  warn "no hooks.config found — using built-in defaults (BACKLOG.md, prefix B-)"
fi

FILE="${FILE_ARG:-${BACKLOG_FILE:-BACKLOG.md}}"
PREFIX="${PREFIX_ARG:-${BACKLOG_ID_PREFIX:-B-}}"
if [ "${PREFIX_SET:-0}" -eq 1 ] && [ -z "$PREFIX_ARG" ]; then
  warn "empty --prefix — refusing to guess an ID"; exit 2
fi
case "$PREFIX" in
  ''|*[[:space:]]*) warn "ID prefix is empty or contains whitespace — refusing to guess an ID"; exit 2 ;;
esac

# --- id extraction ---------------------------------------------------------
# max_id_in_text: read text on stdin, print the highest <prefix><number>.
# index() keeps the prefix literal — no regex escaping to get wrong.
max_id_in_text() {
  awk -v p="$PREFIX" '
    {
      line = $0
      pos = 1
      while ((i = index(substr(line, pos), p)) > 0) {
        start = pos + i + length(p) - 1
        n = ""
        while (start <= length(line) && substr(line, start, 1) ~ /[0-9]/) {
          n = n substr(line, start, 1)
          start++
        }
        if (n != "") { v = n + 0; if (v > max) max = v; have = 1 }
        pos = pos + i + length(p) - 1
      }
    }
    END { if (have) printf "%d\n", max }
  '
}

MAX=0
bump() { # bump <candidate or empty>
  case "$1" in
    ''|*[!0-9]*) return 0 ;;
  esac
  if [ "$1" -gt "$MAX" ]; then MAX="$1"; fi
  return 0
}

scanned=0

# 1. Remote default branch copy: origin/HEAD, then origin/main, origin/master.
if [ "$GIT" -eq 1 ]; then
  ABS="$FILE"
  case "$ABS" in /*) : ;; *) ABS="$PWD/$FILE" ;; esac
  REL="$FILE"
  case "$ABS" in "$ROOT"/*) REL="${ABS#"$ROOT"/}" ;; esac

  if ! GIT_TERMINAL_PROMPT=0 git -C "$ROOT" fetch --quiet 2>/dev/null; then
    warn "git fetch failed (offline, no remote, or no credentials) — scanning local refs only; IDs that exist only on the remote may be missed"
  fi

  REFS=""
  for ref in origin/HEAD origin/main origin/master; do
    if git -C "$ROOT" rev-parse --verify --quiet "$ref^{commit}" >/dev/null 2>&1; then
      REFS="$REFS$ref
"
    fi
  done
  # every local branch tip (work that exists but has not merged yet)
  while IFS= read -r b; do
    [ -n "$b" ] && REFS="$REFS$b
"
  done < <(git -C "$ROOT" for-each-ref --format='%(refname:short)' refs/heads 2>/dev/null)

  while IFS= read -r ref; do
    [ -n "$ref" ] || continue
    text="$(git -C "$ROOT" show "$ref:$REL" 2>/dev/null || true)"
    [ -n "$text" ] || continue
    bump "$(printf '%s\n' "$text" | max_id_in_text)"
    scanned=$((scanned + 1))
  done <<REFS
$REFS
REFS
fi

# 2. The working copy.
ABS="$FILE"
case "$ABS" in /*) : ;; *) ABS="$PWD/$FILE" ;; esac
if [ -f "$ABS" ]; then
  bump "$(max_id_in_text < "$ABS")"
  scanned=$((scanned + 1))
fi

if [ "$scanned" -eq 0 ]; then
  warn "no copy of $FILE found (remote, working tree, or branch tip) — starting at the first ID"
fi

printf '%s%s\n' "$PREFIX" "$((MAX + 1))"
