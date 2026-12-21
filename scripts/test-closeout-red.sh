#!/usr/bin/env bash
# test-closeout-red.sh — cases a-q for the red-commit test-file rule in
# scripts/verify-closeout.sh and for verification-adjustment rows.
#
# Every case builds a throwaway git repo under mktemp, copies the verifier in,
# writes a closeout with a valid Review section, and runs the verifier there.
# Names and expectations match the lane brief.
set -uo pipefail

SRC="$(cd "$(dirname "$0")/.." && pwd)"
WORK=$(mktemp -d /tmp/agf-closeout-red.XXXXXX) || { echo "cannot create temp dir" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT

# A hook or a parent repo's exported state must not redirect git.
while IFS= read -r var; do
  unset "$var"
done < <(compgen -e | grep '^GIT_' || true)

export GIT_AUTHOR_NAME=closeout-red-test
export GIT_AUTHOR_EMAIL=closeout-red-test@example.com
export GIT_COMMITTER_NAME=closeout-red-test
export GIT_COMMITTER_EMAIL=closeout-red-test@example.com

PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); echo "ok - $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL - $1" >&2; }

REPO=""
OUT=""
RC=0

init_repo() { # init_repo <name>
  REPO="$WORK/$1"
  mkdir -p "$REPO/scripts" "$REPO/src" || { echo "setup: mkdir $1 failed" >&2; exit 1; }
  cp "$SRC/scripts/verify-closeout.sh" "$REPO/scripts/verify-closeout.sh" \
    || { echo "setup: copy verifier failed" >&2; exit 1; }
  ( cd "$REPO" && git init -q -b main . ) || { echo "setup: git init $1 failed" >&2; exit 1; }
}

new_repo() { # new_repo <name> — also commits the verifier as the init commit
  init_repo "$1"
  ( cd "$REPO" && git add -A && git commit -q -m init ) \
    || { echo "setup: init commit failed" >&2; exit 1; }
}

put_file() { # put_file <relative path>
  ( cd "$REPO" && mkdir -p "$(dirname "$1")" && printf 'x\n' > "$1" ) \
    || { echo "setup: write $1 failed" >&2; exit 1; }
}

commit_all() { # commit_all <message>
  ( cd "$REPO" && git add -A && git commit -q -m "$1" ) \
    || { echo "setup: commit failed: $1" >&2; exit 1; }
}

commit_files() { # commit_files <message> <path>...
  local msg="$1"
  shift
  ( cd "$REPO" && git add -- "$@" && git commit -q -m "$msg" ) \
    || { echo "setup: commit failed: $msg" >&2; exit 1; }
}

head_sha() { ( cd "$REPO" && git rev-parse HEAD ); }

write_closeout() { # write_closeout <file> <red cell> <green cell>
  local f="$1" red="$2" green="$3"
  {
    printf '# Closeout\n\n## TDD Evidence\n\n'
    printf '| Task | Red commit | Fix commit | Delta | First failing output |\n'
    printf '|---|---|---|---|---|\n'
    printf '| t | %s | %s | one file | assert |\n\n' "$red" "$green"
    printf '## Review\n\nAuthor: alice\nReviewers: 0 — test fixture\n\n'
    printf '## Deviations from plan\n\nnone\n'
  } > "$f" || { echo "setup: write $f failed" >&2; exit 1; }
}

