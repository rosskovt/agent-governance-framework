#!/usr/bin/env bash
# get.sh — one-command Beginner install of the Agent Governance Framework.
#
#   f=$(mktemp) && curl -fsSL https://raw.githubusercontent.com/rosskovt/agent-governance-framework/v0.6.0/get.sh -o "$f" && bash "$f"; rc=$?; rm -f "$f"; (exit $rc)
#
# Run it inside your project folder (a git repo). It:
#   1. downloads the framework at the pinned tag into a temp folder (removed after),
#   2. adds the 7 Beginner markdown files (never overwrites an existing file),
#   3. fills the blanks it can detect (name, branch, test/lint/build commands),
#      and marks the rest TBD for you or your agent to fill,
#   4. runs the read-only static install inspection (runtime is not tested).
# It never commits, never pushes, never needs sudo. It writes only inside the
# current folder, plus one temp download folder that it removes on exit.
# Before writing anything it checks every target path: a symlink, a directory,
# or a plain file where a folder must go stops the run with a message. If a
# step fails after that, it removes only the files it just added and the
# folders it just made; anything that was already there is left alone.
#
# Options (pass after bash "$f" in the one-liner above, e.g. bash "$f" --dry-run or bash "$f" --check):
#   --agent claude|agents|both   which instruction file to keep (default: auto)
#   --dry-run                    list what would be added, change nothing
#   --check                      only run the install check
# Env: AGF_SOURCE=<dir> uses a local framework copy instead of downloading.

