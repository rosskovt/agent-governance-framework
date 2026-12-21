#!/usr/bin/env bash
# test-enforcement-claims.sh — fixture-repo cases for
# scripts/check-enforcement-claims.sh.
#
# The fixture has a pre-commit that runs scripts/good.sh, a pre-push that only
# names scripts/comment-only.sh in a comment, scripts/echo-only.sh inside an
# echo and scripts/warn-only.sh inside a warn message, a session hook listed
# in hooks/settings.snippet.json, and one CI template that runs
# scripts/ci-only.sh. Claim lines in docs/x.md cover each verdict: a file that
# is run, a hook itself, a file that is not run, a missing file, and text that
# names no file. CHANGELOG.md and an untracked doc are ignored; templates are
# scanned. A clean fixture must exit 0, and verify-framework.sh on the real
# repo must pass (or report only the known pending instruction-sync claims).
set -uo pipefail

SRC="$(cd "$(dirname "$0")/.." && pwd)"
CHECK="$SRC/scripts/check-enforcement-claims.sh"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/agf-enforcement-claims.XXXXXX") || {
  echo "cannot create temp dir" >&2
  exit 1
}
trap 'rm -rf "$WORK"' EXIT

# A parent repo's hooks or exported state must not redirect git.
while IFS= read -r var; do
  unset "$var"
done < <(compgen -e | grep '^GIT_' || true)

export GIT_AUTHOR_NAME=enforcement-claims-test
export GIT_AUTHOR_EMAIL=enforcement-claims-test@example.com
export GIT_COMMITTER_NAME=enforcement-claims-test
export GIT_COMMITTER_EMAIL=enforcement-claims-test@example.com

PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); echo "ok - $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL - $1" >&2; }

REPO=""
OUT=""
RC=0

make_repo() { # make_repo — a fresh fixture repo under $WORK
  REPO="$WORK/repo"
  mkdir -p "$REPO/hooks" "$REPO/docs" "$REPO/scripts" "$REPO/templates/github" || return 1
  printf '"$ROOT/scripts/good.sh" --staged\n' >"$REPO/hooks/pre-commit" || return 1
  {
    printf '# runs scripts/comment-only.sh\n'
    printf 'echo "run scripts/echo-only.sh"\n'
    printf 'warn "scripts/warn-only.sh failed"\n'
    printf '  warn "scripts/indent-warn.sh failed"\n'
    printf '\techo "run scripts/indent-echo.sh"\n'
  } >"$REPO/hooks/pre-push" || return 1
  printf '#!/usr/bin/env bash\nexit 0\n' >"$REPO/hooks/session-x.sh" || return 1
  # A hook file that settings.snippet.json does not wire runs nothing.
  printf 'bash "$ROOT/scripts/dead.sh"\n' >"$REPO/hooks/unwired.sh" || return 1
  printf '{"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"$CLAUDE_PROJECT_DIR/.claude/hooks/session-x.sh"}]}]}}\n' \
    >"$REPO/hooks/settings.snippet.json" || return 1
  for s in good ci-only comment-only echo-only warn-only indent-warn indent-echo dead od; do
    printf '#!/usr/bin/env bash\nexit 0\n' >"$REPO/scripts/$s.sh" || return 1
  done
  {
    printf 'jobs:\n'
    printf '  check:\n'
    printf '    steps:\n'
    printf '      - run: bash scripts/ci-only.sh --ci\n'
  } >"$REPO/templates/github/ci.yml.template" || return 1
  {
    printf '# claims\n'
    printf '%s\n' 'enforced by `scripts/good.sh`'
    printf '%s\n' 'Enforce it mechanically with `scripts/ci-only.sh --ci`'
    printf '%s\n' 'ENFORCED BY [the gate](../scripts/good.sh)'
    printf '%s\n' 'enforced by `hooks/pre-commit`'
    printf '%s\n' 'enforced by `hooks/session-x.sh`'
    printf '%s\n' 'enforced by `scripts/missing.sh`'
    printf '%s\n' 'enforced by `scripts/comment-only.sh`'
    printf '%s\n' 'enforced by `scripts/echo-only.sh`'
    printf '%s\n' 'enforced by `scripts/warn-only.sh`'
    printf '%s\n' 'enforced by `scripts/indent-warn.sh`'
    printf '%s\n' 'enforced by `scripts/indent-echo.sh`'
    printf '%s\n' 'enforced by `scripts/dead.sh`'
    printf '%s\n' 'enforced by `scripts/od.sh`'
    printf '%s\n' 'enforced by the reviewer'
    printf '%s\n' 'auth is enforced in `src/auth.ts`'
  } >"$REPO/docs/x.md" || return 1
  printf '%s\n' 'enforced by `scripts/missing.sh`' >"$REPO/templates/y.md.template" || return 1
  printf '%s\n' 'enforced by `scripts/missing.sh`' >"$REPO/CHANGELOG.md" || return 1
  # Claims from the repo root and through ../ links resolve to the hook itself.
  printf '%s\n' 'enforced by `hooks/pre-commit`' >"$REPO/README.md" || return 1
  printf '%s\n' 'enforced by [the hook](../hooks/pre-commit)' >"$REPO/docs/ok2.md" || return 1
  ( cd "$REPO" && git init -q -b main . && git add -A ) || return 1
  # Untracked on purpose: only tracked files are scanned.
  printf '%s\n' 'enforced by `scripts/missing.sh`' >"$REPO/docs/untracked.md" || return 1
}

