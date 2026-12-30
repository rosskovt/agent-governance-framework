#!/usr/bin/env bash
# pre-write-destructive-scan.sh — Claude Code PreToolUse hook (matcher: Write).
#
# Purpose  : Block Write tool calls whose content matches destructive patterns
#            (mass deletes, force pushes, table drops, apply flags) unless the
#            content carries the per-project bypass phrase with a reason on
#            the same line.
# Config   : DESTRUCTIVE_PATTERNS, BYPASS_SALT, SCAN_EXEMPT_PATHS
#            Never echo a legacy backup path into recovery instructions.
#            sourced from .claude/hooks.config (see hooks.config.example).
#            Config lookup order: $HOOKS_CONFIG env override ->
#            $CLAUDE_PROJECT_DIR/.claude/hooks.config -> ../hooks.config
#            relative to this script -> hooks.config next to this script.
#            SCAN_EXEMPT_PATHS is matched against the path from the project
#            root ("/docs/a.sql"). A parent folder of the project never counts,
#            and a file outside the project is never exempt.
# Signal   : no output lets the Write go to Claude Code's normal permission
#            check; a PreToolUse "deny" (hookSpecificOutput) stops it. Exit 0
#            either way. Never print an "approve"/"allow": that skips the
#            user's permission prompt (ADR-0013).
# Fail-open: missing config, unset patterns, or unparseable stdin => warn on
#            stderr and allow (no output). Governance must never brick a project.
# Parsing  : jq -> python3 -> grep heuristics. In heuristic mode the content
#            check scans the raw JSON payload, so it may over-match (block a
#            safe write) but never under-match (miss a destructive one).
set -u

approve() { exit 0; }  # no output: Claude Code's own permission check decides
warn()    { printf '[pre-write-destructive-scan] %s\n' "$1" >&2; }

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CONFIG=""
for c in "${HOOKS_CONFIG:-}" "${CLAUDE_PROJECT_DIR:-}/.claude/hooks.config" \
         "$SCRIPT_DIR/../hooks.config" "$SCRIPT_DIR/hooks.config"; do
  if [ -n "$c" ] && [ -f "$c" ]; then CONFIG="$c"; break; fi
done
if [ -z "$CONFIG" ]; then
  warn "hooks.config not found — failing open (no scan performed)"
  approve
fi
# shellcheck source=/dev/null
. "$CONFIG" || { warn "failed to source $CONFIG — failing open"; approve; }

INPUT="$(cat)"

# RAW_MODE is 1 when neither jq nor python3 exists: field() then returns the
# raw JSON payload, and the bypass check must cut that raw string (justified).
if command -v jq >/dev/null 2>&1 || command -v python3 >/dev/null 2>&1; then
  RAW_MODE=0
else
  RAW_MODE=1
fi

# field <tool_name|cwd|file_path|content> — extract from the hook's stdin JSON.
field() {
  if command -v jq >/dev/null 2>&1; then
    case "$1" in
      tool_name) printf '%s' "$INPUT" | jq -r '.tool_name // .toolName // ""' 2>/dev/null ;;
      cwd) printf '%s' "$INPUT" | jq -r '.cwd // ""' 2>/dev/null ;;
      *) printf '%s' "$INPUT" | jq -r --arg k "$1" '(.tool_input // .toolInput // {})[$k] // ""' 2>/dev/null ;;
    esac
  elif command -v python3 >/dev/null 2>&1; then
    printf '%s' "$INPUT" | python3 -c '
import json, sys
k = sys.argv[1]
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
if k == "tool_name":
    print(d.get("tool_name") or d.get("toolName") or "")
elif k == "cwd":
    print(d.get("cwd") or "")
else:
    ti = d.get("tool_input") or d.get("toolInput") or {}
    print(ti.get(k) or "")' "$1" 2>/dev/null
  else
    # Degraded heuristic mode: no jq, no python3.
    case "$1" in
      content) printf '%s' "$INPUT" ;;  # scan raw payload — over-matches, never under-matches
      *) printf '%s' "$INPUT" \
           | grep -oE "\"$1\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | head -n1 \
           | sed 's/^[^:]*:[[:space:]]*"//; s/"$//' ;;
    esac
  fi
}

[ "$(field tool_name)" = "Write" ] || approve
FILEPATH="$(field file_path)"
CONTENT="$(field content)"

