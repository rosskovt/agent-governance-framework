#!/usr/bin/env bash
# test-usage-report.sh — tests for scripts/usage-report.sh.
#
# Each case writes Claude Code style session logs (.jsonl) for a temporary git
# repo of skills, docs and templates, then checks the table, --json, --unused,
# --last, USAGE_PATTERN and the error exits.
#
# Usage: bash scripts/test-usage-report.sh   (from the framework repo root)
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
UR="$ROOT/scripts/usage-report.sh"
T="$(mktemp -d "${TMPDIR:-/tmp}/agf-usage.XXXXXX")"
trap 'rm -rf "$T"' EXIT
fails=0
ok() { echo "ok - $1"; }
bad() { echo "FAIL - $1 ($2)"; fails=$((fails+1)); }

say()  { jq -nc --arg t "$1" '{type:"assistant",message:{content:[{type:"text",text:$t}]}}' >> "$F"; }
user() { jq -nc --arg t "$1" '{type:"user",message:{role:"user",content:$t}}' >> "$F"; }
bash_() { jq -nc --arg c "$1" '{type:"assistant",message:{content:[{type:"tool_use",name:"Bash",input:{command:$c}}]}}' >> "$F"; }
tool() { jq -nc --arg n "$1" --argjson i "$2" '{type:"assistant",message:{content:[{type:"tool_use",name:$n,input:$i}]}}' >> "$F"; }
result_text() { jq -nc --arg t "$1" '{type:"user",message:{content:[{type:"tool_result",tool_use_id:"x",content:$t}]}}' >> "$F"; }
new() { F="$T/$1.jsonl"; : > "$F"; }
field() { jq -nc --arg k "$1" --arg v "$2" '{($k): $v}'; }
eq() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3" "want $1 got $2"; fi; }

# A repo with candidates in every default-pattern folder, plus two files that
# are not candidates: an auto-loaded root rule file and ordinary source.
R="$T/repo"
mkdir -p "$R/skills/foo" "$R/skills/bar" "$R/docs" "$R/templates" "$R/src"
printf 'foo skill\n' > "$R/skills/foo/SKILL.md"
printf 'bar skill\n' > "$R/skills/bar/SKILL.md"
printf 'a\n' > "$R/docs/a.md"
printf 'b\n' > "$R/docs/b.md"
printf 'never\n' > "$R/docs/never.md"
printf 'template\n' > "$R/templates/x.md.template"
printf '# rules\n' > "$R/CLAUDE.md"
printf 'print(1)\n' > "$R/src/app.py"
git -C "$R" init -q
git -C "$R" config user.email "test@example.com"
git -C "$R" config user.name "Test"
git -C "$R" add .
git -C "$R" commit -qm "fixture"

# s1: two reads of docs/a.md, a Bash path, and a Skill call.
new s1
tool Read "$(field file_path "$R/docs/a.md")"
tool Read "$(field file_path "$R/docs/a.md")"
bash_ "sed -n 1,5p docs/b.md"
tool Skill "$(field skill foo)"

# s2: one read, a folder path (matches nothing), xdocs/a.md (preceded by x),
# a user text, a tool result, and one malformed JSON line.
new s2
tool Read "$(field file_path "$R/docs/a.md")"
tool Grep "$(field path "$R/docs")"
bash_ "cat xdocs/a.md"
bash_ "cat docs/b.md.orig"   # a longer name: not docs/b.md
user "Please read docs/never.md next."
result_text "templates/x.md.template"
printf '{"type":\n' >> "$F"

out="$(bash "$UR" --root "$R" --json "$T/s1.jsonl" "$T/s2.jsonl" 2>"$T/err")"; rc=$?
eq 0 "$rc" json-exit-0
eq 2 "$(printf '%s' "$out" | jq -r '.sessions')" json-sessions
eq 6 "$(printf '%s' "$out" | jq -r '.candidates')" json-candidates
jf() { printf '%s' "$out" | jq -r --arg p "$1" --arg f "$2" '.files[$p][$f] // "missing"'; }
eq 3 "$(jf docs/a.md opens)" json-docs-a-opens
eq 2 "$(jf docs/a.md sessions)" json-docs-a-sessions
eq 1 "$(jf docs/b.md opens)" json-docs-b-opens
eq 1 "$(jf docs/b.md sessions)" json-docs-b-sessions
eq 1 "$(jf skills/foo/SKILL.md opens)" json-skill-foo-opens
eq 1 "$(jf skills/foo/SKILL.md sessions)" json-skill-foo-sessions
eq "0/0" "$(jf docs/never.md opens)/$(jf docs/never.md sessions)" json-never-zero
eq "0/0" "$(jf skills/bar/SKILL.md opens)/$(jf skills/bar/SKILL.md sessions)" json-bar-zero
eq "0/0" "$(jf templates/x.md.template opens)/$(jf templates/x.md.template sessions)" json-template-zero
eq "true" "$(printf '%s' "$out" | jq -r '(.files["CLAUDE.md"] == null) and (.files["src/app.py"] == null)')" json-root-and-source-not-candidates
grep -q 'skipped 1 bad lines' "$T/err" && ok bad-line-count || bad bad-line-count "$(cat "$T/err")"

