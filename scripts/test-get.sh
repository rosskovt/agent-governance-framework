#!/usr/bin/env bash
# test-get.sh — cold-install test for get.sh (the one-command Beginner install).
#
# Builds throwaway projects in a temp folder and runs get.sh in each, from this
# checkout (AGF_SOURCE), piped through "bash" the way users run it. Checks:
# empty repo, Node, Python, Go, an existing CLAUDE.md/GEMINI.md, a re-run that
# changes nothing, --dry-run, the preflight refusals (symlinks, a file named
# docs), rollback after a failed install, and detached HEAD.
#
# usage: scripts/test-get.sh [bash-binary ...]   (default: bash on PATH, plus
#        /bin/bash when it differs, so macOS bash 3.2 is covered)
# Exit 0 = all passed.
set -uo pipefail
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/agf-test-get.XXXXXX"); trap 'rm -rf "$WORK"' EXIT
fails=0
pass() { echo "  ok: $1"; }
fail() { echo "  FAIL: $1"; fails=$((fails+1)); }
expect_grep() { grep -qF -- "$2" "$1" && pass "$1 has '$2'" || fail "$1 lacks '$2'"; }
count_tbd() { local n; n=$(grep -o 'TBD' "$1" 2>/dev/null | wc -l | tr -d ' ') || true; printf '%s' "${n:-0}"; }
no_dangling() { # no_dangling <file>: every repo path and root .md name must exist
  local f="$1" tok bad=0
  if [[ ! -f "$f" ]]; then fail "$f missing (cannot check its paths)"; return 1; fi
  if grep -qF 'none yet/' "$f" || grep -qF 'none yet.md' "$f" \
     || grep -qE '(^|[^0-9])0 rows' "$f"; then
    fail "$f has a dangling placeholder value (none yet/... or 0 rows)"
    bad=1
  fi
  for tok in $(sed -E 's#https?://[^[:space:])>]+##g' "$f" \
      | grep -oE '(docs|scripts|memory|\.claude|\.githooks)/[A-Za-z0-9._/-]*' \
      | sed 's/\.*$//' | sort -u); do
    [[ -e "$tok" ]] || { fail "$f points at a missing path: $tok"; bad=1; }
  done
  for tok in $(sed -E 's#https?://[^[:space:])>]+##g' "$f" \
      | grep -oE '([^A-Za-z0-9_/.-]|^)[A-Z_]+\.md' | sed -E 's/^[^A-Z_]//' | sort -u); do
    case "$tok" in CLAUDE.md|AGENTS.md|GEMINI.md) continue ;; esac
    [[ -e "$tok" ]] || { fail "$f points at a missing file: $tok"; bad=1; }
  done
  [[ $bad -eq 0 ]] && pass "$f has no dangling paths"
  return "$bad"
}

