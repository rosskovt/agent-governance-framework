#!/usr/bin/env bash
# test-env-guard.sh — tests for the Claude Code PreToolUse hooks in hooks/:
#   pre-read-env-rewrite.sh  (secret-file guard: Read, Grep, Bash)
#   pre-write-destructive-scan.sh (only its allow/deny output format)
#
# An allowed call must print NOTHING: the old {"decision":"approve"} output
# skips Claude Code's own permission prompt (seen in a real run, ADR-0013).
# A blocked call prints hookSpecificOutput with permissionDecision "deny".
#
# Usage: bash scripts/test-env-guard.sh   (from the framework repo root)
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOOK="$ROOT/hooks/pre-read-env-rewrite.sh"
DSCAN="$ROOT/hooks/pre-write-destructive-scan.sh"
T="$(mktemp -d "${TMPDIR:-/tmp}/agf-envguard.XXXXXX")"
trap 'rm -rf "$T"' EXIT
fails=0

P="$T/proj"
mkdir -p "$P/.claude" "$P/src" "$P/config" "$P/deep/a/b"
printf 'K=v\n' > "$P/.env"
printf 'K=v\n' > "$P/config/.env.local"
printf 'x\n' > "$P/src/app.ts"
printf 'x\n' > "$P/deep/a/b/notes.md"
# The project is a git repo that ignores its secrets files, as most do.
(cd "$P" && git init -q && printf '.env\nconfig/.env.local\n' > .gitignore)
cat > "$P/.claude/hooks.config" <<'EOF'
ENV_BLOCK_PATTERN='\.env\.local$|\.env$'
ENV_SAFE_USE_HINT='scripts/with-env.sh <cmd>'
DESTRUCTIVE_PATTERNS='DROP TABLE'
BYPASS_SALT='cafe0123'
SCAN_EXEMPT_PATHS='docs/'
BACKUP_DIR='docs/reports'
EOF

# json <tool> <key> <value>: a PreToolUse payload with cwd = the project.
json() {
  python3 -c 'import json,sys; print(json.dumps({"tool_name":sys.argv[1],"cwd":sys.argv[4],"tool_input":{sys.argv[2]:sys.argv[3]}}))' "$1" "$2" "$3" "$P"
}
run() { # run <payload> [extra env assignments...]
  local payload="$1"; shift
  (cd "$P" && printf '%s' "$payload" | env CLAUDE_PROJECT_DIR="$P" HOOKS_CONFIG="$P/.claude/hooks.config" "$@" bash "$HOOK" 2>/dev/null)
}
denied() { printf '%s' "$1" | grep -q '"permissionDecision":"deny"'; }
expect_deny() { # name payload [env...]
  local name="$1" out; shift
  out="$(run "$@")"
  if denied "$out"; then echo "ok - $name"; else echo "FAIL - $name (expected deny, got: ${out:-<empty>})"; fails=$((fails+1)); fi
}
expect_allow() { # name payload [env...]: allowed means empty stdout
  local name="$1" out; shift
  out="$(run "$@")"
  if [ -z "$out" ]; then echo "ok - $name"; else echo "FAIL - $name (expected no output, got: $out)"; fails=$((fails+1)); fi
}

