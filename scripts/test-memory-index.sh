#!/usr/bin/env bash
# test-memory-index.sh — tests for scripts/check-memory-index.sh --staged and
# --ci, the pre-commit memory/instruction step, and the governance CI example.
#
# Every case builds a throwaway git repo. HOME points at a temp dir for the
# private-symlink cases. Run from the framework repo root:
#   bash scripts/test-memory-index.sh
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
CHECK="$ROOT/scripts/check-memory-index.sh"
PRECOMMIT="$ROOT/hooks/pre-commit"
CI_TPL="$ROOT/templates/github/governance-checks.yml.template"
T="$(mktemp -d "${TMPDIR:-/tmp}/agf-memory-index.XXXXXX")"
trap 'rm -rf "$T"' EXIT
fails=0
ok() { echo "ok - $1"; }
bad() { echo "FAIL - $1 ($2)"; fails=$((fails+1)); }

REPO=""
OUT=""
STATUS=0

# new_repo <name> [hub-dir]: fixture repo with a valid hub and two identical
# instruction files, all committed.
new_repo() {
  local name="$1" hub="${2:-memory}"
  REPO="$T/$name"
  mkdir -p "$REPO/$hub"
  cd "$REPO" || exit 1
  git init -q
  git config user.email "test@example.com"
  git config user.name "Test"
  git config commit.gpgsign false
  printf '# Memory Index\n\n## Rules\n\n- [Test rule](feedback_rule.md) — a test rule\n' > "$hub/MEMORY.md"
  cat > "$hub/feedback_rule.md" <<'EOF'
---
name: test-rule
description: A test rule for the checker
metadata:
  type: feedback
---

# Test rule

Keep this rule.
EOF
  printf '# Instructions\n\nBe careful.\n' > CLAUDE.md
  cp CLAUDE.md AGENTS.md
  git add "$hub/MEMORY.md" "$hub/feedback_rule.md" CLAUDE.md AGENTS.md
  git commit -qm "init"
}

check() { ( cd "$REPO" && env -u CLAUDE_PROJECT_DIR -u HOOKS_CONFIG bash "$CHECK" "$@" ); }

run() { OUT="$("$@" 2>&1)"; STATUS=$?; }

expect_status() { # <want> <name>
  if [ "$STATUS" -eq "$1" ]; then
    ok "$2"
  else
    bad "$2" "want exit $1, got $STATUS: $(printf '%s' "$OUT" | tail -3 | tr '\n' ' ')"
  fi
}

expect_commit_pass() { # <name>
  if [ "$STATUS" -eq 0 ]; then
    ok "$1"
  else
    bad "$1" "commit blocked: $(printf '%s' "$OUT" | tail -3 | tr '\n' ' ')"
  fi
}

expect_commit_blocked() { # <name>
  if [ "$STATUS" -ne 0 ]; then
    ok "$1"
  else
    bad "$1" "commit passed but should be blocked"
  fi
}

# 1. Staged drift in CLAUDE.md, working tree clean: --staged fails, plain passes.
new_repo c1
printf '\nStaged drift.\n' >> CLAUDE.md
git add CLAUDE.md
cp AGENTS.md CLAUDE.md
run check --staged --instruction-sync
expect_status 1 "staged sees instruction drift that a plain run cannot"
run check --instruction-sync
expect_status 0 "plain run follows the working tree, which matches again"

# 2. Unstaged drift in AGENTS.md only: --staged passes, plain fails.
new_repo c2
printf '\nUnstaged drift.\n' >> AGENTS.md
run check --staged --instruction-sync
expect_status 0 "staged ignores unstaged instruction drift"
run check --instruction-sync
expect_status 1 "plain run sees unstaged instruction drift"

# 3. Broken frontmatter staged, fixed on disk: --staged fails, plain passes.
new_repo c3
cat > memory/feedback_rule.md <<'EOF'
---
name: broken-rule
description: broken frontmatter
---

# Broken
EOF
git add memory/feedback_rule.md
cat > memory/feedback_rule.md <<'EOF'
---
name: test-rule
description: A test rule for the checker
metadata:
  type: feedback
---

# Test rule

Keep this rule.
EOF
run check --staged
expect_status 1 "staged reads broken frontmatter from the index"
run check
expect_status 0 "plain run reads the fixed working-tree file"

# 4. File removed from the index, still on disk: --staged fails, plain passes.
new_repo c4
git rm --cached -q memory/feedback_rule.md
run check --staged
expect_status 1 "staged sees an index-listed memory file deleted from the index"
run check
expect_status 0 "plain run still sees the file on disk"

# 5. Hub directory with a space: --staged exports and validates it.
new_repo c5 "mem dir"
run check --hub "mem dir" --staged
expect_status 0 "staged accepts a hub path with a space"
cat > "mem dir/feedback_rule.md" <<'EOF'
---
name: test-rule
description: A test rule for the checker
---

# No type
EOF
git add "mem dir/feedback_rule.md"
run check --hub "mem dir" --staged
expect_status 1 "staged validates content under a hub path with a space"