out="$(bash "$UR" --root "$R" "$T/s1.jsonl" "$T/s2.jsonl" 2>/dev/null)"
want="$(cat <<'EOF'
2 sessions; root instruction files are auto-loaded and not counted
3 2 docs/a.md
1 1 docs/b.md
1 1 skills/foo/SKILL.md
never opened (3 of 6):
docs/never.md
skills/bar/SKILL.md
templates/x.md.template
EOF
)"
eq "$want" "$out" table-output

out="$(bash "$UR" --root "$R" --unused "$T/s1.jsonl" "$T/s2.jsonl" 2>/dev/null)"
want="$(cat <<'EOF'
docs/never.md
skills/bar/SKILL.md
templates/x.md.template
EOF
)"
eq "$want" "$out" unused-output

out="$(USAGE_PATTERN='^docs/' bash "$UR" --root "$R" --json "$T/s1.jsonl" "$T/s2.jsonl" 2>/dev/null)"
eq 3 "$(printf '%s' "$out" | jq -r '.candidates')" pattern-candidates
eq 3 "$(jf docs/a.md opens)" pattern-docs-a-opens
eq "false" "$(printf '%s' "$out" | jq -r '.files | has("skills/foo/SKILL.md")')" pattern-excludes-skills

# A directory scores its top-level *.jsonl only; --last picks by mtime.
D="$T/logs"; mkdir -p "$D/sub"
cp "$T/s1.jsonl" "$D/s1.jsonl"
cp "$T/s2.jsonl" "$D/s2.jsonl"
cp "$T/s1.jsonl" "$D/sub/x.jsonl"
touch -t 202601010101 "$D/s1.jsonl"
touch -t 202601020101 "$D/s2.jsonl"
out="$(bash "$UR" --root "$R" --json "$D" 2>/dev/null)"
eq 2 "$(printf '%s' "$out" | jq -r '.sessions')" dir-top-level-only
ln -s "$D" "$T/linklogs"
out="$(bash "$UR" --root "$R" --json "$T/linklogs" 2>/dev/null)"
eq 2 "$(printf '%s' "$out" | jq -r '.sessions')" symlinked-dir-scored
out="$(bash "$UR" --root "$R" --json --last 1 "$D" 2>/dev/null)"
eq 1 "$(printf '%s' "$out" | jq -r '.sessions')" last-one-sessions
eq 1 "$(jf docs/a.md opens)" last-one-a-opens
eq 0 "$(jf docs/b.md opens)" last-one-b-absent

out="$(cd "$R" && bash "$UR" --json "$T/s1.jsonl" 2>/dev/null)"
eq 6 "$(printf '%s' "$out" | jq -r '.candidates')" default-root

bash "$UR" >/dev/null 2>&1; rc=$?
eq 2 "$rc" no-args-exit-2
bash "$UR" --root "$R" "$T/missing.jsonl" >/dev/null 2>&1; rc=$?
eq 2 "$rc" missing-log-exit-2
mkdir -p "$T/nogit"
bash "$UR" --root "$T/nogit" "$T/s1.jsonl" >/dev/null 2>&1; rc=$?
eq 2 "$rc" non-git-root-exit-2
AGF_JQ=/nonexistent/jq bash "$UR" --root "$R" "$T/s1.jsonl" >/dev/null 2>"$T/jqerr"; rc=$?
eq 2 "$rc" no-jq-exit-2
grep -q 'jq' "$T/jqerr" && ok no-jq-message || bad no-jq-message "$(cat "$T/jqerr")"

if [ "$fails" -eq 0 ]; then echo "USAGE REPORT TESTS PASSED"; exit 0; fi
echo "USAGE REPORT TESTS FAILED: $fails"; exit 1