# Read
expect_deny  read-env              "$(json Read file_path "$P/.env")"
expect_deny  read-env-local        "$(json Read file_path "$P/config/.env.local")"
expect_allow read-source-silent    "$(json Read file_path "$P/src/app.ts")"
expect_allow read-env-example      "$(json Read file_path "$P/.env.example")"
# Grep
expect_deny  grep-path-env         "$(json Grep path "$P/.env")"
expect_deny  grep-glob-env         "$(json Grep glob ".env*")"
expect_allow grep-src              "$(json Grep path "$P/src")"
expect_allow grep-no-path          "$(json Grep pattern "KEY")"
# Bash: a command that names a secret file
expect_deny  bash-cat-env          "$(json Bash command "cat .env")"
expect_deny  bash-cat-nested       "$(json Bash command "cat ./config/.env.local | head")"
expect_deny  bash-source-env       "$(json Bash command "set -a; . .env; npm test")"
expect_deny  bash-quoted           "$(json Bash command "less '.env'")"
expect_allow bash-envelope-word    "$(json Bash command "echo .envelope && ls src")"
expect_allow bash-plain            "$(json Bash command "npm test -- --runInBand")"
# Bash: recursive grep that would read a secret file
expect_deny  bash-grep-r-root      "$(json Bash command "grep -rn KEY .")"
expect_deny  bash-grep-r-noarg     "$(json Bash command "grep -R KEY")"
expect_deny  bash-grep-r-config    "$(json Bash command "grep --recursive KEY config")"
expect_allow bash-grep-r-src       "$(json Bash command "grep -rn KEY src/")"
expect_allow bash-grep-r-excluded  "$(json Bash command "grep -rn KEY . --exclude='.env*'")"
expect_allow bash-grep-not-r       "$(json Bash command "grep KEY src/app.ts")"
expect_allow bash-git-grep         "$(json Bash command "git grep -n KEY")"
expect_allow bash-rg-default       "$(json Bash command "rg KEY")"
expect_deny  bash-rg-hidden        "$(json Bash command "rg --hidden KEY")"
expect_deny  bash-rg-uu            "$(json Bash command "rg -uu KEY .")"
expect_allow bash-rg-hidden-glob   "$(json Bash command "rg --hidden -g '!.env*' KEY")"
# Review round (automated security review, 2026-12-04)
BG='*.{env,local}'  # a variable: bash 3.2 brace-expands this inside "$(...)"
expect_deny  grep-glob-brace       "$(json Grep glob "$BG")"
expect_deny  grep-glob-path        "$(json Grep glob "**/config/*")"
expect_deny  bash-grep-d-recurse   "$(json Bash command "grep -d recurse KEY .")"
expect_deny  bash-grep-directories "$(json Bash command "grep --directories=recurse KEY config")"
expect_deny  bash-rg-dot           "$(json Bash command "rg -. KEY")"
expect_deny  bash-exclude-wrong    "$(json Bash command "grep -rn KEY . --exclude=foo-env.txt")"
expect_allow bash-exclude-dir      "$(json Bash command "grep -rn KEY config --exclude=.env.local")"
expect_deny  bash-shell-glob       "$(json Bash command "cat .en*")"
expect_allow bash-shell-glob-src   "$(json Bash command "cat src/*")"
expect_deny  bash-rg-include-env   "$(json Bash command "rg --hidden -g '.env*' KEY")"
expect_allow bash-rg-include-ts    "$(json Bash command "rg --hidden -g '*.ts' KEY")"
mkdir -p "$P/vault"; printf 'K=v\n' > "$P/vault/prod.env"
expect_deny  grep-visible-secret   "$(json Grep path "$P/vault")"
expect_deny  grep-root-visible     "$(json Grep pattern "KEY")"
rm -rf "$P/vault"
# Without jq and python3 the hook falls back to the raw payload for Bash.
NP="$T/minpath"; mkdir -p "$NP"
for b in bash cat grep sed tr find head dirname env awk; do ln -s "$(command -v "$b")" "$NP/$b"; done
out="$(cd "$P" && printf '%s' '{"tool_name":"Bash","cwd":"'"$P"'","tool_input":{"command":"echo \"x\" && cat .env"}}' | env PATH="$NP" CLAUDE_PROJECT_DIR="$P" HOOKS_CONFIG="$P/.claude/hooks.config" "$NP/bash" "$HOOK" 2>/dev/null)"
if denied "$out"; then echo "ok - heuristic-raw-payload"; else echo "FAIL - heuristic-raw-payload (${out:-<empty>})"; fails=$((fails+1)); fi
# Review round 2 (automated security review, 2026-12-04). A real run showed
# the Grep tool reads hidden files but skips git-ignored ones.
mkdir -p "$P/loose"; printf 'K=v\n' > "$P/loose/.env.local"; printf '!loose/.env.local\n' >> "$P/.gitignore"
expect_deny  grep-hidden-not-ignored "$(json Grep path "$P/loose")"
rm -rf "$P/loose"
expect_allow grep-glob-ts          "$(json Grep glob "*.ts")"
expect_deny  bash-exclude-dir-only "$(json Bash command "grep -rn KEY config --exclude-dir=.env.local")"
expect_deny  bash-exclude-slash    "$(json Bash command "grep -rn KEY config --exclude=*/.env.local")"
expect_deny  bash-rg-u-u           "$(json Bash command "rg -u -u KEY config")"
expect_deny  bash-rg-cluster-dot   "$(json Bash command "rg -.n KEY config")"
expect_allow bash-rg-single-u      "$(json Bash command "rg -u KEY config")"
# Review round 3: fail closed where the tools could disagree.
printf '!.env\n' > "$P/.ignore"
expect_deny  grep-rgignore-present "$(json Grep pattern "KEY")"
rm -f "$P/.ignore"
expect_deny  bash-include-and-exclude "$(json Bash command "rg --hidden -g '.env*' -g '!.env*' KEY")"
# Config switches and fail-open
expect_allow bash-guard-off        "$(json Bash command "cat .env")" ENV_BASH_GUARD=off
expect_deny  read-guard-off-still  "$(json Read file_path "$P/.env")" ENV_BASH_GUARD=off
out="$(cd "$P" && printf '%s' "$(json Read file_path "$P/.env")" | env -u HOOKS_CONFIG CLAUDE_PROJECT_DIR="$T/none" bash "$HOOK" 2>/dev/null)"
if [ -z "$out" ]; then echo "ok - no-config-fails-open-silent"; else echo "FAIL - no-config-fails-open-silent ($out)"; fails=$((fails+1)); fi
# The deny reason names the safe-use commands, never the secrets location and
# never file content (a real audit: the old hint sent agents to the secrets).
out="$(run "$(json Read file_path "$P/.env")")"
reason_bad=0
printf '%s' "$out" | grep -q 'do not read' || reason_bad=1
printf '%s' "$out" | grep -qF 'scripts/with-env.sh <cmd>' || reason_bad=1
printf '%s' "$out" | grep -q 'canonical' && reason_bad=1
printf '%s' "$out" | grep -q 'K=v' && reason_bad=1
if [ "$reason_bad" -eq 0 ]; then echo "ok - deny-reason-safe-use"; else echo "FAIL - deny-reason-safe-use ($out)"; fails=$((fails+1)); fi
# An older project config may still set ENV_CANONICAL_HINT. It is no longer
# read: the deny uses the default hint and names no folder.
cat > "$P/.claude/hooks-legacy.config" <<'EOF'
ENV_BLOCK_PATTERN='\.env\.local$|\.env$'
ENV_CANONICAL_HINT='config/env/'
EOF
out="$(cd "$P" && printf '%s' "$(json Read file_path "$P/.env")" | env CLAUDE_PROJECT_DIR="$P" HOOKS_CONFIG="$P/.claude/hooks-legacy.config" bash "$HOOK" 2>/dev/null)"
if ! printf '%s' "$out" | grep -q 'config/env/' && printf '%s' "$out" | grep -q 'Security section'; then echo "ok - deny-ignores-old-hint"; else echo "FAIL - deny-ignores-old-hint ($out)"; fails=$((fails+1)); fi
out="$(run "$(json Read file_path "$P/.env")")"
if printf '%s' "$out" | python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null; then echo "ok - deny-json-valid"; else echo "FAIL - deny-json-valid ($out)"; fails=$((fails+1)); fi
out="$(run "$(json Bash command "cat .env")")"
if printf '%s' "$out" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["hookSpecificOutput"]["hookEventName"]=="PreToolUse"' 2>/dev/null; then echo "ok - deny-is-valid-json"; else echo "FAIL - deny-is-valid-json"; fails=$((fails+1)); fi