# 6. Machine-local symlink check: a real directory fails; --ci skips it.
new_repo c6
HOME6="$T/home6"
encoded="$(printf '%s' "$(cd "$REPO" && pwd -P)" | tr '/ ' '--')"
mkdir -p "$HOME6/.claude/projects/$encoded/memory"
OUT="$( cd "$REPO" && env -u CLAUDE_PROJECT_DIR -u HOOKS_CONFIG HOME="$HOME6" bash "$CHECK" --claude-symlink 2>&1 )"
STATUS=$?
expect_status 1 "symlink check fails on a real private directory"
OUT="$( cd "$REPO" && env -u CLAUDE_PROJECT_DIR -u HOOKS_CONFIG HOME="$HOME6" bash "$CHECK" --claude-symlink --ci 2>&1 )"
STATUS=$?
expect_status 0 "--ci skips the machine-local symlink check"
case "$OUT" in
  *"skip: --claude-symlink is machine-local (--ci)"*) ok "--ci prints the skip line" ;;
  *) bad "--ci prints the skip line" "output: $OUT" ;;
esac

# 7. pre-commit runs the check on staged content, with and without config.
new_repo c7
mkdir -p .githooks scripts .claude
cp "$PRECOMMIT" .githooks/pre-commit
cp "$CHECK" scripts/check-memory-index.sh
chmod +x .githooks/pre-commit scripts/check-memory-index.sh
git config core.hooksPath .githooks
printf "PRECOMMIT_SECRET_SCAN='off'\n" > .claude/hooks.config

printf '\nDrift one file.\n' >> CLAUDE.md
git add CLAUDE.md
OUT="$(git commit -m "drift one file" 2>&1)"; STATUS=$?
expect_commit_blocked "pre-commit blocks instruction drift staged in one file"
git reset -q --hard HEAD

printf '\nSame change.\n' >> CLAUDE.md
cp CLAUDE.md AGENTS.md
git add CLAUDE.md AGENTS.md
OUT="$(git commit -m "same change" 2>&1)"; STATUS=$?
expect_commit_pass "pre-commit passes when both staged instruction files match"
git reset -q --hard HEAD

printf "PRECOMMIT_SECRET_SCAN='off'\nPRECOMMIT_MEMORY_CHECK='off'\n" > .claude/hooks.config
printf '\nDrift with the check off.\n' >> CLAUDE.md
git add CLAUDE.md
OUT="$(git commit -m "memory check off" 2>&1)"; STATUS=$?
expect_commit_pass "PRECOMMIT_MEMORY_CHECK=off lets the drift commit through"
git reset -q --hard HEAD

printf "PRECOMMIT_SECRET_SCAN='off'\n" > .claude/hooks.config
printf '\nUnstaged drift.\n' >> AGENTS.md
mkdir -p src
printf 'x\n' > src/x.txt
git add src/x.txt
OUT="$(git commit -m "src only" 2>&1)"; STATUS=$?
expect_commit_pass "pre-commit skips the check when only unrelated paths are staged"
git reset -q --hard HEAD

rm -f .claude/hooks.config
printf '\nDrift without config.\n' >> CLAUDE.md
git add CLAUDE.md
OUT="$(git commit -m "drift without config" 2>&1)"; STATUS=$?
expect_commit_blocked "pre-commit checks even when no hooks.config exists"
git reset -q --hard HEAD

rm -f scripts/check-memory-index.sh
printf '\nDrift without the checker.\n' >> CLAUDE.md
git add CLAUDE.md
OUT="$(git commit -m "drift without checker" 2>&1)"; STATUS=$?
expect_commit_pass "pre-commit fails open when the checker is not installed"

# 8. The CI example runs the checker in --ci mode from a non-comment line.
if [ -f "$CI_TPL" ] &&
   grep -v '^[[:space:]]*#' "$CI_TPL" | grep -Fq 'check-memory-index.sh --ci --instruction-sync'; then
  ok "CI template runs check-memory-index.sh --ci --instruction-sync"
else
  bad "CI template runs check-memory-index.sh --ci --instruction-sync" "template missing or line not found"
fi

# 9. A MEMORY.md link to a file outside the hub counts when the INDEX has it.
new_repo c9
mkdir -p docs
printf '# ADR\n' > docs/adr.md
printf -- '- [ADR](../docs/adr.md) — a decision\n' >> memory/MEMORY.md
git add -A
run check --staged --instruction-sync
expect_status 0 "staged accepts a link outside the hub whose target is in the index"
git rm -q --cached docs/adr.md
run check --staged --instruction-sync
expect_status 1 "staged fails when that target is only on disk, not in the index"

# 10. --staged compares index bytes: an eol filter on checkout does not count.
new_repo c10
printf 'CLAUDE.md text eol=crlf\n' > .gitattributes
git add .gitattributes
run check --staged --instruction-sync
expect_status 0 "staged compares index blobs, not eol-converted copies"

# 11. A hub file that is a symlink to a file outside the hub: --staged checks
# the target's index content, like a plain run checks it on disk.
new_repo c11
mkdir -p docs
printf 'no frontmatter\n' > docs/x.md
ln -s ../docs/x.md memory/feedback_x.md
printf -- '- [X](feedback_x.md) — linked\n' >> memory/MEMORY.md
git add -A
run check --staged
expect_status 1 "staged checks the frontmatter of a symlinked hub file"
run check
expect_status 1 "plain run checks it too"
git rm -q --cached docs/x.md
run check --staged
expect_status 1 "staged fails a symlinked hub file whose target is not in the index"

echo
if [ "$fails" -eq 0 ]; then
  echo "all memory-index tests passed"
  exit 0
fi
echo "$fails memory-index test(s) failed"
exit 1