BASHES=("$@")
if [[ ${#BASHES[@]} -eq 0 ]]; then
  BASHES=("$(command -v bash)")
  [[ -x /bin/bash && "$(command -v bash)" != /bin/bash ]] && BASHES+=(/bin/bash)
fi

newrepo() { # newrepo <name> -> creates and cds into a fresh git repo
  mkdir -p "$WORK/$1" && cd "$WORK/$1" && git init -q -b main . \
    && git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m init
}
run_get() { # run_get <bash> [args...] -> output in $OUT, exit in $RC
  local b="$1"; shift
  OUT=$(AGF_SOURCE="$SRC" "$b" -s -- "$@" < "$SRC/get.sh" 2>&1); RC=$?
}
no_braces() { ! grep -q '{{' "$1" && pass "$1 fully filled" || fail "$1 still has {{"; }
next_item() { printf '%s\n' "$1" | grep -A1 '^Next:$' | sed -n '2p'; }

for B in "${BASHES[@]}"; do
  echo "== $B ($("$B" -c 'echo $BASH_VERSION')) =="
  tag=${B//\//_}

  echo "-- empty repo"
  newrepo "empty&x-${B//\//_}"; run_get "$B"
  [[ $RC -eq 0 ]] && pass "exit 0" || { fail "exit $RC"; echo "$OUT"; }
  grep -q 'STATIC INSTALL VERIFIED' <<<"$OUT" && grep -q 'RUNTIME NOT TESTED' <<<"$OUT" \
    && pass "verified statically; runtime is labelled untested" || fail "verification scope missing"
  for f in CLAUDE.md AGENTS.md SPRINT_STATE.md STATUS.md BACKLOG.md docs/adr/TEMPLATE.md docs/reports/README.md; do
    [[ -f $f ]] && pass "$f added" || fail "$f missing"; done
  no_braces CLAUDE.md; no_braces AGENTS.md; no_braces SPRINT_STATE.md
  expect_grep CLAUDE.md "# empty&x-"
  cmp -s CLAUDE.md AGENTS.md && pass "CLAUDE.md and AGENTS.md byte-identical" || fail "instruction files differ"
  [[ -z "$(git log --oneline -n 5 | sed 1d)" ]] && pass "nothing committed" || fail "a commit was made"
  [[ $(next_item "$OUT") == "  1. "* ]] && pass "Next list starts at 1" || fail "Next starts: $(next_item "$OUT")"
  want=$(( $(count_tbd CLAUDE.md) + $(count_tbd SPRINT_STATE.md) ))
  got=$(printf '%s\n' "$OUT" | sed -n 's/.*(\([0-9][0-9]*\) left).*/\1/p' | head -1)
  [[ -n "$got" && "$got" == "$want" ]] && pass "TBD count is occurrences ($got)" \
    || fail "TBD count shows '$got', expected '$want'"
  fill_prompt=$(next_item "$OUT")
  [[ "$fill_prompt" == *'Fill every TBD in the files marked added from what is true in this repo.'* \
     && "$fill_prompt" == *'if one fails, say so on that same line instead of passes'* ]] \
    && pass "Next prompt keeps the TBD fill and records a failing command" \
    || fail "Next prompt missing the TBD fill or the failing-command rule"
  for f in CLAUDE.md AGENTS.md SPRINT_STATE.md BACKLOG.md STATUS.md; do no_dangling "$f"; done
  cp CLAUDE.md "$WORK/dangle-${tag}.md"
  printf '\nSee `docs/does-not-exist.md`.\n' >> "$WORK/dangle-${tag}.md"
  if ( no_dangling "$WORK/dangle-${tag}.md" ) >/dev/null 2>&1; then
    fail "no_dangling did not catch a missing path"
  else pass "no_dangling catches a missing path"; fi
  if ( no_dangling "$WORK/absent-${tag}.md" ) >/dev/null 2>&1; then
    fail "no_dangling did not catch a missing file"
  else pass "no_dangling catches a missing file"; fi

  echo "-- re-run changes nothing"
  before=$(find . -path ./.git -prune -o -type f -print | sort | xargs cksum)
  run_get "$B"; after=$(find . -path ./.git -prune -o -type f -print | sort | xargs cksum)
  [[ $RC -eq 0 ]] && pass "re-run exit 0" || { fail "re-run exit $RC"; echo "$OUT"; }
  [[ "$before" == "$after" ]] && pass "no file changed" || fail "re-run changed files"
  grep -q 'kept:' <<<"$OUT" && pass "reports kept files" || fail "no kept lines"
  [[ $(next_item "$OUT") == "  1. "* ]] && pass "Next still starts at 1 with nothing to fill" \
    || fail "Next starts: $(next_item "$OUT")"

  echo "-- node project (pnpm, vitest, next, prisma, typecheck script)"
  newrepo "node-${B//\//_}"
  cat > package.json <<'EOF'
{
  "name": "acme-web",
  "scripts": { "test": "vitest run", "lint": "eslint .", "build": "next build", "typecheck": "tsc --noEmit" },
  "dependencies": { "next": "15.0.0", "react": "19.0.0", "@prisma/client": "6.0.0", "prisma": "6.0.0" },
  "devDependencies": { "vitest": "2.0.0", "@playwright/test": "1.50.0" }
}
EOF
  : > pnpm-lock.yaml; : > .env; mkdir -p .claude
  run_get "$B"
  [[ $RC -eq 0 ]] && pass "exit 0" || { fail "exit $RC"; echo "$OUT"; }
  [[ -f CLAUDE.md && ! -f AGENTS.md ]] && pass ".claude/ -> CLAUDE.md only" || fail "agent pick wrong"
  for s in "# acme-web Agent Standards" "pnpm run test" "pnpm run lint" "pnpm run build" \
           "pnpm run typecheck" \
           "Stack: next. Database: prisma. Test runner: vitest. End-to-end tests: @playwright/test." \
           '`.env`'; do
    expect_grep CLAUDE.md "$s"; done
  no_braces CLAUDE.md; no_braces SPRINT_STATE.md

  echo "-- python project (Makefile test target wins)"
  newrepo "py-${B//\//_}"
  printf '[project]\nname = "acme-api"\ndependencies = ["fastapi", "sqlalchemy"]\n[tool.ruff]\n[dependency-groups]\ndev = ["pytest", "mypy"]\n' > pyproject.toml
  printf 'test:\n\tpytest -q\n' > Makefile; mkdir -p .codex
  run_get "$B"
  [[ -f AGENTS.md && ! -f CLAUDE.md ]] && pass ".codex/ -> AGENTS.md only" || fail "agent pick wrong"
  for s in "# acme-api Agent Standards" "make test" "ruff check ." "mypy ." \
           "Stack: fastapi. Database: sqlalchemy. Test runner: pytest. End-to-end tests: none yet."; do
    expect_grep AGENTS.md "$s"; done
  no_braces AGENTS.md

  echo "-- go project, --agent both"
  newrepo "go-${B//\//_}"; printf 'module example.com/acme/svc\n\ngo 1.23\n' > go.mod
  run_get "$B" --agent both
  expect_grep CLAUDE.md "# svc Agent Standards"; expect_grep AGENTS.md "go test ./..."

  echo "-- existing CLAUDE.md is never touched"
  newrepo "own-${B//\//_}"; printf '# My rules\nBe careful.\n' > CLAUDE.md
  sum=$(cksum CLAUDE.md); run_get "$B"
  [[ "$(cksum CLAUDE.md)" == "$sum" ]] && pass "CLAUDE.md unchanged" || fail "CLAUDE.md changed"
  [[ ! -f AGENTS.md ]] && pass "no AGENTS.md added" || fail "AGENTS.md added"
  [[ $RC -ne 0 ]] && grep -q 'Add this line to it' <<<"$OUT" \
    && pass "tells user the one line to add (exit $RC)" || fail "missing add-line hint (exit $RC)"
  # With that line added nothing fails, but the user's own rules stay uninspected.
  printf 'Read SPRINT_STATE.md first, every session.\n' >> CLAUDE.md
  sum=$(cksum CLAUDE.md); run_get "$B"
  [[ $RC -ne 0 ]] && grep -q 'check:    INSTALL VERIFICATION HAS UNVERIFIED ITEMS' <<<"$OUT" \
    && ! grep -q 'VERIFICATION FAILED' <<<"$OUT" \
    && pass "own rules are reported unverified, not failed" || fail "own rules got the wrong verdict (exit $RC)"
  [[ "$(cksum CLAUDE.md)" == "$sum" ]] && pass "CLAUDE.md still unchanged" || fail "CLAUDE.md changed on re-run"

  echo "-- user template syntax is not read as an AGF placeholder"
  newrepo "tpl-${tag}"
  printf 'Read SPRINT_STATE.md first.\nTemplate example: {{customer_name}}\n' > CLAUDE.md
  sum=$(cksum CLAUDE.md); run_get "$B"
  [[ $RC -ne 0 ]] && pass "exit nonzero, not success (exit $RC)" || fail "user template syntax exited 0"
  [[ "$(cksum CLAUDE.md)" == "$sum" ]] && pass "CLAUDE.md byte-identical" || fail "CLAUDE.md changed"
  grep -q 'HAS UNVERIFIED ITEMS' <<<"$OUT" && pass "reports unverified items" || fail "missing unverified verdict"
  ! grep -q 'VERIFICATION FAILED' <<<"$OUT" && pass "no verification failure" || fail "printed VERIFICATION FAILED"
  ! grep -q 'FAIL:' <<<"$OUT" && pass "no FAIL line" || fail "printed a FAIL line"

  echo "-- --dry-run writes nothing"
  newrepo "dry-${B//\//_}"
  before=$(find . -path ./.git -prune -o -print | sort)
  run_get "$B" --dry-run
  after=$(find . -path ./.git -prune -o -print | sort)
  [[ $RC -eq 0 && "$before" == "$after" ]] && grep -q 'would add:  SPRINT_STATE.md' <<<"$OUT" \
    && pass "dry run left the tree untouched" || fail "dry run wrote or misreported"

  echo "-- npm: only keys inside \"scripts\" count; .env.example alone is not .env"
  newrepo "cfg-${B//\//_}"
  printf '{\n  "name": "cfg",\n  "config": { "build": "production", "lint": "x" },\n  "scripts": { "start": "node ." }\n}\n' > package.json
  : > .env.example; run_get "$B" --agent claude
  [[ -f CLAUDE.md ]] && pass "CLAUDE.md written" || { fail "CLAUDE.md missing"; echo "$OUT"; }
  ! grep -q 'npm run build' CLAUDE.md && ! grep -q 'npm run lint' CLAUDE.md \
    && pass "no false npm commands" || fail "config keys taken as scripts"
  ! grep -q '`.env`' CLAUDE.md && pass "secrets path stays TBD" || fail ".env.example mapped to .env"

  echo "-- .claude/ and .codex/ both present -> both files"
  newrepo "mix-${B//\//_}"; mkdir -p .claude .codex; run_get "$B"
  [[ -f CLAUDE.md && -f AGENTS.md ]] && pass "both kept" || fail "picked only one"

  echo "-- refuses to write through a symlink"
  newrepo "lnk-${B//\//_}"; mkdir -p "$WORK/outside-${B//\//_}"; ln -s "$WORK/outside-${B//\//_}" docs
  run_get "$B"
  [[ $RC -ne 0 && -z "$(ls -A "$WORK/outside-${B//\//_}")" && ! -f SPRINT_STATE.md ]] \
    && grep -q symlink <<<"$OUT" && pass "refused, nothing written" || fail "wrote through symlink"

  echo "-- refuses inside .git and on a missing --agent value"
  newrepo "dotgit-${B//\//_}"; cd .git || exit 1; run_get "$B"
  [[ $RC -ne 0 && ! -f SPRINT_STATE.md ]] && pass "refused in .git" || fail "ran inside .git"
  cd .. || exit 1; run_get "$B" --agent
  [[ $RC -ne 0 ]] && grep -q 'needs a value' <<<"$OUT" && pass "--agent without value refused" || fail "--agent no value"

  echo "-- a cut-off download runs nothing (every line end, and every 61st byte)"
  newrepo "cut-${B//\//_}"; size=$(wc -c < "$SRC/get.sh"); bad=0 n=0
  # BSD grep -bo $'\n' prints nothing, so sum line lengths with awk instead
  cuts=$(awk '{ off += length($0) + 1; print off }' "$SRC/get.sh")
  ncuts=$(printf '%s\n' "$cuts" | grep -c .)
  [[ $ncuts -gt 150 ]] && pass "$ncuts newline cut points" || fail "only $ncuts newline cut points (> 150 expected)"
  cuts=$( { printf '%s\n' "$cuts"; seq 1 61 "$size"; } | sort -n | uniq)
  for c in $cuts; do
    [[ $c -ge $((size - 1)) ]] && continue
    out=$(head -c "$c" "$SRC/get.sh" | AGF_SOURCE="$SRC" AGF_CANARY=leak "$B" -s 2>&1); n=$((n+1))
    if [[ -e SPRINT_STATE.md ]] || grep -q 'AGF_CANARY=leak' <<<"$out" || grep -q Installing <<<"$out"; then
      bad=$((bad+1)); rm -f SPRINT_STATE.md; fi
  done
  [[ $bad -eq 0 ]] && pass "$n cut points: nothing ran, no variables printed" || fail "$bad of $n cut points ran code"

  if command -v node >/dev/null 2>&1; then
    echo "-- npm with node: exact top-level scripts only"
    newrepo "npmx-${B//\//_}"
    printf '{"name":"x","scripts":{"dev":"next dev -p ${PORT:-3000}","build":"next build"},"config":{"scripts":{"lint":"x"}}}\n' > package.json
    run_get "$B" --agent claude
    grep -q 'npm run build' CLAUDE.md && ! grep -q 'npm run lint' CLAUDE.md \
      && pass "build found past a }, nested lint ignored" || fail "npm scripts misread"
  fi

  echo "-- refuses in a repo subfolder"
  newrepo "sub-${B//\//_}"; mkdir -p src && cd src || exit 1; run_get "$B"
  [[ $RC -ne 0 && -z "$(ls -A)" ]] && grep -q "repo root" <<<"$OUT" \
    && pass "refused, nothing written" || fail "did not refuse in subfolder"

  echo "-- refuses outside a git repo"
  mkdir -p "$WORK/nogit-${B//\//_}" && cd "$WORK/nogit-${B//\//_}" || exit 1; run_get "$B"
  [[ $RC -ne 0 && -z "$(ls -A)" ]] && grep -q "git init" <<<"$OUT" \
    && pass "refused, nothing written" || fail "did not refuse cleanly"

  echo "-- a regular file where a folder must go is refused, --dry-run too"
  i=0
  for badpath in docs docs/adr; do
    i=$((i+1))
    newrepo "bad$i-${tag}"
    if [[ $badpath == docs ]]; then printf 'x\n' > docs
    else mkdir -p docs; printf 'x\n' > docs/adr; fi
    before=$(find . -path ./.git -prune -o -print | sort)
    run_get "$B"
    after=$(find . -path ./.git -prune -o -print | sort)
    [[ $RC -ne 0 && "$before" == "$after" ]] && grep -qF "$badpath" <<<"$OUT" \
      && pass "$badpath file: refused, nothing written" || fail "$badpath file: not refused (exit $RC)"
    run_get "$B" --dry-run
    after=$(find . -path ./.git -prune -o -print | sort)
    [[ $RC -ne 0 && "$before" == "$after" ]] && grep -qF "$badpath" <<<"$OUT" \
      && pass "$badpath file: --dry-run reports it" || fail "$badpath file: --dry-run did not fail (exit $RC)"
  done

  echo "-- a kept GEMINI.md gets the add-line hint"
  newrepo "gemini-${tag}"
  printf '# My Gemini rules\nBe careful.\n' > GEMINI.md
  sum=$(cksum GEMINI.md); run_get "$B"
  [[ "$(cksum GEMINI.md)" == "$sum" ]] && pass "GEMINI.md unchanged" || fail "GEMINI.md changed"
  grep -q 'Your GEMINI.md was kept. Add this line to it' <<<"$OUT" \
    && pass "hint printed" || fail "missing GEMINI.md hint"

  echo "-- a symlinked GEMINI.md gets the symlink hint, not the add-line hint"
  newrepo "gemini-lnk-${tag}"
  outside="$WORK/gemini-outside-${tag}.md"
  printf '# outside rules\nBe careful.\n' > "$outside"
  ln -s "$outside" GEMINI.md
  sum=$(cksum "$outside"); run_get "$B"
  [[ -L GEMINI.md && "$(cksum "$outside")" == "$sum" ]] && pass "symlink and outside file unchanged" \
    || fail "symlink or outside file changed"
  grep -qF 'Your GEMINI.md is a symlink. Not changing it' <<<"$OUT" \
    && pass "symlink hint printed" || fail "missing symlink hint"
  ! grep -qF 'Your GEMINI.md was kept. Add this line to it' <<<"$OUT" \
    && pass "no add-line hint for a symlink" || fail "add-line hint printed for a symlink"

  echo "-- a failing install.sh rolls back what it created"
  newrepo "rollback-${tag}"
  fake="$WORK/fw-fail-${tag}"; mkdir -p "$fake/scripts"
  cat > "$fake/scripts/install.sh" <<'FAKE'
#!/usr/bin/env bash
mkdir -p docs/adr docs/reports
printf 'x\n' > CLAUDE.md
printf 'x\n' > docs/adr/TEMPLATE.md
exit 1
FAKE
  chmod +x "$fake/scripts/install.sh"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$fake/scripts/verify-install.sh"
  chmod +x "$fake/scripts/verify-install.sh"
  before=$(find . -path ./.git -prune -o -print | sort)
  OUT=$(AGF_SOURCE="$fake" "$B" -s < "$SRC/get.sh" 2>&1); RC=$?
  after=$(find . -path ./.git -prune -o -print | sort)
  [[ $RC -ne 0 && "$before" == "$after" ]] && pass "repo left as before (exit $RC)" \
    || { fail "rollback left files behind"; printf '%s\n' "$after"; }

  echo "-- AGF_SOURCE without scripts/verify-install.sh is refused before any write"
  newrepo "fwnoverify-${tag}"
  fake="$WORK/fw-noverify-${tag}"; mkdir -p "$fake/scripts"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$fake/scripts/install.sh"
  chmod +x "$fake/scripts/install.sh"
  before=$(find . -path ./.git -prune -o -print | sort)
  OUT=$(AGF_SOURCE="$fake" "$B" -s < "$SRC/get.sh" 2>&1); RC=$?
  after=$(find . -path ./.git -prune -o -print | sort)
  [[ $RC -ne 0 && "$before" == "$after" ]] && grep -q 'verify-install' <<<"$OUT" \
    && pass "refused, nothing written (exit $RC)" || fail "missing verify-install not refused (exit $RC)"
  mkdir -p "$fake/scripts/verify-install.sh" # a directory passes -x; must still be refused
  OUT=$(AGF_SOURCE="$fake" "$B" -s < "$SRC/get.sh" 2>&1); RC=$?
  after=$(find . -path ./.git -prune -o -print | sort)
  [[ $RC -ne 0 && "$before" == "$after" ]] \
    && pass "verify-install.sh as a directory refused (exit $RC)" || fail "directory verifier not refused (exit $RC)"

  echo "-- tsconfig.json alone is not a typecheck command"
  newrepo "tscfg-${tag}"
  printf '{"name":"tscfg"}\n' > package.json
  printf '{"compilerOptions":{"strict":true}}\n' > tsconfig.json
  run_get "$B" --agent claude
  [[ $RC -eq 0 ]] && ! grep -q 'npx tsc' CLAUDE.md \
    && pass "stays TBD without the typescript package" || fail "npx tsc without typescript (exit $RC)"
  newrepo "tspkg-${tag}"
  printf '{"name":"tspkg","devDependencies":{"typescript":"5.0.0"}}\n' > package.json
  printf '{"compilerOptions":{"strict":true}}\n' > tsconfig.json
  run_get "$B" --agent claude
  if command -v node >/dev/null 2>&1; then # without node get.sh never suggests npx tsc
    grep -q 'npx tsc --noEmit' CLAUDE.md \
      && pass "npx tsc when typescript is a devDependency" || fail "typescript package not detected (exit $RC)"
  else
    ! grep -q 'npx tsc' CLAUDE.md && pass "no node: typecheck stays TBD" || fail "npx tsc suggested without node"
  fi

  echo "-- without node: a bare typescript key does not set npx tsc"
  newrepo "nonode-${tag}"
  printf '{"name":"nonode","config":{"typescript":"x"}}\n' > package.json
  printf '{"compilerOptions":{"strict":true}}\n' > tsconfig.json
  bindir="$WORK/nonode-bin-${tag}"; mkdir -p "$bindir"
  for c in bash env git sed grep cat head tr wc date mktemp rm rmdir mkdir cp mv basename dirname cmp; do
    p=$(command -v "$c" 2>/dev/null || true)
    [[ -n "$p" ]] && ln -sf "$p" "$bindir/$c"
  done
  if PATH="$bindir" command -v node >/dev/null 2>&1; then
    fail "node is still visible in the sandbox"
  else
    pass "sandbox hides node"
    OUT=$(PATH="$bindir" AGF_SOURCE="$SRC" "$B" -s -- --agent claude < "$SRC/get.sh" 2>&1); RC=$?
    [[ $RC -eq 0 ]] && ! grep -q 'npx tsc' CLAUDE.md \
      && pass "typecheck stays TBD without node" || { fail "npx tsc or exit $RC without node"; echo "$OUT"; }
  fi

  echo "-- a fresh git init with no commits still installs"
  mkdir -p "$WORK/emptyinit-${tag}" && cd "$WORK/emptyinit-${tag}" && git init -q -b main .
  run_get "$B" --agent claude
  [[ $RC -eq 0 ]] && grep -q 'default_branch: "main"' SPRINT_STATE.md \
    && grep -q 'product_code_sha: "no commits yet"' SPRINT_STATE.md \
    && pass "no-commit repo installs with main" || { fail "fresh git init failed (exit $RC)"; echo "$OUT"; }

  echo "-- detached HEAD gets a branch name, never HEAD"
  newrepo "detach-${tag}"
  git checkout -q --detach HEAD
  run_get "$B" --agent claude
  [[ $RC -eq 0 ]] && ! grep -q '"HEAD"' SPRINT_STATE.md \
    && grep -q 'default_branch: "main"' SPRINT_STATE.md \
    && pass "no origin: local main is named" || fail "detached HEAD handled wrong (exit $RC)"

  newrepo "detach3-${tag}"; git branch -m develop; git checkout -q --detach HEAD
  run_get "$B" --agent claude
  [[ $RC -eq 0 ]] && grep -q 'default_branch: "TBD"' SPRINT_STATE.md \
    && pass "no origin, main or master: branch stays TBD" || fail "develop-only detached HEAD wrong (exit $RC)"

  newrepo "detach2-${tag}"
  git init -q --bare "$WORK/origin-${tag}.git"
  git remote add origin "$WORK/origin-${tag}.git"
  git push -q origin main:trunk
  git fetch -q origin; git remote set-head origin trunk >/dev/null
  want=$(git rev-parse --short HEAD)
  git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m unmerged
  git checkout -q --detach HEAD
  run_get "$B" --agent claude
  [[ $RC -eq 0 ]] && grep -q 'default_branch: "trunk"' SPRINT_STATE.md \
    && grep -q "product_code_sha: \"$want\"" SPRINT_STATE.md \
    && pass "remote default branch and its commit, not the unmerged HEAD" || fail "origin default branch not used (exit $RC)"
done

echo
[[ $fails -eq 0 ]] && echo "GET.SH TESTS PASSED" || echo "GET.SH TESTS FAILED ($fails)"
exit $(( fails > 0 ))