line_no() { # line_no <file> <exact line> — prints the first matching line
  grep -n -F -x -- "$2" "$1" | head -n1 | cut -d: -f1
}

expect_no_fail() { # <label> <file> <line>
  local label=$1 file=$2 num=$3
  if grep -qF -- "FAIL $file:$num:" <<<"$OUT"; then
    bad "$label (unexpected FAIL $file:$num)"
  else
    ok "$label"
  fi
}

expect_fail() { # <label> <file> <line> <reason prefix>
  local label=$1 file=$2 num=$3 needle=$4
  if printf '%s\n' "$OUT" | grep -F -- "FAIL $file:$num: $needle" >/dev/null 2>&1; then
    ok "$label"
  else
    bad "$label (missing: FAIL $file:$num: $needle)"
  fi
}

make_repo || { echo "setup: cannot build the fixture repo" >&2; exit 1; }

OUT=$( cd "$REPO" && bash "$CHECK" 2>&1 )
RC=$?

if [ "$RC" -eq 1 ]; then ok "exit 1 when a claim fails"; else bad "exit 1 when a claim fails (got $RC)"; fi
if grep -qxF -- '17 claim(s) checked, 10 failed' <<<"$OUT"; then
  ok "17 claims checked, 10 failed"
else
  bad "summary should be: 17 claim(s) checked, 10 failed"
fi

good=$(line_no "$REPO/docs/x.md" 'enforced by `scripts/good.sh`')
ci=$(line_no "$REPO/docs/x.md" 'Enforce it mechanically with `scripts/ci-only.sh --ci`')
link=$(line_no "$REPO/docs/x.md" 'ENFORCED BY [the gate](../scripts/good.sh)')
hook=$(line_no "$REPO/docs/x.md" 'enforced by `hooks/pre-commit`')
sess=$(line_no "$REPO/docs/x.md" 'enforced by `hooks/session-x.sh`')
missing=$(line_no "$REPO/docs/x.md" 'enforced by `scripts/missing.sh`')
comment=$(line_no "$REPO/docs/x.md" 'enforced by `scripts/comment-only.sh`')
echo_only=$(line_no "$REPO/docs/x.md" 'enforced by `scripts/echo-only.sh`')
warn_only=$(line_no "$REPO/docs/x.md" 'enforced by `scripts/warn-only.sh`')
indent_warn=$(line_no "$REPO/docs/x.md" 'enforced by `scripts/indent-warn.sh`')
indent_echo=$(line_no "$REPO/docs/x.md" 'enforced by `scripts/indent-echo.sh`')
dead=$(line_no "$REPO/docs/x.md" 'enforced by `scripts/dead.sh`')
od=$(line_no "$REPO/docs/x.md" 'enforced by `scripts/od.sh`')
reviewer=$(line_no "$REPO/docs/x.md" 'enforced by the reviewer')
auth=$(line_no "$REPO/docs/x.md" 'auth is enforced in `src/auth.ts`')
tmpl=$(line_no "$REPO/templates/y.md.template" 'enforced by `scripts/missing.sh`')

