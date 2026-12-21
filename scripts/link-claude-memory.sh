#!/usr/bin/env bash
# link-claude-memory.sh — point the private agent memory path at the in-repo hub.
#
# The agent writes memory to ~/.claude/projects/<encoded>/memory, outside the
# repo and invisible to every other agent. This script makes that path a
# symlink to the repo's memory hub, so the agent keeps writing where it always
# did and the writes land in the repo (see docs/concepts/04-memory.md).
#
# <encoded> = the absolute repo root with every "/" and " " replaced by "-".
#
# Usage:
#   scripts/link-claude-memory.sh [--hub <dir>] [--migrate]
#
#   --hub <dir>   hub to link to (default: MEMORY_DIR from .claude/hooks.config,
#                 else "memory" relative to the repo root); must exist
#   --migrate     required when the private path is already a real directory:
#                 copies every file the hub does not already have (never
#                 overwrites; dot-files are skipped), moves the old directory
#                 aside to <path>.pre-hub-YYYYMMDD, then creates the symlink
#
# An already-correct symlink is a no-op success. A symlink pointing elsewhere
# is replaced — it is a pointer, not data.
#
# Exit: 0 linked / already correct · 1 refused or failed · 2 usage / no hub.
set -u

warn() { printf '[link-claude-memory] %s\n' "$1" >&2; }
usage() {
  cat >&2 <<'EOF'
usage: link-claude-memory.sh [--hub <dir>] [--migrate]

  --hub <dir>   memory hub to link to (default: MEMORY_DIR from
                .claude/hooks.config, else ./memory); must exist
  --migrate     copy files from an existing private memory directory into the
                hub (never overwriting), park the old directory, then symlink
EOF
  exit 2
}

HUB_ARG=""
MIGRATE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --hub)
      [ $# -ge 2 ] || usage
      HUB_ARG="$2"; shift 2 ;;
    --migrate) MIGRATE=1; shift ;;
    -h|--help) usage ;;
    *) printf 'unknown argument: %s\n' "$1" >&2; usage ;;
  esac
done

ROOT="${CLAUDE_PROJECT_DIR:-}"
if [ -z "$ROOT" ]; then
  ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
fi
ROOT="$(cd "$ROOT" && pwd -P)"

CONFIG=""
for c in "${HOOKS_CONFIG:-}" "$ROOT/.claude/hooks.config" "$PWD/.claude/hooks.config"; do
  if [ -n "$c" ] && [ -f "$c" ]; then CONFIG="$c"; break; fi
done

cfg_memory_dir() { # read the key in a subshell so the config cannot leak in
  # shellcheck source=/dev/null
  ( set +u; . "$CONFIG" >/dev/null 2>&1 || true; printf '%s' "${MEMORY_DIR:-}" )
}

if [ -n "$HUB_ARG" ]; then
  HUB="$HUB_ARG"
else
  HUB="$(cfg_memory_dir)"
  [ -n "$HUB" ] || HUB="memory"
fi
case "$HUB" in
  /*) : ;;
  *) HUB="$ROOT/$HUB" ;;
esac
if [ ! -d "$HUB" ]; then
  printf '[link-claude-memory] error: memory hub not found: %s\n' "$HUB" >&2
  printf 'Create it (see templates/MEMORY.md.template) or pass --hub <dir>.\n' >&2
  exit 2
fi
HUB="$(cd "$HUB" && pwd -P)"

if [ -z "${HOME:-}" ]; then
  warn "HOME is unset — cannot locate the private memory path"
  exit 2
fi
encoded="$(printf '%s' "$ROOT" | tr '/ ' '--')"
PRIVATE="$HOME/.claude/projects/$encoded/memory"

printf '[link-claude-memory] hub:     %s\n' "$HUB"
printf '[link-claude-memory] private: %s\n' "$PRIVATE"

if [ -L "$PRIVATE" ]; then
  resolved="$(cd "$PRIVATE" 2>/dev/null && pwd -P || true)"
  if [ -n "$resolved" ] && [ "$resolved" = "$HUB" ]; then
    printf '[link-claude-memory] already linked — nothing to do.\n'
    exit 0
  fi
  printf '[link-claude-memory] replacing symlink (was -> %s)\n' "$(readlink "$PRIVATE" 2>/dev/null || printf '?')"
  rm "$PRIVATE" || { warn "could not remove $PRIVATE"; exit 1; }
elif [ -e "$PRIVATE" ]; then
  if [ "$MIGRATE" -ne 1 ]; then
    cat >&2 <<EOF
[link-claude-memory] REFUSED: $PRIVATE is a real directory, not a symlink.

  It may hold memory the hub does not have, so nothing was changed.
  To move it into the hub — files the hub already has are left untouched,
  the old directory is parked as <path>.pre-hub-$(date +%Y%m%d), nothing is
  deleted — re-run with --migrate:

    $0 --hub "$HUB" --migrate
EOF
    exit 1
  fi
  copied=0
  skipped=0
  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    case "$rel" in
      */.*|.*) continue ;;   # dot-files and dot-directories are tool noise
    esac
    if [ -e "$HUB/$rel" ]; then
      skipped=$((skipped+1))
      continue
    fi
    mkdir -p "$(dirname "$HUB/$rel")"
    cp -p "$PRIVATE/$rel" "$HUB/$rel" || { warn "copy failed: $rel"; exit 1; }
    copied=$((copied+1))
  done < <(cd "$PRIVATE" && find . -type f | sed 's|^\./||')
  stamp="$(date +%Y%m%d)"
  parked="$PRIVATE.pre-hub-$stamp"
  n=1
  while [ -e "$parked" ]; do
    parked="$PRIVATE.pre-hub-$stamp.$n"
    n=$((n+1))
  done
  mv "$PRIVATE" "$parked" || { warn "could not park $PRIVATE"; exit 1; }
  printf '[link-claude-memory] migrated: %d copied, %d already in hub; old directory parked at %s\n' "$copied" "$skipped" "$parked"
fi

mkdir -p "$(dirname "$PRIVATE")"
ln -s "$HUB" "$PRIVATE" || { warn "could not create symlink at $PRIVATE"; exit 1; }
resolved="$(cd "$PRIVATE" 2>/dev/null && pwd -P || true)"
if [ "$resolved" = "$HUB" ]; then
  printf '[link-claude-memory] linked: %s -> %s\n' "$PRIVATE" "$HUB"
  exit 0
fi
warn "symlink verification failed for $PRIVATE"
exit 1