# A control character in the matched word must not break the deny JSON.
CTRL="$(printf 'cat \001.env')"
out="$(run "$(json Bash command "$CTRL")")"
if printf '%s' "$out" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["hookSpecificOutput"]["permissionDecision"]=="deny"' 2>/dev/null; then echo "ok - deny-json-control-char"; else echo "FAIL - deny-json-control-char"; fails=$((fails+1)); fi

# Review round 5: a search after cd runs in the new folder; a quoted path
# with spaces is one target; cd into a clean folder does not over-block.
# Q holds no secret at all; R has one only in packages/app/lib. So only a
# check of the right folder can cause a deny.
Q="$T/q"; R="$T/r"
mkdir -p "$Q/lib" "$R/lib" "$R/packages/app/lib" "$T/Other Project"
printf 'x\n' > "$Q/lib/a.txt"
printf 'x\n' > "$R/lib/a.txt"
printf 'K=v\n' > "$R/packages/app/lib/.env"
printf 'K=v\n' > "$T/Other Project/.env"
jsonq() { python3 -c 'import json,sys; print(json.dumps({"tool_name":"Bash","cwd":sys.argv[2],"tool_input":{"command":sys.argv[1]}}))' "$1" "${2:-$Q}"; }
expect_deny  bash-cd-then-grep      "$(jsonq 'cd packages/app && grep -r CANARY lib' "$R")"
expect_deny  bash-quoted-space-dq   "$(jsonq 'grep -r CANARY "../Other Project"')"
expect_deny  bash-quoted-space-sq   "$(jsonq "grep -r CANARY '../Other Project'")"
expect_allow bash-r-clean           "$(jsonq 'grep -r CANARY lib' "$R")"
expect_allow bash-cd-clean-folder   "$(json Bash command 'cd src && grep -r CANARY .')"
expect_allow bash-quoted-pattern    "$(json Bash command 'grep -r "a b" src')"
# Round 6: the folder goes back after a subshell, cd - and popd.
U="$T/u"
mkdir -p "$U/lib" "$U/sub/lib"
printf 'K=v\n' > "$U/lib/.env"
printf 'x\n' > "$U/sub/lib/a.txt"
expect_deny  bash-subshell-cd-back  "$(jsonq '(cd sub && pwd >/dev/null) && grep -rl CANARY lib' "$U")"
expect_deny  bash-cd-dash-back      "$(jsonq 'cd sub && cd - >/dev/null && grep -rl CANARY lib' "$U")"
expect_deny  bash-popd-back         "$(jsonq 'pushd sub >/dev/null && popd >/dev/null && grep -rl CANARY lib' "$U")"
expect_allow bash-subshell-inside   "$(jsonq '(cd sub && grep -rl CANARY lib)' "$U")"
# Round 7: quotes hide ( ) ; | &, $( ) and backticks are subshells, a
# here-document body is data, and a long command is checked fast.
expect_allow bash-quoted-paren      "$(jsonq "cd sub && grep -Fq ')' a.txt && grep -rl CANARY lib" "$U")"
expect_allow bash-quoted-semicolon  "$(jsonq "cd sub && grep -Fq 'a;cd ..' a.txt && grep -rl CANARY lib" "$U")"
expect_deny  bash-dq-cmd-subst      "$(jsonq 'echo "$(grep -rl CANARY lib)"' "$U")"
expect_deny  bash-backticks         "$(jsonq 'echo `grep -rl CANARY lib`' "$U")"
expect_allow bash-heredoc-body      "$(jsonq "$(printf "cat > notes.md <<'EOF'\nCopy .env.example to .env, then grep -r KEY .\nEOF")" "$U")"
expect_deny  bash-after-heredoc     "$(jsonq "$(printf "cat > n.md <<EOF\nhi\nEOF\ncat lib/.env")" "$U")"
expect_allow bash-heredoc-commands   "$(jsonq "$(printf "cat > howto.md <<'EOF'\ncat lib/.env\ngrep -r KEY lib\nEOF")" "$U")"
# Round 8: a comment is not code; heredoc marks inside quotes are text; a
# delimiter is the whole word.
expect_deny  bash-comment-apostrophe "$(jsonq "$(printf "# Check what's in the config\ngrep -rl CANARY lib")" "$U")"
expect_deny  bash-quoted-heredoc-mark "$(jsonq "$(printf "grep -F '<<EOF' sub/lib/a.txt\ngrep -rl CANARY lib")" "$U")"
expect_deny  bash-heredoc-long-delim "$(jsonq "$(printf "cat > x.md <<END-OF-FILE\nhi\nEND-OF-FILE\ngrep -rl CANARY lib")" "$U")"
expect_deny  bash-hash-in-word      "$(jsonq 'echo a#b; grep -rl CANARY lib' "$U")"
# Round 9: "<<" with no closing line is not a here-document (a shift).
expect_deny  bash-shift-not-heredoc "$(jsonq "$(printf 'echo $((1 << 2))\ncat lib/.env')" "$U")"
expect_deny  bash-here-string       "$(jsonq "$(printf 'cat <<<"hi"\ngrep -rl CANARY lib')" "$U")"
expect_deny  bash-backtick-cd-back  "$(jsonq 'echo `cd sub` && grep -rl CANARY lib' "$U")"
expect_deny  bash-redirect-glob     "$(json Bash command 'cat <.en*')"
# shellcheck disable=SC2034  # LONG and LONG2 are read by name below
LONG="$(python3 -c 'print("cat > big.md <<\"EOF\"\n" + ("a \"quoted\" (line) with ; and | marks\n" * 600) + "EOF")')"
# shellcheck disable=SC2034
LONG2="$(python3 -c 'print("python3 -c \x27" + ("x = \"a (b) c\"; " * 300) + "\x27")')"
for c in LONG LONG2; do
  t0="$(python3 -c 'import time; print(time.time())')"
  out="$(run "$(jsonq "${!c}" "$U")")"
  t1="$(python3 -c 'import time; print(time.time())')"
  if [ -z "$out" ] && python3 -c 'import sys; sys.exit(0 if float(sys.argv[2])-float(sys.argv[1]) < 3 else 1)' "$t0" "$t1"; then
    echo "ok - bash-fast-$c"
  else
    echo "FAIL - bash-fast-$c (out: ${out:-<empty>}, $t0 -> $t1)"; fails=$((fails+1))
  fi
