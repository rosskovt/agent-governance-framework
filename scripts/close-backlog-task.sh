#!/usr/bin/env bash
# close-backlog-task.sh — close one backlog row, with evidence, in place.
#
# Sets Status=done and stamps the evidence (a merge/deploy link or a commit
# SHA) on the row, and moves it from Open to Done. It refuses rather than
# guesses: no row, an already-done row, or empty evidence all exit 1.
#
# Usage: scripts/close-backlog-task.sh <ID> <evidence> [--file PATH]
#   ID        exact row ID, e.g. B-12
#   evidence  why this is really finished: a merge/deploy link or a commit SHA
#
# Config: BACKLOG_FILE (default BACKLOG.md) from .claude/hooks.config or
#         $HOOKS_CONFIG; --file overrides. "|" in the evidence is escaped so
#         the table cell stays a single cell; whitespace is collapsed.
# Exit:   0 closed · 1 refused (reason on stderr) · 2 usage.
set -u

usage() { printf 'usage: %s <ID> <evidence> [--file PATH]\n' "$(basename "$0")" >&2; }

ID="" EVIDENCE="" FILE_ARG="" POS=0
while [ $# -gt 0 ]; do
  case "$1" in
    --file)
      [ $# -ge 2 ] || { usage; exit 2; }
      FILE_ARG="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    -*)
      printf '[close-backlog-task] unknown option: %s\n' "$1" >&2; usage; exit 2 ;;
    *)
      POS=$((POS + 1))
      case "$POS" in
        1) ID="$1" ;;
        2) EVIDENCE="$1" ;;
        *) usage; exit 2 ;;
      esac
      shift ;;
  esac
done
[ -n "$ID" ] || { usage; exit 2; }
[ -n "$EVIDENCE" ] || {
  printf '[close-backlog-task] refused: evidence is empty — give a merge/deploy link or a commit SHA\n' >&2
  exit 1
}

# --- config + target file --------------------------------------------------
ROOT="$PWD"
if T="$(git rev-parse --show-toplevel 2>/dev/null)" && [ -n "$T" ]; then ROOT="$T"; fi

CONFIG=""
for c in "${HOOKS_CONFIG:-}" "$ROOT/.claude/hooks.config" "$PWD/.claude/hooks.config"; do
  if [ -n "$c" ] && [ -f "$c" ]; then CONFIG="$c"; break; fi
done
if [ -n "$CONFIG" ]; then
  # shellcheck source=/dev/null
  . "$CONFIG" || printf '[close-backlog-task] warning: could not source %s\n' "$CONFIG" >&2
fi

FILE="${FILE_ARG:-${BACKLOG_FILE:-BACKLOG.md}}"
[ -f "$FILE" ] || {
  printf '[close-backlog-task] refused: backlog file not found: %s\n' "$FILE" >&2
  exit 1
}

# One-line, table-safe evidence.
EV="$(printf '%s' "$EVIDENCE" | tr '\n\r\t' '   ' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//; s/|/\\|/g')"
[ -n "$EV" ] || {
  printf '[close-backlog-task] refused: evidence is empty after trimming\n' >&2
  exit 1
}

# --- rewrite ---------------------------------------------------------------
# The file is buffered, checked, then reprinted: the row is dropped where it
# was and re-printed after the last Done row (or after a new Done section when
# the file has none). Nothing is written unless every check passes.
TMP="${TMPDIR:-/tmp}/close-backlog-task.$$"

CLOSE_ID="$ID" CLOSE_EVIDENCE="$EV" CLOSE_FILE="$FILE" awk '
function trim(s) { gsub(/^[[:space:]]+/, "", s); gsub(/[[:space:]]+$/, "", s); return s }
function sec_of(line,   s) {
  s = line
  sub(/^[[:space:]]*##[[:space:]]*/, "", s)
  sub(/[[:space:]]+$/, "", s)
  return tolower(s)
}
function is_done_sec(s) { return (s ~ /^done/ || s ~ /^closed/ || s ~ /^complete/) }

BEGIN { id = ENVIRON["CLOSE_ID"]; ev = ENVIRON["CLOSE_EVIDENCE"]; file = ENVIRON["CLOSE_FILE"] }

{
  lines[NR] = $0
  if ($0 ~ /^[[:space:]]*##[[:space:]]/) {
    if (is_done_sec(sec_of($0))) had_done = 1
    next
  }
  if ($0 ~ /^[[:space:]]*\|/) {
    n = split($0, f, "|")
    if (n >= 3 && trim(f[2]) == id) {
      dup++
      if (dup == 1) { target = NR; nf = n; for (k = 1; k <= n; k++) ff[k] = f[k] }
    }
  }
}

END {
  if (dup == 0) {
    printf "[close-backlog-task] refused: ID %s has no row in %s\n", id, file > "/dev/stderr"
    exit 3
  }
  if (dup > 1) {
    printf "[close-backlog-task] refused: ID %s appears %d times in %s — dedupe the rows first\n", id, dup, file > "/dev/stderr"
    exit 4
  }
  st = (nf >= 5) ? tolower(trim(ff[5])) : ""
  if (st == "done" || st == "closed") {
    printf "[close-backlog-task] refused: ID %s is already %s\n", id, st > "/dev/stderr"
    exit 5
  }
  title = (nf >= 3 && trim(ff[3]) != "") ? trim(ff[3]) : "-"
  pri   = (nf >= 4 && trim(ff[4]) != "") ? trim(ff[4]) : "-"
  owner = (nf >= 6 && trim(ff[6]) != "") ? trim(ff[6]) : "-"
  newrow = "| " id " | " title " | " pri " | done | " owner " | " ev " |"

  for (i = 1; i <= NR; i++) {
    line = lines[i]
    if (line ~ /^[[:space:]]*##[[:space:]]/) {
      if (pending) { print newrow; pending = 0 }
      print line
      sec = is_done_sec(sec_of(line)) ? "done" : "other"
      continue
    }
    if (line ~ /^[[:space:]]*\|/) {
      if (i == target) continue
      print line
      if (sec == "done") pending = 1
      continue
    }
    if (pending) { print newrow; pending = 0 }
    print line
  }
  if (pending) { print newrow; pending = 0 }

  if (!had_done) {
    print ""
    print "## Done"
    print ""
    print "| ID | Title | Pri | Status | Owner | Evidence |"
    print "|---|---|---|---|---|---|"
    print newrow
  }
}
' "$FILE" > "$TMP"

rc=$?
if [ "$rc" -ne 0 ]; then
  rm -f "$TMP"
  exit 1
fi

if ! cat "$TMP" > "$FILE"; then
  rm -f "$TMP"
  printf '[close-backlog-task] failed to write %s\n' "$FILE" >&2
  exit 1
fi
rm -f "$TMP"

printf '[close-backlog-task] closed %s — Status=done, Evidence="%s"\n' "$ID" "$EV"
printf '[close-backlog-task] row moved to Done in %s\n' "$FILE"
