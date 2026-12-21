#!/usr/bin/env bash
# test-secret-scan.sh — regression tests for the secret scan in hooks/pre-commit.
#
# Each case builds a throwaway repo under mktemp -d, installs the working-tree
# hook with core.hooksPath, and uses fake scanners that record arguments and
# exit with a chosen code. Nothing here touches the real repository.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
HOOK="$PWD/hooks/pre-commit"

# A parent git (for example, when this script runs from a hook) may export
# GIT_* variables that redirect commands at its own repository. Drop them.
while IFS= read -r _git_var; do
  unset "$_git_var"
done <<EOF
$(env | LC_ALL=C sed -n 's/^\(GIT_[A-Za-z0-9_]*\)=.*/\1/p')
EOF
unset _git_var
unset PRECOMMIT_SECRET_SCAN PRECOMMIT_SECRET_SCAN_BIN PRECOMMIT_SOURCE_PATTERN
unset PRECOMMIT_TYPECHECK_CMD PRECOMMIT_LINT_CMD HOOKS_CONFIG

WORK="$(mktemp -d "${TMPDIR:-/tmp}/secret-scan.XXXXXX")" || { echo "cannot create temp dir" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT

PASS=0 FAIL=0

ok() { PASS=$((PASS + 1)); echo "ok - $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL - $1"; }

contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }

head_of() { git -C "$1" rev-parse HEAD 2>/dev/null; }

# new_repo <case> — a fresh repo with one seed commit and the hook installed
# after that commit, so setup itself never runs the hook. Sets REPO.
new_repo() {
  REPO="$WORK/$1"
  mkdir -p "$REPO" || { echo "setup: mkdir $1 failed" >&2; exit 1; }
  (
    cd "$REPO" || exit 1
    git init -q || exit 1
    git config user.name secret-scan-test
    git config user.email secret-scan-test@example.com
    git config commit.gpgsign false
    git config core.hooksPath .githooks
    printf 'seed\n' > seed.txt
    git add seed.txt
    git -c commit.gpgsign=false commit -q -m init || exit 1
    mkdir -p .githooks
    cp "$HOOK" .githooks/pre-commit || exit 1
    chmod +x .githooks/pre-commit
  ) || { echo "setup: repo $1 failed" >&2; exit 1; }
}

# write_scanner <path> <exit code> <argument log>
write_scanner() {
  cat > "$1" <<EOF
#!/bin/sh
printf '%s\n' "\$@" >> '$3'
exit $2
EOF
  chmod +x "$1"
}

write_config() { mkdir -p "$1/.claude" && cat > "$1/.claude/hooks.config"; } # body on stdin

stage_note() { # <repo>
  printf 'note\n' > "$1/note.txt" || exit 1
  git -C "$1" add note.txt || exit 1
}

# commit_repo <repo> [VAR=VALUE ...] — commit and capture output/status in
# OUT/STATUS. /usr/bin/env keeps a reduced PATH from hiding the test runner.
commit_repo() {
  local repo="$1"
  shift
  OUT="$( cd "$repo" || exit 1; /usr/bin/env "$@" git -c commit.gpgsign=false commit -q -m 'test change' 2>&1 )"
  STATUS=$?
}

# commit_case <repo> [VAR=VALUE ...] — commit, recording HEAD_BEFORE/HEAD_AFTER.
commit_case() {
  local repo="$1"
  shift
  HEAD_BEFORE="$(head_of "$repo")"
  commit_repo "$repo" "$@"
  HEAD_AFTER="$(head_of "$repo")"
}

case_a_finding_blocks() {
  local bin log
  new_repo a-finding-blocks
  bin="$WORK/a-scanner"
  log="$WORK/a-args"
  write_scanner "$bin" 1 "$log"
  write_config "$REPO" <<EOF
PRECOMMIT_SECRET_SCAN_BIN='$bin'
EOF
  stage_note "$REPO"
  commit_case "$REPO"
  if [ "$STATUS" -ne 0 ] && [ "$HEAD_BEFORE" = "$HEAD_AFTER" ] \
     && contains "$OUT" 'secret scan found a possible secret' \
     && contains "$OUT" '.gitleaks.toml'; then
    ok finding-blocks
  else
    bad finding-blocks
  fi
}

case_b_clean_passes() {
  local bin log
  new_repo b-clean-passes
  bin="$WORK/b-scanner"
  log="$WORK/b-args"
  write_scanner "$bin" 0 "$log"
  write_config "$REPO" <<EOF
PRECOMMIT_SECRET_SCAN_BIN='$bin'
EOF
  stage_note "$REPO"
  commit_case "$REPO"
  if [ "$STATUS" -eq 0 ] && [ "$HEAD_BEFORE" != "$HEAD_AFTER" ] && [ -f "$log" ]; then
    ok clean-passes
  else
    bad clean-passes
  fi
}