expect_no_fail "a file a hook runs is ok" docs/x.md "$good"
expect_no_fail "Enforce it mechanical with a CI script is ok" docs/x.md "$ci"
expect_no_fail "a markdown link target is a file token" docs/x.md "$link"
expect_no_fail "a git hook itself is ok" docs/x.md "$hook"
expect_no_fail "a hook listed in settings.snippet.json is ok" docs/x.md "$sess"
expect_fail "a missing file fails" docs/x.md "$missing" 'names a file that does not exist: scripts/missing.sh'
expect_fail "a file named only in a comment is not run" docs/x.md "$comment" 'scripts/comment-only.sh is not run by any shipped hook or CI example'
expect_fail "a file named only in an echo is not run" docs/x.md "$echo_only" 'scripts/echo-only.sh is not run by any shipped hook or CI example'
expect_fail "a file named only in a warn message is not run" docs/x.md "$warn_only" 'scripts/warn-only.sh is not run by any shipped hook or CI example'
expect_fail "an indented warn message is not run" docs/x.md "$indent_warn" 'scripts/indent-warn.sh is not run by any shipped hook or CI example'
expect_fail "a tab-indented echo is not run" docs/x.md "$indent_echo" 'scripts/indent-echo.sh is not run by any shipped hook or CI example'
expect_fail "a hook file not wired in settings.snippet.json runs nothing" docs/x.md "$dead" 'scripts/dead.sh is not run by any shipped hook or CI example'
expect_fail "a name inside a longer file name is not a match" docs/x.md "$od" 'scripts/od.sh is not run by any shipped hook or CI example'
expect_no_fail "a root-level doc naming a hook is ok" README.md 1
expect_no_fail "a ../ link to a hook is ok" docs/ok2.md 1
expect_fail "text that names no file fails" docs/x.md "$reviewer" 'names no file'
if [ -n "$auth" ] && ! grep -qF -- "FAIL docs/x.md:$auth:" <<<"$OUT"; then
  ok "enforced in <file> is not a claim"
else
  bad "enforced in <file> must not be a claim"
fi
expect_fail "templates are scanned" templates/y.md.template "$tmpl" 'names a file that does not exist: scripts/missing.sh'
if grep -qF -- 'FAIL CHANGELOG.md:' <<<"$OUT"; then
  bad "CHANGELOG.md must be ignored"
else
  ok "CHANGELOG.md is ignored"
fi
if grep -qF -- 'untracked.md' <<<"$OUT"; then
  bad "untracked docs must be ignored"
else
  ok "untracked docs are ignored"
fi

# Removing the failing claims must make the checker exit 0.
{
  printf '# claims\n'
  printf '%s\n' 'enforced by `scripts/good.sh`'
  printf '%s\n' 'Enforce it mechanically with `scripts/ci-only.sh --ci`'
  printf '%s\n' 'ENFORCED BY [the gate](../scripts/good.sh)'
  printf '%s\n' 'enforced by `hooks/pre-commit`'
  printf '%s\n' 'enforced by `hooks/session-x.sh`'
  printf '%s\n' 'auth is enforced in `src/auth.ts`'
} >"$REPO/docs/x.md"
printf 'not a claim\n' >"$REPO/templates/y.md.template"
( cd "$REPO" && git add -- docs/x.md templates/y.md.template ) ||
  { echo "setup: cannot restage the clean fixture" >&2; exit 1; }
OUT=$( cd "$REPO" && bash "$CHECK" 2>&1 )
RC=$?
if [ "$RC" -eq 0 ] && grep -qxF -- '7 claim(s) checked, 0 failed' <<<"$OUT"; then
  ok "exit 0 when the failing claims are removed"
else
  bad "exit 0 when the failing claims are removed (got $RC)"
fi

# Outside a git repo, and with bad usage, the checker exits 2.
mkdir -p "$WORK/plain-dir"
RC=0
( cd "$WORK/plain-dir" && bash "$CHECK" >/dev/null 2>&1 ) || RC=$?
if [ "$RC" -eq 2 ]; then ok "exit 2 outside a git repo"; else bad "exit 2 outside a git repo (got $RC)"; fi
RC=0
bash "$CHECK" "$WORK/plain-dir" >/dev/null 2>&1 || RC=$?
if [ "$RC" -eq 2 ]; then ok "exit 2 when the root is not a repo"; else bad "exit 2 when the root is not a repo (got $RC)"; fi
RC=0
bash "$CHECK" "$REPO" extra >/dev/null 2>&1 || RC=$?
if [ "$RC" -eq 2 ]; then ok "exit 2 on usage"; else bad "exit 2 on usage (got $RC)"; fi

# verify-framework.sh runs the checker on the real repo and must pass.
WF=$( cd "$SRC" && bash scripts/verify-framework.sh 2>&1 )
if grep -qxF -- '== 7. enforcement claims ==' <<<"$WF"; then
  ok "verify-framework runs the enforcement-claims section"
else
  bad "verify-framework does not run the enforcement-claims section"
fi
if grep -qxF -- 'FRAMEWORK VERIFIED' <<<"$WF"; then
  ok "verify-framework on the real repo prints FRAMEWORK VERIFIED"
else
  bad "verify-framework on the real repo failed"
  printf '%s\n' "$WF" | tail -15 >&2
fi

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