run_verify() { # run_verify <closeout> [pattern]
  local file="$1" pattern=""
  if [[ $# -ge 2 ]]; then pattern="$2"; fi
  if [[ -n "$pattern" ]]; then
    OUT=$( cd "$REPO" && CLOSEOUT_TEST_PATTERN="$pattern" bash scripts/verify-closeout.sh "$file" 2>&1 )
  else
    OUT=$( cd "$REPO" && bash scripts/verify-closeout.sh "$file" 2>&1 )
  fi
  RC=$?
}

assert_case() { # assert_case <name> <exit> [substring]...
  local name="$1" want="$2" why=""
  shift 2
  if [[ $RC -ne $want ]]; then why="exit $RC, want $want"; fi
  while [[ $# -gt 0 ]]; do
    if ! grep -qF -- "$1" <<< "$OUT"; then
      if [[ -z "$why" ]]; then why="missing '$1'"; else why="$why; missing '$1'"; fi
    fi
    shift
  done
  if [[ -z "$why" ]]; then
    ok "$name"
  else
    bad "$name ($why)"
    printf '%s\n' "$OUT" | sed 's/^/    /' >&2
  fi
}

# a. Red adds a test file; green fixes the source.
new_repo a-tests-only
put_file tests/test_x.py
commit_all red
RED=$(head_sha)
put_file src/app.py
commit_all green
GREEN=$(head_sha)
write_closeout "$WORK/a.md" "$RED" "$GREEN"
run_verify "$WORK/a.md"
assert_case red-tests-only-passes 0 'ok: red changes only test files' 'VERIFIED:'

# b. Red adds a test file and a source file.
new_repo b-with-source
put_file tests/test_x.py
put_file src/app.py
commit_all red
RED=$(head_sha)
put_file src/other.py
commit_all green
GREEN=$(head_sha)
write_closeout "$WORK/b.md" "$RED" "$GREEN"
run_verify "$WORK/b.md"
assert_case red-with-source-fails 1 'FAIL: red' 'changes non-test files: src/app.py'

# c. Red touches source only.
new_repo c-source-only
put_file src/app.py
commit_all red
RED=$(head_sha)
put_file src/other.py
commit_all green
GREEN=$(head_sha)
write_closeout "$WORK/c.md" "$RED" "$GREEN"
run_verify "$WORK/c.md"
assert_case red-source-only-fails 1 'FAIL: red' 'changes non-test files: src/app.py'

# d. Seven non-test files: only five are named, then the count.
new_repo d-many
n=1
while [[ $n -le 7 ]]; do
  put_file "src/f$n.py"
  n=$((n + 1))
done
commit_all red
RED=$(head_sha)
put_file src/green.py
commit_all green
GREEN=$(head_sha)
write_closeout "$WORK/d.md" "$RED" "$GREEN"
run_verify "$WORK/d.md"
assert_case many-files-capped 1 \
  'changes non-test files: src/f1.py, src/f2.py, src/f3.py, src/f4.py, src/f5.py (+2 more)'

# e. The red commit is the repo's root commit and carries only a test.
init_repo e-root
put_file tests/test_x.py
commit_files red tests/test_x.py
RED=$(head_sha)
put_file src/app.py
commit_files green src/app.py
GREEN=$(head_sha)
write_closeout "$WORK/e.md" "$RED" "$GREEN"
run_verify "$WORK/e.md"
assert_case root-commit-red 0 'ok: red changes only test files' 'VERIFIED:'

# f. Red is a merge commit.
new_repo f-merge
( cd "$REPO" && git checkout -q -b feature )
put_file tests/test_feature.py
commit_all feature-test
( cd "$REPO" && git checkout -q main )
put_file src/main.py
commit_all main-source
( cd "$REPO" && git merge -q --no-ff -m merge feature ) \
  || { echo "setup: merge failed" >&2; exit 1; }
RED=$(head_sha)
put_file src/after.py
commit_all green
GREEN=$(head_sha)
write_closeout "$WORK/f.md" "$RED" "$GREEN"
run_verify "$WORK/f.md"
assert_case merge-red-fails 1 'FAIL: red' 'is a merge commit'

# g. Red is an empty commit.
new_repo g-empty
( cd "$REPO" && git commit -q --allow-empty -m red ) \
  || { echo "setup: empty commit failed" >&2; exit 1; }
RED=$(head_sha)
put_file src/app.py
commit_all green
GREEN=$(head_sha)
write_closeout "$WORK/g.md" "$RED" "$GREEN"
run_verify "$WORK/g.md"
assert_case empty-red-fails 1 'FAIL: red' 'changes no files'

# h. CLOSEOUT_TEST_PATTERN points the rule at another directory.
new_repo h-pattern-pass
put_file checks/a.sh
commit_all red
RED=$(head_sha)
put_file src/green1.py
commit_all green
GREEN=$(head_sha)
write_closeout "$WORK/h1.md" "$RED" "$GREEN"
run_verify "$WORK/h1.md" '^checks/'
h_why=""
if [[ $RC -ne 0 ]]; then h_why="checks red exit $RC, want 0"; fi
if ! grep -qF 'ok: red changes only test files' <<< "$OUT"; then
  if [[ -z "$h_why" ]]; then h_why="checks red missing ok line"
  else h_why="$h_why; checks red missing ok line"; fi
fi

new_repo h-pattern-fail
put_file tests/a.sh
commit_all red
RED=$(head_sha)
put_file src/green2.py
commit_all green
GREEN=$(head_sha)
write_closeout "$WORK/h2.md" "$RED" "$GREEN"
run_verify "$WORK/h2.md" '^checks/'
if [[ $RC -ne 1 ]]; then
  if [[ -z "$h_why" ]]; then h_why="tests red exit $RC, want 1"
  else h_why="$h_why; tests red exit $RC, want 1"; fi
fi
if ! grep -qF 'changes non-test files: tests/a.sh' <<< "$OUT"; then
  if [[ -z "$h_why" ]]; then h_why="tests red not named"
  else h_why="$h_why; tests red not named"; fi
fi
if [[ -z "$h_why" ]]; then ok custom-pattern; else bad "custom-pattern ($h_why)"; fi

# i. Every default-pattern form, one red commit each.
new_repo i-forms
i_why=""
n=0
for form in test/a.sh __tests__/a.js spec/a.rb a.test.ts a.spec.js a_test.go test_a.py testing.md latest.py; do
  n=$((n + 1))
  put_file "$form"
  commit_all "red $form"
  RED=$(head_sha)
  put_file "src/green$n.py"
  commit_all "green $form"
  GREEN=$(head_sha)
  write_closeout "$WORK/i$n.md" "$RED" "$GREEN"
  run_verify "$WORK/i$n.md"
  if [[ "$form" == testing.md || "$form" == latest.py ]]; then
    if [[ $RC -ne 1 ]]; then i_why="$i_why $form exit $RC want 1;"; fi
    if ! grep -qF "changes non-test files: $form" <<< "$OUT"; then
      i_why="$i_why $form not named;"
    fi
  else
    if [[ $RC -ne 0 ]]; then i_why="$i_why $form exit $RC want 0;"; fi
    if ! grep -qF 'ok: red changes only test files' <<< "$OUT"; then
      i_why="$i_why $form not ok;"
    fi
  fi
done
if [[ -z "$i_why" ]]; then ok default-pattern-forms; else bad "default-pattern-forms ($i_why)"; fi

# j. Verification adjustment: impl changes source, green adds only the test.
new_repo j-va
put_file src/app.py
commit_all impl
IMPL=$(head_sha)
put_file tests/test_x.py
commit_all green
GREEN=$(head_sha)
write_closeout "$WORK/j.md" "verification-adjustment impl=$IMPL" "$GREEN"
run_verify "$WORK/j.md"
assert_case va-passes 0 'note: verification adjustment — not TDD evidence' 'ok: green changes only test files'

# k. Verification adjustment whose green also changes source.
new_repo k-va-source
put_file src/app.py
commit_all impl
IMPL=$(head_sha)
put_file tests/test_x.py
put_file src/lib.py
commit_all green
GREEN=$(head_sha)
write_closeout "$WORK/k.md" "verification-adjustment impl=$IMPL" "$GREEN"
run_verify "$WORK/k.md"
assert_case va-green-with-source-fails 1 'FAIL: green' 'changes non-test files: src/lib.py'

# l. impl is reachable from HEAD but is not an ancestor of green.
new_repo l-va-order
( cd "$REPO" && git checkout -q -b side )
put_file src/side.py
commit_all impl
IMPL=$(head_sha)
( cd "$REPO" && git checkout -q main )
put_file tests/test_x.py
commit_all green
GREEN=$(head_sha)
( cd "$REPO" && git merge -q --no-ff -m merge side ) \
  || { echo "setup: merge failed" >&2; exit 1; }
write_closeout "$WORK/l.md" "verification-adjustment impl=$IMPL" "$GREEN"
run_verify "$WORK/l.md"
assert_case va-impl-not-ancestor-fails 1 'FAIL: impl is ancestor of green'

# m. The row says verification-adjustment but names no impl commit.
new_repo m-va-missing
put_file src/app.py
commit_all green
GREEN=$(head_sha)
write_closeout "$WORK/m.md" "verification-adjustment" "$GREEN"
run_verify "$WORK/m.md"
assert_case va-missing-impl-fails 1 'FAIL: verification-adjustment row has no impl=<sha>'

# n. Red and green are the same commit: still bundled, still rejected.
new_repo n-bundled
put_file tests/test_x.py
commit_all red
SHA=$(head_sha)
write_closeout "$WORK/n.md" "$SHA" "$SHA"
run_verify "$WORK/n.md"
assert_case bundled-still-fails 1 'FAIL: red == green (bundled commit is not TDD evidence)'

# o. Without CLOSEOUT_TEST_PATTERN, the project's TDD_TEST_PATTERN from
#    .claude/hooks.config (the pre-push gate's pattern) is used.
new_repo o-config
mkdir -p "$REPO/.claude" && printf "TDD_TEST_PATTERN='^checks/'\n" > "$REPO/.claude/hooks.config"
commit_all config
put_file checks/a.sh
commit_all red
RED=$(head_sha)
put_file src/app.py
commit_all green
write_closeout "$WORK/o.md" "$RED" "$(head_sha)"
run_verify "$WORK/o.md"
assert_case hooks-config-pattern 0 'ok: red changes only test files'

# p. CLOSEOUT_TEST_PATTERN wins over hooks.config.
run_verify "$WORK/o.md" '^tests/'
assert_case env-wins-over-config 1 'FAIL: red'

# q. A test file with a non-ASCII name is still a test file.
new_repo q-utf8
put_file "tests/тест_x.py"
commit_all red
RED=$(head_sha)
put_file src/app.py
commit_all green
write_closeout "$WORK/q.md" "$RED" "$(head_sha)"
run_verify "$WORK/q.md"
assert_case non-ascii-test-name 0 'ok: red changes only test files'

echo
if [[ $FAIL -eq 0 ]]; then
  echo "CLOSEOUT RED TESTS PASSED"
  exit 0
fi
echo "CLOSEOUT RED TESTS FAILED ($FAIL)"
exit 1