# real_path <absolute path>: set REAL to it with links, "." and ".." resolved.
# The file and its folders may not exist yet. Returns 1 when a link cannot be
# read or loops. Shell only: realpath is missing on some systems.
real_path() {
  local rest="$1" part link hops=0
  REAL=""
  while [ -n "$rest" ]; do
    part="${rest%%/*}"
    case "$rest" in */*) rest="${rest#*/}" ;; *) rest="" ;; esac
    case "$part" in ''|.) continue ;; ..) REAL="${REAL%/*}"; continue ;; esac
    if [ -L "$REAL/$part" ] && [ -d "$REAL/$part" ]; then
      REAL="$(cd -P "$REAL/$part" 2>/dev/null && pwd -P)" && [ -n "$REAL" ] || return 1
      REAL="${REAL%/}"
    elif [ -L "$REAL/$part" ]; then
      hops=$((hops+1)); [ "$hops" -le 40 ] || return 1
      link="$(readlink "$REAL/$part" 2>/dev/null)" && [ -n "$link" ] || return 1
      case "$link" in /*) REAL="" ;; esac
      rest="$link/$rest"
    else
      REAL="$REAL/$part"
    fi
  done
}

# project_path: set SHOWN to FILEPATH from the project root ("/docs/a.sql").
# Returns 1 when the file is outside the project or its place is not certain.
# Root: $CLAUDE_PROJECT_DIR, else the project this script is installed in,
# else the call's own folder.
project_path() {
  local cwd root path="$FILEPATH"
  cwd="$(field cwd)"
  root="${CLAUDE_PROJECT_DIR:-}"
  if [ ! -d "$root" ]; then
    case "$SCRIPT_DIR" in */.claude/hooks) root="${SCRIPT_DIR%/.claude/hooks}" ;; *) root="${cwd:-$PWD}" ;; esac
  fi
  case "$root" in /*) ;; *) return 1 ;; esac
  # Without a JSON parser an escaped character in the path is not decoded.
  if [ "$RAW_MODE" = 1 ]; then case "$path$cwd" in *\\*) return 1 ;; esac; fi
  case "$path" in
    ''|'~'*) return 1 ;;
    /*) ;;
    *) case "${cwd:=$root}" in /*) path="$cwd/$path" ;; *) return 1 ;; esac ;;
  esac
  real_path "$root" || return 1
  root="$REAL"
  real_path "$path" || return 1
  case "$REAL" in "$root"/*) SHOWN="${REAL#"$root"}" ;; *) return 1 ;; esac
}

# Exempt paths (docs/memory/runbooks legitimately QUOTE destructive commands).
if [ -n "${SCAN_EXEMPT_PATHS:-}" ] && project_path \
   && printf '%s' "$SHOWN" | grep -qE "$SCAN_EXEMPT_PATHS"; then
  approve
fi

[ -n "${DESTRUCTIVE_PATTERNS:-}" ] || { warn "DESTRUCTIVE_PATTERNS unset — failing open"; approve; }
printf '%s' "$CONTENT" | grep -qiE "$DESTRUCTIVE_PATTERNS" || approve

# Bypass: literal per-project phrase plus a reason on the same line.
BYPASS_PHRASE="destructive-justified(${BYPASS_SALT:-}):"
# justified: true when at least one line holds the phrase followed by a
# reason. It requires one non-whitespace character after the phrase on that
# line and never judges the reason text. In raw mode a double quote or a
# backslash right after the phrase ends the JSON string or starts an escape
# (such as \n), so cut there first; otherwise an empty reason would read as
# the escaped text and pass.
justified() {
  printf '%s\n' "$CONTENT" | LC_ALL=C tr '\r' '\n' \
    | LC_ALL=C grep -F -- "$BYPASS_PHRASE" \
    | ( while IFS= read -r line; do
          rest="$line"
          # In raw mode the whole payload is one line, so check every
          # phrase on it: an empty one must not hide a later reason.
          while [ "${rest#*"$BYPASS_PHRASE"}" != "$rest" ]; do
            rest="${rest#*"$BYPASS_PHRASE"}"
            reason="$rest"
            if [ "$RAW_MODE" = 1 ]; then
              reason="${reason%%\"*}"
              reason="${reason%%\\*}"
            fi
            case "$reason" in *[![:space:]]*) exit 0 ;; esac
          done
        done; exit 1 )
}
if justified; then approve; fi

# Block. The bypass prefix is printed on purpose: the protection is friction
# plus an audit trail (the reason string), not secrecy — see README.
# Quotes, backslashes and every control character go (a CRLF line matched).
esc() { printf '%s' "$1" | tr -d '"\\' | tr '\n\t' '  ' | tr -d '[:cntrl:]'; }
# The match is shown as ASCII only: a pattern can stop inside a multi-byte
# letter (C locale), and a cut letter makes the JSON invalid.
MATCH="$(printf '%s' "$CONTENT" | grep -ioE "$DESTRUCTIVE_PATTERNS" | head -n1 | LC_ALL=C tr -d '\200-\377')"
printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"DESTRUCTIVE OPERATION DETECTED in Write content: matched [%s]. Before this file lands you MUST document: (1) affected rows/paths with a count BEFORE and an explicit expected count; (2) a dump of original values in protected private storage outside this worktree (use AGF_PRIVATE_BACKUP_DIR or a private per-project directory), written BEFORE any apply step, with a sanitized receipt in docs/reports/ and the recovery path named; (3) at least one non-destructive alternative considered (flag/tag instead of delete, additive column instead of mass-NULL). To proceed, include the exact phrase %s <one-line reason> in the Write content and retry — the phrase is checked verbatim, and a non-empty reason must follow it on the same line: that reason is the audit artifact."}}\n' \
  "$(esc "$MATCH")" "$(esc "$BYPASS_PHRASE")"
exit 0
