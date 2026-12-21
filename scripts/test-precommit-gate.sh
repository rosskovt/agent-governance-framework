#!/usr/bin/env bash
# test-precommit-gate.sh — the pre-commit source gate must see every staged
# change that touches source: a deleted source file, and both sides of a
# rename. A rename to a non-source name still deletes the old source path.
# Each case builds a throwaway repo and installs hooks/pre-commit; helpers
# come from test-secret-scan.sh, which is sourced for them only.
#
# Usage: bash scripts/test-precommit-gate.sh   (from the framework repo root)
# Exit 0 = all cases pass; 1 = a case failed.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
# shellcheck disable=SC2034  # read by the sourced file
SECRET_SCAN_HELPERS_ONLY=1
# shellcheck source=scripts/test-secret-scan.sh
. scripts/test-secret-scan.sh

# gate_config <repo>: secret scan off, only \.py files are source, the
# typecheck creates gate-marker and fails, lint off.
gate_config() {
  write_config "$1" <<'EOF'
PRECOMMIT_SECRET_SCAN='off'
PRECOMMIT_SOURCE_PATTERN='\.py$'
PRECOMMIT_TYPECHECK_CMD='touch gate-marker; exit 1'
PRECOMMIT_LINT_CMD=''
EOF
}

# add_source <repo>: a committed a.py, before any gate config exists, so the
# setup commit itself is never blocked.
add_source() {
  printf 'value = 1\n' > "$1/a.py" || exit 1
  git -C "$1" add a.py || exit 1
  if ! git -C "$1" -c commit.gpgsign=false commit -q -m 'add a.py' 2>"$WORK/add-source.log"; then
    echo "setup: add_source failed in $1" >&2
    cat "$WORK/add-source.log" >&2
    exit 1
  fi
}

# blocked_case <name> <repo>: the commit failed, HEAD did not move and the
# typecheck ran (its marker exists).
blocked_case() {
  if [ "$STATUS" -ne 0 ] && [ "$HEAD_BEFORE" = "$HEAD_AFTER" ] \
     && [ -f "$2/gate-marker" ] && contains "$OUT" 'typecheck failed'; then
    ok "$1"
  else
    bad "$1 (status=$STATUS, head $HEAD_BEFORE -> $HEAD_AFTER, marker: $([ -f "$2/gate-marker" ] && echo yes || echo no), out: $OUT)"
  fi
}

case_deleted_source_blocks() {
  new_repo delete-source
  add_source "$REPO"
  gate_config "$REPO"
  git -C "$REPO" rm -q a.py
  commit_case "$REPO"
  blocked_case delete-source-blocks "$REPO"
}

case_rename_to_source_blocks() {
  new_repo rename-to-source
  add_source "$REPO"
  gate_config "$REPO"
  git -C "$REPO" mv a.py b.py
  commit_case "$REPO"
  blocked_case rename-to-source-blocks "$REPO"
}

case_rename_to_non_source_blocks() {
  new_repo rename-to-non-source
  add_source "$REPO"
  gate_config "$REPO"
  git -C "$REPO" mv a.py notes.txt
  commit_case "$REPO"
  blocked_case rename-to-non-source-blocks "$REPO"
}

case_docs_only_passes() {
  new_repo docs-only
  gate_config "$REPO"
  printf 'readme\n' > "$REPO/README.md" || exit 1
  git -C "$REPO" add README.md || exit 1
  commit_case "$REPO"
  if [ "$STATUS" -eq 0 ] && [ "$HEAD_BEFORE" != "$HEAD_AFTER" ] && [ ! -e "$REPO/gate-marker" ]; then
    ok docs-only-passes
  else
    bad "docs-only-passes (status=$STATUS, marker: $([ -e "$REPO/gate-marker" ] && echo yes || echo no), out: $OUT)"
  fi
}

case_deleted_source_blocks
case_rename_to_source_blocks
case_rename_to_non_source_blocks
case_docs_only_passes

echo
if [ "$FAIL" -eq 0 ]; then
  echo "PRECOMMIT GATE TESTS PASSED"
  exit 0
fi
echo "$FAIL case(s) failed"
exit 1
