#!/usr/bin/env bash
# worktree-preflight.sh — give a fresh git worktree the guardrails the main
# checkout has, and fail loudly when a worktree is missing them.
#
# Why: hooks, hooks.config, and agent settings live in gitignored paths
# (.claude/), so `git worktree add` produces a checkout with none of them —
# and every guard silently does not run there. A guard that is silently
# absent is worse than no guard: you still believe you are protected.
#
# Usage:
#   scripts/worktree-preflight.sh install <worktree-dir>
#   scripts/worktree-preflight.sh check   <worktree-dir>
#
# Paths come from WORKTREE_COPY_PATHS (space-separated, relative to the main
# checkout) in .claude/hooks.config (or $HOOKS_CONFIG). The main checkout is
# derived from `git rev-parse --git-common-dir`, so both commands work whether
# you run them from the main checkout or from the worktree.
#
#   install — copies each listed path into the worktree when it is absent
#             there. Never overwrites. Copied *.sh files are made executable.
#   check   — exit 1 if a listed path that exists in the main checkout is
#             missing in the worktree, or if any *.sh under a copied hooks
#             directory is not executable. A path absent from BOTH is a note,
#             not a failure (the project does not use it).
#
# Fail-open: missing config => warn on stderr and exit 0. No configured paths
#            means there is nothing to copy or check; governance must never
#            brick a checkout.
# Exit: 0 ok · 1 check violations or install failure · 2 usage.
set -u

warn() { printf '[worktree-preflight] %s\n' "$1" >&2; }
note() { printf '  %s %s\n' "$1" "$2"; }
usage() {
  printf 'usage: %s {install|check} <worktree-dir>\n' "$(basename "$0")" >&2
  exit 2
}

MODE="${1:-}"
TARGET="${2:-}"
[ -n "$MODE" ] && [ -n "$TARGET" ] || usage
case "$MODE" in install|check) : ;; *) usage ;; esac
[ -d "$TARGET" ] || { warn "worktree dir not found: $TARGET"; exit 2; }
TARGET="$(cd "$TARGET" && pwd -P)"

# Main checkout = parent of the shared git dir (correct from main or worktree).
COMMON="$(git rev-parse --git-common-dir 2>/dev/null)" || { warn "not a git repo — nothing to do"; exit 0; }
case "$COMMON" in
  /*) : ;;
  *) COMMON="$PWD/$COMMON" ;;
esac
MAIN="$(cd "$COMMON/.." && pwd -P)" || { warn "cannot resolve main checkout from $COMMON"; exit 1; }

CONFIG=""
for c in "${HOOKS_CONFIG:-}" "$MAIN/.claude/hooks.config" "$PWD/.claude/hooks.config"; do
  if [ -n "$c" ] && [ -f "$c" ]; then CONFIG="$c"; break; fi
done
if [ -z "$CONFIG" ]; then
  warn "no hooks.config found — nothing to install or check (fail-open)"
  exit 0
fi
# shellcheck source=/dev/null
. "$CONFIG" || { warn "failed to source $CONFIG — fail-open"; exit 0; }

PATHS="${WORKTREE_COPY_PATHS:-}"
if [ -z "$PATHS" ]; then
  warn "WORKTREE_COPY_PATHS unset in $CONFIG — nothing to install or check"
  exit 0
fi

violations=0
copied=0
skipped=0

case "$MODE" in
  install)
    # shellcheck disable=SC2086  # WORKTREE_COPY_PATHS is a space-separated list by contract
    for p in $PATHS; do
      src="$MAIN/$p"
      dst="$TARGET/$p"
      if [ ! -e "$src" ]; then
        note "skip (absent in main checkout):" "$p"
        skipped=$((skipped+1))
        continue
      fi
      if [ -e "$dst" ]; then
        note "skip (exists):" "$p"
        skipped=$((skipped+1))
        continue
      fi
      mkdir -p "$(dirname "$dst")"
      cp -R "$src" "$dst" || { warn "copy failed: $p"; exit 1; }
      if [ -d "$dst" ]; then
        find "$dst" -type f -name '*.sh' -exec chmod +x {} + 2>/dev/null || true
      elif [ "${dst##*.}" = "sh" ]; then
        chmod +x "$dst" 2>/dev/null || true
      fi
      note "copied:" "$p"
      copied=$((copied+1))
    done
    printf '[worktree-preflight] install: %d copied, %d skipped in %s\n' "$copied" "$skipped" "$TARGET"
    ;;
  check)
    # shellcheck disable=SC2086
    for p in $PATHS; do
      src="$MAIN/$p"
      dst="$TARGET/$p"
      if [ ! -e "$dst" ]; then
        if [ -e "$src" ]; then
          warn "FAIL: missing in worktree: $p"
          violations=$((violations+1))
        else
          note "note (not in the main checkout either):" "$p"
        fi
        continue
      fi
      if [ -d "$dst" ]; then
        while IFS= read -r f; do
          [ -n "$f" ] || continue
          if [ ! -x "$f" ]; then
            warn "FAIL: not executable: ${f#"$TARGET"/}"
            violations=$((violations+1))
          fi
        done < <(find "$dst" -type f -name '*.sh' 2>/dev/null || true)
      elif [ "${dst##*.}" = "sh" ] && [ ! -x "$dst" ]; then
        warn "FAIL: not executable: $p"
        violations=$((violations+1))
      fi
    done
    if [ "$violations" -gt 0 ]; then
      warn "check FAILED: $violations violation(s). Fix with: $0 install $TARGET"
      exit 1
    fi
    printf '[worktree-preflight] check OK: %s\n' "$TARGET"
    ;;
esac
exit 0
