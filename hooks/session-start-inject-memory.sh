#!/usr/bin/env bash
# session-start-inject-memory.sh — Claude Code SessionStart hook.
#
# Purpose  : Inject a small set of discipline memory files into session
#            context at start, so hard-won rules fire as active reminders
#            instead of waiting to be looked up.
# Config   : MEMORY_DIR, INJECT_FILES sourced from .claude/hooks.config
#            (see hooks.config.example). Lookup order: $HOOKS_CONFIG ->
#            $CLAUDE_PROJECT_DIR/.claude/hooks.config -> ../hooks.config
#            relative to this script -> alongside this script.
# Signal   : everything printed to stdout becomes injected context; exit 0.
# Fail-open: missing config => warn on stderr, exit 0. Missing memory dir or
#            missing files => silent exit 0 (nothing to inject is not an
#            error). Never blocks session start.
set -u

warn() { printf '[session-start-inject-memory] %s\n' "$1" >&2; }

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CONFIG=""
for c in "${HOOKS_CONFIG:-}" "${CLAUDE_PROJECT_DIR:-}/.claude/hooks.config" \
         "$SCRIPT_DIR/../hooks.config" "$SCRIPT_DIR/hooks.config"; do
  if [ -n "$c" ] && [ -f "$c" ]; then CONFIG="$c"; break; fi
done
if [ -z "$CONFIG" ]; then
  warn "hooks.config not found — nothing injected"
  exit 0
fi
# shellcheck source=/dev/null
. "$CONFIG" || { warn "failed to source $CONFIG — nothing injected"; exit 0; }

MEMORY_DIR="${MEMORY_DIR:-}"
[ -n "$MEMORY_DIR" ] || exit 0
# Relative MEMORY_DIR resolves against the project root (or cwd as fallback).
case "$MEMORY_DIR" in
  /*) : ;;
  *) MEMORY_DIR="${CLAUDE_PROJECT_DIR:-$PWD}/$MEMORY_DIR" ;;
esac
[ -d "$MEMORY_DIR" ] || exit 0
[ -n "${INJECT_FILES:-}" ] || exit 0

emitted=0
# shellcheck disable=SC2086  # INJECT_FILES is a space-separated list by contract
for filename in $INJECT_FILES; do
  filepath="$MEMORY_DIR/$filename"
  [ -f "$filepath" ] || continue
  if [ "$emitted" -eq 0 ]; then
    printf 'Project behavioral memory (auto-loaded by SessionStart hook).\n'
    printf 'These are ACTIVE discipline rules to apply in this session, not passive lookups:\n\n'
    emitted=1
  fi
  printf '=== %s ===\n' "$filename"
  cat "$filepath"
  printf '\n\n'
done

exit 0
