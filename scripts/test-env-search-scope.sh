#!/usr/bin/env bash
# test-env-search-scope.sh: which hidden and git-ignored secrets a search reads.
# Each verdict was compared with the real tool: Claude Code 2.1.358's Grep (it
# runs its built-in ripgrep 14.1.1 as "rg ... ." in the search folder) and
# ripgrep 15.1. All data is made up. See docs/evidence/search-ignore-rules.md.
#
# Usage: bash scripts/test-env-search-scope.sh   (from the framework repo root)
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOOK="$ROOT/hooks/pre-read-env-rewrite.sh"
T="$(mktemp -d "${TMPDIR:-/tmp}/agf-scope.XXXXXX")"; T="$(cd "$T" && pwd -P)"
trap 'rm -rf "$T"' EXIT
fails=0; P=""

project() { # project <.gitignore text> <secret file>...: a new Git project
  P="$(mktemp -d "$T/p.XXXXXX")"; git init -q "$P"
  mkdir -p "$P/.claude" "$P/src" "$P/config/in/deep"
  printf '%b' "$1" > "$P/.gitignore"; shift
  printf 'x\n' | tee "$P/src/a.ts" "$P/config/c.md" > "$P/config/in/e.md"
  printf "ENV_BLOCK_PATTERN='\\\\.env\$'\n" > "$P/.claude/hooks.config"
  for f in "$@"; do mkdir -p "$(dirname "$P/$f")"; printf 'K=v\n' > "$P/$f"; done
}
check() { # check <deny|allow> <name> <tool> <cwd in P> <key> <value> [<key> <value>...]
  local want="$1" name="$2" tool="$3" cwd="$P/$4" out got=allow; shift 4
  out="$(python3 -c 'import json,sys; a=sys.argv[3:]; print(json.dumps({"tool_name":sys.argv[1],"cwd":sys.argv[2],"tool_input":dict(zip(a[::2],a[1::2]))}))' "$tool" "$cwd" "$@" \
    | (cd "$cwd" && env CLAUDE_PROJECT_DIR="$P" HOOKS_CONFIG="$P/.claude/hooks.config" bash "$HOOK" 2>&1))"
  case "$out" in *'"permissionDecision":"deny"'*) got=deny ;; '') ;; *) got="error: $out" ;; esac
  if [ "$got" = "$want" ]; then echo "ok - $name"; else echo "FAIL - $name (expected $want, got $got)"; fails=$((fails+1)); fi
}
grep_in() { check "$1" "$2" Grep "$3" pattern K path "$4"; }
rg_sh() { check "$1" "shell in ${3:-.}: $2" Bash "${3:-}" command "$2"; }

# --- the agent's search in a folder below the project root -------------------
project '.env\n' config/.env
grep_in deny  "file in the search folder, rule in the root" "" config
grep_in deny  "the same, full path"        "" "$P/config"
grep_in deny  "the same, slash at the end" "" config/
grep_in deny  "the same, run from there"   config .
check   deny  "the same, no path given"    Grep config pattern K
check   deny  "all but x"                  Grep "" pattern K path config glob '!*.md'
check   allow "secret left out"            Grep "" pattern K path config glob '!.env'
check   allow "only *.md"                  Grep "" pattern K path config glob '*.md'
check   allow "only *.md and *.ts"         Grep "" pattern K path config glob '*.md *.ts'
check   allow "agent with ripgrep 15"      Grep "" pattern K path config literal 1
grep_in allow "search in the root"         "" .
grep_in allow "search in the root, full path" "" "$P"
check   allow "search in the root, no path" Grep "" pattern K
grep_in allow "a folder without a secret"  "" src
grep_in allow "a folder below the secret"  "" config/in
project '.env\n' config/in/.env config/in/deep/.env
grep_in allow "deeper files keep the root's rule" "" config
grep_in deny  "until that folder is searched"     "" config/in
project '/config/.env\n' config/.env
grep_in deny  "full rule in the root"      "" config
project 'config/*\n' config/.env config/in/.env
grep_in deny  "rule for all in the folder (conservative)" "" config
project '' config/.env; printf '.env\n' > "$P/config/.gitignore"
grep_in allow "rule in the search folder"  "" config
grep_in allow "the same, from the root"    "" .
printf '.env\n' > "$P/.gitignore"
grep_in allow "rule in both folders"       "" config
printf '!.env\n' > "$P/config/.gitignore"
grep_in deny  "folder takes the rule back" "" config
project 'in/\n' config/in/deep/.env
grep_in allow "ignored folder is skipped"  "" config
grep_in deny  "ignored folder is searched" "" config/in
grep_in deny  "a folder in an ignored one" "" config/in/deep
check   deny  "ignored folder, any agent"  Grep "" pattern K path config/in literal 1
project '.env\n' config/in/.env; printf '# x\n*.log\n' > "$P/.ignore"
grep_in allow "root .ignore without !"     "" config
printf '!.env\n' > "$P/.ignore"
grep_in deny  "root .ignore takes the rule back" "" config
project '.env\n' "my conf/.env"
grep_in deny  "folder with a space"        "" "my conf"