# The whole script is one { ... } block: bash parses it all before it runs
# anything, so a download cut off at any byte is a syntax error and runs nothing.
{
set -euo pipefail
# bash 5.2+: keep "&" literal in ${var//pat/rep} (bash 3.2 has no such option).
shopt -u patsub_replacement 2>/dev/null || true

AGF_VERSION="v0.6.0"
AGF_URL="https://github.com/rosskovt/agent-governance-framework"

say()  { printf '%s\n' "$*"; }
die()  { printf 'get.sh: %s\n' "$*" >&2; exit 1; }

# Every path the Beginner install may create. Preflight and rollback share it;
# get.sh never writes outside this list.
BEGINNER_FILES=(CLAUDE.md AGENTS.md SPRINT_STATE.md STATUS.md BACKLOG.md \
                docs/adr/TEMPLATE.md docs/reports/README.md)

preflight() { # refuse anything that could escape the project, before any write
  local p
  for p in docs docs/adr docs/reports; do
    [[ -L $p ]] && die "$p is a symlink. Not touching it; move it or install by hand."
    [[ -e $p && ! -d $p ]] && die "$p is not a directory. Not touching it; move it or install by hand."
  done
  for p in "${BEGINNER_FILES[@]}"; do
    [[ -L $p ]] && die "$p is a symlink. Not touching it; move it or install by hand."
    [[ -e $p && ! -f $p ]] && die "$p is not a regular file. Not touching it; move it or install by hand."
  done
  return 0 # a false [[ ]] above is not a failure
}

rollback() { # after a failure: remove only what this run created
  local f d
  for f in ${absent[@]+"${absent[@]}"}; do rm -f "$f"; done
  # rmdir refuses a non-empty folder, so anything that was already there survives
  for d in ${absent_dirs[@]+"${absent_dirs[@]}"}; do rmdir "$d" 2>/dev/null || true; done
  ROLLBACK=0
}

cleanup() { # EXIT trap: drop the temp download, undo a half-done install
  local status=$?
  [[ -n "${TMP_FW:-}" ]] && rm -rf "$TMP_FW"
  if [[ ${ROLLBACK:-0} -eq 1 ]]; then
    say "Install failed; removing what this run added." >&2
    rollback
  fi
  exit "$status"
}

# Replace every literal {{KEY}} in file $1 with $3. Pure bash: safe for any value.
fill() {
  local f="$1" key="{{$2}}" val="$3" body
  body=$(cat "$f"; printf x); body="${body%x}"
  body="${body//"$key"/$val}"
  printf '%s' "$body" > "$f"
}
# Replace every remaining {{...}} in file $1 with $2.
fill_rest() {
  local f="$1" val="$2" body re='\{\{[^}]*\}\}'
  body=$(cat "$f"; printf x); body="${body%x}"
  while [[ $body =~ $re ]]; do body="${body//"${BASH_REMATCH[0]}"/$val}"; done
  printf '%s' "$body" > "$f"
}

json_has() { grep -qE "\"$1\"[[:space:]]*:" package.json 2>/dev/null; }
# Only keys inside the "scripts" object count as runnable npm scripts.
script_has() { grep -qE "\"$1\"[[:space:]]*:" <<<"$PKG_SCRIPTS"; }
make_has() { grep -qE "^$1:" Makefile 2>/dev/null; }
toml_name() { { sed -nE 's/^name[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$1" 2>/dev/null | head -1; } || true; }
count_tbd() { # every TBD occurrence, not every line that holds one
  local n
  n=$(grep -o 'TBD' "$1" 2>/dev/null | wc -l) || true
  n=${n//[!0-9]/}
  printf '%s' "${n:-0}"
}

detect() { # sets NAME BRANCH TEST LINT BUILD TYPECHECK FRAMEWORK RUNNER E2E DB SECRETS
  PKG_SCRIPTS="" NAME="" TEST="" LINT="" BUILD="" TYPECHECK="" FRAMEWORK="" RUNNER="" E2E="" DB="" SECRETS=""
  HAS_TS=0   # "typescript" is a key in dependencies or devDependencies
  HAS_NODE=0 # node on PATH: the exact package.json reader
  local branch=""; BRANCH_REF=HEAD # the commit that product_code_sha names
  if branch=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null); then
    BRANCH=${branch#origin/}; BRANCH_REF=refs/remotes/$branch # the remote's default branch wins
  elif git show-ref --verify --quiet refs/heads/main; then
    BRANCH=main; BRANCH_REF=refs/heads/main
  elif git show-ref --verify --quiet refs/heads/master; then
    BRANCH=master; BRANCH_REF=refs/heads/master
  elif branch=$(git symbolic-ref --short HEAD 2>/dev/null); then
    BRANCH=$branch # a named branch, also on a fresh "git init" with no commits yet
  else
    BRANCH=TBD # detached HEAD and no local main/master to name
  fi
  if [[ -f package.json ]]; then
    local pm=npm pkg_info=""
    [[ -f pnpm-lock.yaml ]] && pm=pnpm; [[ -f yarn.lock ]] && pm=yarn
    [[ -f bun.lockb || -f bun.lock ]] && pm=bun
    if command -v node >/dev/null 2>&1; then # exact: top-level "scripts" keys only
      HAS_NODE=1
      pkg_info=$(node -e 'try{const p=JSON.parse(require("fs").readFileSync("package.json","utf8"));
        const keys=Object.keys(p.scripts||{});
        const deps=Object.assign({},p.dependencies||{},p.devDependencies||{});
        process.stdout.write("scripts "+keys.map(k=>JSON.stringify(k)+":").join(" ")+"\n"+
          "typescript "+("typescript" in deps?1:0)+"\n")}catch(e){}' </dev/null 2>/dev/null || true)
      PKG_SCRIPTS=$(printf '%s\n' "$pkg_info" | sed -n 's/^scripts //p')
      HAS_TS=$(printf '%s\n' "$pkg_info" | sed -n 's/^typescript //p')
    else # no node: best effort, the first "scripts": { ... } block
      PKG_SCRIPTS=$(tr -d '\n' < package.json | sed -nE 's/^[^{]*[{].*"scripts"[[:space:]]*:[[:space:]]*[{]([^}]*)[}].*/\1/p')
      json_has typescript && HAS_TS=1 # best effort without node: anywhere in package.json
    fi
    NAME=$( { sed -nE 's/^[[:space:]]*"name"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' package.json | head -1; } || true)
    script_has test && TEST="$pm run test"; script_has lint && LINT="$pm run lint"
    script_has build && BUILD="$pm run build"
    # npx tsc needs the typescript package, not just a tsconfig.json
    if script_has typecheck; then TYPECHECK="$pm run typecheck"
    elif [[ $HAS_NODE -eq 1 && -f tsconfig.json && $HAS_TS == 1 ]]; then TYPECHECK="npx tsc --noEmit"; fi
    for fw in next nuxt @remix-run/react @sveltejs/kit astro vue react svelte express fastify hono; do
      json_has "$fw" && { FRAMEWORK="$fw"; break; }; done
    for r in vitest jest mocha; do json_has "$r" && { RUNNER="$r"; break; }; done
    for e in @playwright/test cypress; do json_has "$e" && { E2E="$e"; break; }; done
    for d in prisma drizzle-orm typeorm mongoose sequelize; do json_has "$d" && { DB="$d"; break; }; done
  elif [[ -f pyproject.toml || -f requirements.txt || -f setup.py ]]; then
    local deps; deps=$(cat pyproject.toml requirements*.txt setup.py 2>/dev/null || true)
    [[ -f pyproject.toml ]] && NAME=$(toml_name pyproject.toml)
    if grep -qi pytest <<<"$deps" || [[ -d tests ]]; then TEST="pytest"; RUNNER="pytest"; fi
    grep -qi ruff <<<"$deps" && LINT="ruff check ."
    grep -qi mypy <<<"$deps" && TYPECHECK="mypy ."
    for fw in django fastapi flask; do grep -qi "$fw" <<<"$deps" && { FRAMEWORK="$fw"; break; }; done
    for d in sqlalchemy sqlmodel; do grep -qi "$d" <<<"$deps" && { DB="$d"; break; }; done
    grep -qi playwright <<<"$deps" && E2E="playwright"
  elif [[ -f Cargo.toml ]]; then
    NAME=$(toml_name Cargo.toml); FRAMEWORK="Rust"; RUNNER="cargo test"
    TEST="cargo test"; LINT="cargo clippy"; BUILD="cargo build"; TYPECHECK="cargo check"
  elif [[ -f go.mod ]]; then
    NAME=$( { sed -nE 's/^module[[:space:]]+([^[:space:]]+).*/\1/p' go.mod | head -1; } || true); NAME="${NAME##*/}"
    FRAMEWORK="Go"; RUNNER="go test"
    TEST="go test ./..."; LINT="go vet ./..."; BUILD="go build ./..."; TYPECHECK="go vet ./..."
  fi
  if [[ -f Makefile ]]; then # the project's own targets win
    make_has test && TEST="make test"; make_has lint && LINT="make lint"; make_has build && BUILD="make build"
  fi
  [[ -n "$NAME" ]] || NAME=$(basename "$PWD")
  [[ -f .env ]] && SECRETS=".env"
  return 0
}

get_framework() { # sets FW (framework root); TMP_FW is removed on exit
  if [[ -n "${AGF_SOURCE:-}" ]]; then
    [[ -f "$AGF_SOURCE/scripts/install.sh" && -x "$AGF_SOURCE/scripts/install.sh" &&
       -f "$AGF_SOURCE/scripts/verify-install.sh" && -x "$AGF_SOURCE/scripts/verify-install.sh" ]] \
      || die "AGF_SOURCE needs executable scripts/install.sh and scripts/verify-install.sh: $AGF_SOURCE"
    FW=$(cd "$AGF_SOURCE" && pwd); return
  fi
  command -v curl >/dev/null || die "curl not found"
  command -v tar  >/dev/null || die "tar not found"
  TMP_FW=$(mktemp -d "${TMPDIR:-/tmp}/agf.XXXXXX")
  curl -fsSL "$AGF_URL/archive/refs/tags/$AGF_VERSION.tar.gz" \
    | tar -xz -C "$TMP_FW" || die "download of $AGF_URL at $AGF_VERSION failed"
  FW=$(find "$TMP_FW" -mindepth 1 -maxdepth 1 -type d | head -1)
  [[ -f "$FW/scripts/install.sh" && -x "$FW/scripts/install.sh" &&
     -f "$FW/scripts/verify-install.sh" && -x "$FW/scripts/verify-install.sh" ]] \
    || die "download looks broken (no executable scripts/install.sh and scripts/verify-install.sh)"
}

main() {
  local agent=auto mode=install
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --agent) [[ $# -ge 2 ]] || die "--agent needs a value: claude, agents or both"; agent="$2"; shift 2 ;;
      --dry-run) mode=dry; shift ;;
      --check) mode=check; shift ;;
      -h|--help) say "usage: get.sh [--agent claude|agents|both] [--dry-run] [--check]"
                 say "Beginner install into the current git repo. See $AGF_URL"; exit 0 ;;
      *) die "unknown option: $1 (use --agent, --dry-run, --check)" ;;
    esac
  done
  case "$agent" in auto|claude|agents|both) ;; *) die "--agent must be claude, agents or both" ;; esac

  [[ "$PWD" != "/" && "$PWD" != "${HOME:-}" ]] || die "run this inside a project folder, not $PWD"
  [[ "$(git rev-parse --is-inside-work-tree 2>/dev/null || true)" == true ]] \
    || die "this folder is not a git repo. Run 'git init' first, then run this again."
  local top; top=$(git rev-parse --show-toplevel)
  [[ "$(cd "$top" && pwd -P)" == "$(pwd -P)" ]] || die "run this from the repo root: cd \"$top\""

  # Nothing is written before this passes: it also guards --dry-run, so a dry
  # run reports the same blocking paths the real run would hit.
  preflight

  TMP_FW=""
  ROLLBACK=0
  trap cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  if [[ $mode == check ]]; then
    get_framework; "$FW/scripts/verify-install.sh" --level beginner --target . </dev/null; exit $?
  fi

  if [[ $agent == auto ]]; then
    local c=0 a=0
    [[ -f CLAUDE.md || -d .claude ]] && c=1
    [[ -f AGENTS.md || -d .codex || -d .cursor ]] && a=1
    if [[ $c -eq 1 && $a -eq 0 ]]; then agent=claude
    elif [[ $a -eq 1 && $c -eq 0 ]]; then agent=agents
    else agent=both; fi
  fi
  local files=(SPRINT_STATE.md STATUS.md BACKLOG.md docs/adr/TEMPLATE.md docs/reports/README.md)
  case "$agent" in claude) files=(CLAUDE.md "${files[@]}") ;; agents) files=(AGENTS.md "${files[@]}") ;;
    both) files=(CLAUDE.md AGENTS.md "${files[@]}") ;; esac

  local new=() kept=() f
  for f in "${files[@]}"; do if [[ -e $f ]]; then kept+=("$f"); else new+=("$f"); fi; done
  if [[ $mode == dry ]]; then
    say "Dry run in $PWD (nothing changed):"
    for f in ${new[@]+"${new[@]}"}; do say "  would add:  $f"; done
    for f in ${kept[@]+"${kept[@]}"}; do say "  keep as is: $f"; done
    exit 0
  fi

  get_framework
  local had_claude=0 had_agents=0 kept_instr=() h
  [[ -e CLAUDE.md ]] && had_claude=1; [[ -e AGENTS.md ]] && had_agents=1
  # instruction files that were already here: they stay the user's, we only hint
  for h in CLAUDE.md AGENTS.md GEMINI.md; do
    if [[ -e $h ]]; then kept_instr+=("$h"); fi
  done
  say "Installing Agent Governance Framework $AGF_VERSION (Beginner) into $PWD"
  # Remember what did not exist yet, now that the download is done and at the
  # write boundary: a file another process creates during the download is not
  # added to rollback's list. Globals because the EXIT trap must see them, and
  # whether a trap sees a function's locals differs between bash 3.2 and 5.x.
  absent=() absent_dirs=()
  for f in "${BEGINNER_FILES[@]}"; do [[ -e $f ]] || absent+=("$f"); done
  for f in docs/reports docs/adr docs; do [[ -d $f ]] || absent_dirs+=("$f"); done
  ROLLBACK=1 # from here to the summary, a failure undoes this run
  "$FW/scripts/install.sh" --level 0 --target . </dev/null >/dev/null
  # install.sh adds both instruction files; drop the one not wanted, only if it just made it.
  [[ $agent == claude && $had_agents -eq 0 ]] && rm -f AGENTS.md
  [[ $agent == agents && $had_claude -eq 0 ]] && rm -f CLAUDE.md

  detect
  local today sha; today=$(date +%Y-%m-%d)
  sha=$(git rev-parse --short --verify --quiet "$BRANCH_REF" 2>/dev/null || echo "no commits yet")
  for f in ${new[@]+"${new[@]}"}; do
    case "$f" in
      CLAUDE.md|AGENTS.md)
        fill "$f" PROJECT_NAME "$NAME"
        fill "$f" TEST_COMMAND "${TEST:-TBD}"; fill "$f" LINT_COMMAND "${LINT:-TBD}"
        fill "$f" BUILD_COMMAND "${BUILD:-TBD}"; fill "$f" TYPECHECK_COMMAND "${TYPECHECK:-TBD}"
        fill "$f" FRAMEWORK "${FRAMEWORK:-TBD}"; fill "$f" TEST_RUNNER "${RUNNER:-TBD}"
        fill "$f" E2E_RUNNER "${E2E:-none yet}"; fill "$f" ORM_AND_DATABASE "${DB:-TBD}"
        fill "$f" SECRETS_PATH "${SECRETS:-TBD}"
        fill_rest "$f" TBD ;;
      SPRINT_STATE.md)
        fill "$f" SHORT_SHA "$sha"; fill "$f" YYYY-MM-DD "$today"; fill "$f" BRANCH "$BRANCH"
        fill_rest "$f" "none yet" ;;
    esac
  done

  local check last="" line rc=0
  check=$("$FW/scripts/verify-install.sh" --level beginner --target . </dev/null 2>&1) || rc=$?
  while IFS= read -r line; do last="$line"; done <<<"$check"
  if [[ $rc -eq 0 ]]; then
    check="$last"
  else
    say "$check"
    case "$last" in
      "INSTALL VERIFICATION HAS UNVERIFIED ITEMS"*)
        check="$last. Nothing failed; review the UNVERIFIED lines above yourself" ;;
      *) check="INSTALL VERIFICATION FAILED (see lines above); RUNTIME NOT TESTED" ;;
    esac
  fi

  ROLLBACK=0 # install is done; a failed check is reported below, not rolled back
  say ""
  for f in ${new[@]+"${new[@]}"}; do say "  added:    $f"; done
  for f in ${kept[@]+"${kept[@]}"}; do say "  kept:     $f (yours, not changed)"; done
  say "  check:    $check"

  # Count blanks only in the files this run added (a kept file is the user's).
  local tbd=0 added_claude=0 live
  for live in ${new[@]+"${new[@]}"}; do [[ $live == CLAUDE.md ]] && added_claude=1; done
  for live in ${new[@]+"${new[@]}"}; do
    case "$live" in
      CLAUDE.md) tbd=$((tbd + $(count_tbd CLAUDE.md))) ;;
      AGENTS.md)
        # both files come from one template: identical copies would double the count
        if [[ $added_claude -eq 1 ]] && cmp -s CLAUDE.md AGENTS.md; then :
        else tbd=$((tbd + $(count_tbd AGENTS.md))); fi ;;
      SPRINT_STATE.md) tbd=$((tbd + $(count_tbd SPRINT_STATE.md))) ;;
    esac
  done
  say ""
  say "Done. Nothing was committed."
  say "Next:"
  local n=0
  if [[ $tbd -gt 0 ]]; then
    n=$((n+1))
    say "  $n. Ask your agent: \"Fill every TBD in the files marked added from what is true in this repo. Run the test, lint, typecheck and build commands named there; if one fails, say so on that same line instead of passes.\" ($tbd left)"
  fi
  for h in ${kept_instr[@]+"${kept_instr[@]}"}; do
    if grep -q SPRINT_STATE.md "$h"; then :
    elif [[ -L $h ]]; then
      say "  !  Your $h is a symlink. Not changing it; add \"Read SPRINT_STATE.md first, every session.\" where it points, by hand."
    elif [[ -f $h ]]; then
      say "  !  Your $h was kept. Add this line to it: \"Read SPRINT_STATE.md first, every session.\""
    fi
  done
  n=$((n+1)); say "  $n. Start every agent session with: \"Read SPRINT_STATE.md first.\""
  n=$((n+1)); say "  $n. Review with 'git status', then commit."
  say "Undo: delete the files marked 'added' above."
  say "More: $AGF_URL#grow-when-you-need-it"
  [[ $check == *"INSTALL VERIFIED"* ]]
}

main "$@"; exit $?
}