case_c_missing_warns() {
  local minpath skipped
  new_repo c-missing-warns
  minpath="$WORK/c-path"
  mkdir -p "$minpath"
  ln -s "$(command -v bash)" "$minpath/bash"
  ln -s "$(command -v git)" "$minpath/git"
  stage_note "$REPO"
  commit_case "$REPO" "PATH=$minpath"
  skipped="$(printf '%s\n' "$OUT" | grep -Fc 'secret scan skipped: gitleaks not found (install it, or set PRECOMMIT_SECRET_SCAN=off)')"
  if [ "$STATUS" -eq 0 ] && [ "$HEAD_BEFORE" != "$HEAD_AFTER" ] && [ "$skipped" -eq 1 ]; then
    ok missing-warns
  else
    bad missing-warns
  fi
}

case_d_off_skips() {
  local bin log
  new_repo d-off-skips
  bin="$WORK/d-scanner"
  log="$WORK/d-args"
  write_scanner "$bin" 1 "$log"
  write_config "$REPO" <<EOF
PRECOMMIT_SECRET_SCAN='off'
PRECOMMIT_SECRET_SCAN_BIN='$bin'
EOF
  stage_note "$REPO"
  commit_case "$REPO"
  if [ "$STATUS" -eq 0 ] && [ "$HEAD_BEFORE" != "$HEAD_AFTER" ] && [ ! -e "$log" ]; then
    ok off-skips
  else
    bad off-skips
  fi
}

case_e_no_config_still_scans() {
  local bin log
  new_repo e-no-config-still-scans
  bin="$WORK/e-scanner"
  log="$WORK/e-args"
  write_scanner "$bin" 1 "$log"
  stage_note "$REPO"
  commit_case "$REPO" "PRECOMMIT_SECRET_SCAN_BIN=$bin"
  if [ "$STATUS" -ne 0 ] && [ "$HEAD_BEFORE" = "$HEAD_AFTER" ] && [ -f "$log" ] \
     && contains "$OUT" '.gitleaks.toml'; then
    ok no-config-still-scans
  else
    bad no-config-still-scans
  fi
}

case_f_no_pattern_still_scans() {
  local bin log
  new_repo f-no-pattern-still-scans
  bin="$WORK/f-scanner"
  log="$WORK/f-args"
  write_scanner "$bin" 0 "$log"
  write_config "$REPO" <<EOF
PRECOMMIT_SECRET_SCAN_BIN='$bin'
EOF
  stage_note "$REPO"
  commit_case "$REPO"
  if [ "$STATUS" -eq 0 ] && [ "$HEAD_BEFORE" != "$HEAD_AFTER" ] && [ -f "$log" ]; then
    ok no-pattern-still-scans
  else
    bad no-pattern-still-scans
  fi
}

case_g_docs_only_scanned() {
  local bin log
  new_repo g-docs-only-scanned
  bin="$WORK/g-scanner"
  log="$WORK/g-args"
  write_scanner "$bin" 0 "$log"
  write_config "$REPO" <<EOF
PRECOMMIT_SECRET_SCAN_BIN='$bin'
PRECOMMIT_SOURCE_PATTERN='\.ts$'
PRECOMMIT_TYPECHECK_CMD='exit 9'
EOF
  printf 'docs\n' > "$REPO/notes.md"
  git -C "$REPO" add notes.md
  commit_case "$REPO"
  if [ "$STATUS" -eq 0 ] && [ "$HEAD_BEFORE" != "$HEAD_AFTER" ] && [ -f "$log" ]; then
    ok docs-only-scanned
  else
    bad docs-only-scanned
  fi
}

case_h_config_file_passed() {
  local bin log root config_arg with_ok no_ok
  new_repo h-config-file-passed
  bin="$WORK/h-scanner"
  log="$WORK/h-args"
  write_scanner "$bin" 0 "$log"
  write_config "$REPO" <<EOF
PRECOMMIT_SECRET_SCAN_BIN='$bin'
EOF
  printf '# test config\n' > "$REPO/.gitleaks.toml"
  stage_note "$REPO"
  commit_case "$REPO"
  root="$(git -C "$REPO" rev-parse --show-toplevel)"
  config_arg="$(sed -n '/^--config$/{n;p;}' "$log" 2>/dev/null)"
  if [ "$STATUS" -eq 0 ] && [ "$config_arg" = "$root/.gitleaks.toml" ]; then
    with_ok=1
  else
    with_ok=0
  fi

  new_repo h-config-absent
  bin="$WORK/h2-scanner"
  log="$WORK/h2-args"
  write_scanner "$bin" 0 "$log"
  write_config "$REPO" <<EOF
PRECOMMIT_SECRET_SCAN_BIN='$bin'
EOF
  stage_note "$REPO"
  commit_case "$REPO"
  if [ "$STATUS" -eq 0 ] && [ -f "$log" ] && ! grep -Fqx -- '--config' "$log"; then
    no_ok=1
  else
    no_ok=0
  fi

  if [ "$with_ok" -eq 1 ] && [ "$no_ok" -eq 1 ]; then
    ok config-file-passed
  else
    bad config-file-passed
  fi
}