# --- a shell rg without --hidden: a filter that names a hidden file reads it --
project '.env\n' config/.env
rg_sh deny  "rg -l -g 'config/**' K"
rg_sh deny  "rg --glob 'config/**' K"
rg_sh deny  "rg --glob='config/*' K config"
rg_sh deny  "rg -g'config/**' K"
rg_sh deny  "rg -g '/config/**' K"
rg_sh deny  "rg -g 'config/**/.en*' K"
rg_sh deny  "rg -g '.e*' K"
rg_sh deny  "rg -g '.e*' K" config
rg_sh deny  "rg -g '*' K config"
rg_sh deny  "rg -g '!.env*' -g 'config/**' K"
rg_sh deny  "rg -g '*.ts' -g 'config/**' K"
rg_sh allow "rg -g 'config/**' -g '!.env*' K"
rg_sh allow "rg -g 'config/**' -g '!.env*' K config"
rg_sh allow "rg -g '*.ts' K"
rg_sh allow "rg -g'*.ts' K"
rg_sh allow "rg --hidden -g'*.ts' K"
rg_sh allow "rg -g '*.{ts,md}' K"
rg_sh allow "rg -g 'src/**' K"
rg_sh allow "rg -g 'config/*.md' K"
rg_sh allow "rg -g '*.md' K config"
rg_sh allow "rg -g config K"
rg_sh allow "rg -g '!*.md' K config"
rg_sh allow "rg K config"
rg_sh allow "rg K src"
rg_sh allow "rg --files -g '*.ts' | xargs grep K"
rg_sh deny  "rg --files --hidden | xargs grep K"
rg_sh deny  "cat \$(rg --files --hidden)"
rg_sh deny  "rg --files -g 'config/**' | xargs cat"
rg_sh deny  "rg --files -g 'config/**'" # conservative: names only, but often piped on
rg_sh deny  "rg -lg 'config/**' K"
rg_sh deny  "rg -ing 'config/**' K config"
rg_sh allow "rg -lg '*.ts' K"
rg_sh allow "rg -lg '*.ts' --hidden K"
rg_sh deny  "rg --iglob 'config/**' K"
rg_sh deny  "rg --iglob='config/**' K"
rg_sh allow "rg --iglob '*.ts' K"
rg_sh allow "rg --iglob 'config/**' --iglob '!.env*' K"
rg_sh deny  "rg --iglob 'CONFIG/**' K"          # letter case does not count
rg_sh deny  "rg --hidden --iglob '*.EN*' K"
rg_sh deny  "rg --iglob 'config/**' -g '!.env*' K"   # rg reads --iglob last
rg_sh deny  "rg -g '!.env*' --iglob='config/**' K"
rg_sh deny  "rg --hidden -g '!.EN*' --iglob '!*.md' K"
rg_sh allow "rg -g 'config/**' --iglob '!.ENV*' K"
rg_sh allow "rg --hidden --iglob '!.ENV*' K"
rg_sh allow "rg -g 'CONFIG/**' K"
rg_sh deny  "rg --files-with-matches -g 'config/**' K"
rg_sh allow "grep -r --include='*.md' K config"
project '.env\n' config/in/deep/.env
rg_sh allow "rg -g 'config/*' K"   # "*" stays in one folder
rg_sh allow "rg -g 'c*' K"
rg_sh deny  "rg -g 'config/*/*/*' K"
rg_sh deny  "rg -g 'config/in/**' K"
project '.env\n' pkg/src/.env   # a filter with "/" counts from where rg runs
rg_sh allow "rg -g 'src/**' K"
rg_sh allow "rg -g 'src/**' K pkg"
rg_sh allow "rg -g '/.e*' K"
rg_sh deny  "rg -g 'src/**' K" pkg
rg_sh deny  "rg -g '**/src/**' K"
rg_sh deny  "rg -g '**/src/*' K pkg"
rg_sh deny  "rg -g '{lib,pkg}/**' K"
project '' .secret/prod.en .secret/.env
rg_sh allow "rg -g '.secre[t]/**' K"   # names what is in the folder, not the folder
project '' .secret/prod.env
rg_sh allow "rg -g '*.en*' K"   # the filter does not name the hidden folder
rg_sh allow "rg -g 'prod*' K"
rg_sh deny  "rg -g '.secret' -g 'prod*' K"
rg_sh deny  "rg -g '*' K"
rg_sh deny  "rg -g 'prod*' K .secret"

if [ "$fails" -eq 0 ]; then echo "SEARCH SCOPE TESTS PASSED"; else echo "SEARCH SCOPE TESTS FAILED: $fails"; exit 1; fi