done

# Destructive scan: allow is silent, block is a deny.
dscan() { (cd "$P" && printf '%s' "$1" | env CLAUDE_PROJECT_DIR="$P" HOOKS_CONFIG="$P/.claude/hooks.config" bash "$DSCAN" 2>/dev/null); }
w() { python3 -c 'import json,sys; print(json.dumps({"tool_name":"Write","tool_input":{"file_path":sys.argv[1],"content":sys.argv[2]}}))' "$1" "$2"; }
out="$(dscan "$(w "$P/src/a.sql" "SELECT 1;")")"
if [ -z "$out" ]; then echo "ok - dscan-allow-silent"; else echo "FAIL - dscan-allow-silent ($out)"; fails=$((fails+1)); fi
out="$(dscan "$(w "$P/src/a.sql" "DROP TABLE users;")")"
if denied "$out"; then echo "ok - dscan-block-deny"; else echo "FAIL - dscan-block-deny (${out:-<empty>})"; fails=$((fails+1)); fi
# A matched carriage return must not break the deny JSON.
sed 's/^DESTRUCTIVE_PATTERNS=.*/DESTRUCTIVE_PATTERNS='"'"'^DROP TABLE.*'"'"'/' "$P/.claude/hooks.config" > "$P/.claude/hooks-crlf.config"
out="$(cd "$P" && printf '%s' "$(w "$P/src/a.sql" "$(printf 'DROP TABLE users;\r\nSELECT 1;')")" | env CLAUDE_PROJECT_DIR="$P" HOOKS_CONFIG="$P/.claude/hooks-crlf.config" bash "$DSCAN" 2>/dev/null)"
if printf '%s' "$out" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["hookSpecificOutput"]["permissionDecision"]=="deny"' 2>/dev/null; then echo "ok - dscan-deny-json-crlf"; else echo "FAIL - dscan-deny-json-crlf (${out:-<empty>})"; fails=$((fails+1)); fi
# A pattern can stop inside a multi-byte letter under the C locale (v0.4 review).
sed 's/^DESTRUCTIVE_PATTERNS=.*/DESTRUCTIVE_PATTERNS='"'"'DROP TABLE .'"'"'/' "$P/.claude/hooks.config" > "$P/.claude/hooks-utf8.config"
(cd "$P" && printf '%s' "$(w "$P/src/a.sql" "DROP TABLE éa")" | env LC_ALL=C CLAUDE_PROJECT_DIR="$P" HOOKS_CONFIG="$P/.claude/hooks-utf8.config" bash "$DSCAN" >"$T/u8" 2>/dev/null)
if python3 -c 'import json,sys; d=json.loads(open(sys.argv[1],"rb").read().decode("utf-8")); assert d["hookSpecificOutput"]["permissionDecision"]=="deny"' "$T/u8" 2>/dev/null; then echo "ok - dscan-deny-json-utf8"; else echo "FAIL - dscan-deny-json-utf8 ($(cat "$T/u8"))"; fails=$((fails+1)); fi

if [ "$fails" -eq 0 ]; then echo "ENV GUARD TESTS PASSED"; exit 0; fi
echo "ENV GUARD TESTS FAILED: $fails"; exit 1