case_i_bin_wins() {
  local pathdir bin_a log_a bin_b log_b
  new_repo i-bin-wins
  pathdir="$WORK/i-path"
  mkdir -p "$pathdir"
  bin_a="$WORK/i-scanner-a"
  log_a="$WORK/i-args-a"
  bin_b="$pathdir/gitleaks"
  log_b="$WORK/i-args-b"
  write_scanner "$bin_a" 0 "$log_a"
  write_scanner "$bin_b" 0 "$log_b"
  stage_note "$REPO"
  commit_case "$REPO" "PATH=$pathdir:$PATH" "PRECOMMIT_SECRET_SCAN_BIN=$bin_a"
  if [ "$STATUS" -eq 0 ] && [ "$HEAD_BEFORE" != "$HEAD_AFTER" ] && [ -f "$log_a" ] && [ ! -e "$log_b" ]; then
    ok bin-wins
  else
    bad bin-wins
  fi
}

case_j_bin_not_executable() {
  local bin
  new_repo j-bin-not-executable
  bin="$WORK/j-scanner"
  printf '#!/bin/sh\nexit 0\n' > "$bin"
  chmod 644 "$bin"
  write_config "$REPO" <<EOF
PRECOMMIT_SECRET_SCAN_BIN='$bin'
EOF
  stage_note "$REPO"
  commit_case "$REPO"
  if [ "$STATUS" -eq 0 ] && [ "$HEAD_BEFORE" != "$HEAD_AFTER" ] \
     && contains "$OUT" 'not executable'; then
    ok bin-not-executable
  else
    bad bin-not-executable
  fi
}

case_k_unknown_value() {
  local bin log warned
  new_repo k-unknown-value
  bin="$WORK/k-scanner"
  log="$WORK/k-args"
  write_scanner "$bin" 0 "$log"
  write_config "$REPO" <<EOF
PRECOMMIT_SECRET_SCAN='maybe'
PRECOMMIT_SECRET_SCAN_BIN='$bin'
EOF
  stage_note "$REPO"
  commit_case "$REPO"
  warned="$(printf '%s\n' "$OUT" | grep -Fc "unknown PRECOMMIT_SECRET_SCAN value 'maybe'")"
  if [ "$STATUS" -eq 0 ] && [ "$HEAD_BEFORE" != "$HEAD_AFTER" ] && [ -f "$log" ] && [ "$warned" -eq 1 ]; then
    ok unknown-value
  else
    bad unknown-value
  fi
}

case_l_gate_unchanged() {
  local bin log
  new_repo l-gate-unchanged
  bin="$WORK/l-scanner"
  log="$WORK/l-args"
  write_scanner "$bin" 0 "$log"
  write_config "$REPO" <<EOF
PRECOMMIT_SECRET_SCAN_BIN='$bin'
PRECOMMIT_SOURCE_PATTERN='\.ts$'
PRECOMMIT_TYPECHECK_CMD='false'
EOF
  mkdir -p "$REPO/src"
  printf 'const n = 1;\n' > "$REPO/src/app.ts"
  git -C "$REPO" add src/app.ts
  commit_case "$REPO"
  if [ "$STATUS" -ne 0 ] && [ "$HEAD_BEFORE" = "$HEAD_AFTER" ] && [ -f "$log" ] \
     && contains "$OUT" 'typecheck failed — commit blocked. Fix the errors above (do not bypass with --no-verify).'; then
    ok gate-unchanged
  else
    bad gate-unchanged
  fi
}

# test-secret-scan-real.sh sources this file for its helpers only.
[ "${SECRET_SCAN_HELPERS_ONLY:-0}" = 1 ] && return 0

case_a_finding_blocks
case_b_clean_passes
case_c_missing_warns
case_d_off_skips
case_e_no_config_still_scans
case_f_no_pattern_still_scans
case_g_docs_only_scanned
case_h_config_file_passed
case_i_bin_wins
case_j_bin_not_executable
case_k_unknown_value
case_l_gate_unchanged

echo
if [ "$FAIL" -eq 0 ]; then
  echo "SECRET SCAN TESTS PASSED"
  exit 0
fi
echo "$FAIL case(s) failed"
exit 1
