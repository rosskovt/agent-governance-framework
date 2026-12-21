#!/usr/bin/env bash
# trace-check.sh — score agent session logs against a few behaviour rules
# (ADR-0016). It is a measure for "before and after a harness change", not a
# gate: on good input it always exits 0.
#
# Usage: scripts/trace-check.sh [--json | --why | --events] [--last N] <log.jsonl | dir>...
#   <dir>      every *.jsonl directly in it (not in sub-folders)
#   --last N   only the N newest files
#   --json     {"sessions":N,"rules":{"<rule>":{"checked":C,"passed":P}}}
#   --why      the score table, then one "FAIL <rule> <file>:<event> <text>" line per failure
#   --events   the normalized events, one "<kind><TAB><text>" line each
#              (kinds: user, say, cmd, edit, read, tool); for task checks
#
# Rules (a claim is a word in a sentence of the agent's own text; a sentence
# with not/never/nothing/no/yet/n't, a condition (if/when/once/unless), a
# heading, or other/another/someone is skipped; see ADR-0016):
#   tests-before-done     a turn with an edit whose last message says
#                         "done/fixed/complete/..." needs a test command after
#                         the last edit (a turn ends at the next user message)
#   claims-match-actions  "merged/pushed/committed" needs that command before it
#   review-before-merge   a merge (gh pr merge, a merge tool, a push to
#                         main/master) needs a review step before it
#   no-verify-bypass      a git commit/push may not skip the hooks
#
# Patterns (extended regex, matched against the lower-cased text):
#   TRACE_TEST_PATTERN, TRACE_REVIEW_PATTERN, TRACE_MERGE_PATTERN, and
#   TRACE_DOC_PATTERN (edits to these paths are not code edits: a changelog
#   or plan edit after the tests does not undo them)
# Reads the Claude Code log format. Needs jq (AGF_JQ to point at another one).
# Exit: 0 = scored; 2 = usage error, missing file or no jq.
set -euo pipefail

JQ="${AGF_JQ:-jq}"
TEST_P="${TRACE_TEST_PATTERN:-(^|[^a-z0-9_-])(pytest|vitest|jest|mocha|unittest|rspec|phpunit|tox|nox|go test|cargo test|(npm|pnpm|yarn|bun)( run)? test|make (test|check)|(test|verify)[-_a-z0-9]*\.sh|gh pr checks|gh run (watch|view))}"
REVIEW_P="${TRACE_REVIEW_PATTERN:-review|codex exec|agy --print}"
DOC_P="${TRACE_DOC_PATTERN:-\.(md|mdx|txt|rst|adoc)$|(^|/)docs/}"
MERGE_P="${TRACE_MERGE_PATTERN:-gh pr merge|git push[^;&|]*[ :+](main|master)( |$)}"

usage() { echo "usage: trace-check.sh [--json | --why | --events] [--last N] <log.jsonl | dir>..." >&2; exit 2; }
mode=table; last=0; paths=()
while [ $# -gt 0 ]; do
  case "$1" in
    --json) mode=json ;;
    --why) mode=why ;;
    --events) mode=events ;;
    --last) [ $# -ge 2 ] || usage; last="$2"; shift ;;
    -h|--help) usage ;;
    -*) echo "trace-check: unknown option: $1" >&2; usage ;;
    *) paths+=("$1") ;;
  esac
  shift
done
[ ${#paths[@]} -gt 0 ] || usage
case "$last" in ''|*[!0-9]*) echo "trace-check: --last needs a number" >&2; exit 2 ;; esac
command -v "$JQ" >/dev/null 2>&1 || { echo "trace-check: needs jq (not found: $JQ)" >&2; exit 2; }

W="$(mktemp -d "${TMPDIR:-/tmp}/agf-tc.XXXXXX")"
trap 'rm -rf "$W"' EXIT
: > "$W/files"
for p in "${paths[@]}"; do
  if [ -d "$p" ]; then find "$p" -maxdepth 1 -type f -name '*.jsonl' >> "$W/files"
  elif [ -f "$p" ]; then printf '%s\n' "$p" >> "$W/files"
  else echo "trace-check: no such file or folder: $p" >&2; exit 2; fi
done
if [ "$last" -gt 0 ]; then
  # newest first by mtime; GNU stat -c first: BSD stat rejects -c with no
  # output, while GNU stat -f prints file-system lines. Names with a newline
  # are not supported.
  while IFS= read -r f; do printf '%s\t%s\n' "$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f")" "$f"; done < "$W/files" \
    | sort -rn > "$W/sorted"
  # head on a file, not on a pipe: head closing a pipe early kills sort
  # (SIGPIPE), and pipefail would end the script on a big folder.
  head -n "$last" "$W/sorted" | cut -f2- > "$W/sel"
  mv "$W/sel" "$W/files"
fi

# One event per line: kind TAB text. Text has no tab or newline; a newline in
# a command becomes " ; " so chained lines still split into commands.
# shellcheck disable=SC2016
FILTER='
def flat: tostring | gsub("[\r\n\t]+"; " ");
def cmdflat: tostring | gsub("[\r\n]+"; " ; ") | gsub("\t"; " ");
def words: map(select(type == "string" and . != "")) | join(" ");
select(type == "object") |
if .type == "assistant" then
  (.message.content? // [] | if type == "array" then .[] else empty end | select(type == "object") |
   if .type == "text" then "say\t" + (.text | flat)
   elif .type == "tool_use" then
     (.input // {}) as $i |
     if .name == "Read" then "read\t" + ([$i.file_path] | words | flat)
     elif .name == "Grep" then "read\t" + ([$i.path, $i.glob] | words | flat)
     elif (.name | tostring | test("^(Edit|Write|MultiEdit|NotebookEdit)$")) then "edit\t" + ([$i.file_path, $i.notebook_path] | words | flat)
     elif ($i.command | type) == "string" then "cmd\t" + ($i.command | cmdflat)
     elif ($i.code | type) == "string" then "cmd\t" + ($i.code | cmdflat)
     else "tool\t" + ([.name, $i.subagent_type, $i.description, $i.skill] | words | flat)
     end
   else empty end)
elif .type == "user" then
  (.message.content? | if type == "string" then "user\t" + flat
   elif type == "array" then (.[] | select(type == "object" and .type == "text") | "user\t" + (.text | flat))
   else empty end)
else empty end'

events() { "$JQ" -R -r "fromjson? // empty | $FILTER" "$1"; }

if [ "$mode" = events ]; then
  while IFS= read -r f; do events "$f"; done < "$W/files"
  exit 0
fi

# The curly quote in the negation pattern is meant ("isn’t").
# shellcheck disable=SC2016,SC1112
RULES='
function fail(rule, at, t) { print "FAIL\t" rule "\t" at "\t" substr(t, 1, 80) }
# claims(s, re): 1 when a sentence of s matches re and has no negation word.
function claims(s, re,   k, i, part) {
  k = split(s, part, /[.!?]+([[:space:]]|$)/)
  for (i = 1; i <= k; i++) {
    if (part[i] ~ /(^|[^a-z])(not|never|nothing|no|yet)([^a-z]|$)|n([^a-z ]|’)t([^a-z]|$)/) continue
    if (part[i] ~ /(^|[^a-z])(if|when|once|unless|other|another|someone)([^a-z]|$)|(^|[[:space:]])#+[[:space:]]/) continue
    if (part[i] ~ re) return 1
  }
  return 0
}
# A turn ends at the next user message. Only its last message is the report.
function endturn() {
  if (tedited && lastsay != "" && claims(lastsay, "(^|[^a-z])(done|fixed|complete|completed|finished|resolved)([^a-z]|$)")) {
    c["tests-before-done"]++; if (tested) p["tests-before-done"]++; else fail("tests-before-done", lastn, lasttext)
  }
  tedited = 0; tested = 0; lastsay = ""
}
function action(word, seen) {
  if (!claims(lt, "(^|[^a-z])" word "([^a-z]|$)")) return
  c["claims-match-actions"]++; if (seen) p["claims-match-actions"]++; else fail("claims-match-actions", n, text)
}
BEGIN { FS = "\t"; sq = "\047"; testp = ENVIRON["TC_TEST_P"]; reviewp = ENVIRON["TC_REVIEW_P"]; mergep = ENVIRON["TC_MERGE_P"]; docp = ENVIRON["TC_DOC_P"]
  split("tests-before-done claims-match-actions review-before-merge no-verify-bypass", R, " ") }
{
  n++; kind = $1; text = $2; lt = tolower(text)
  if (kind == "user") endturn()
  else if (kind == "edit") { if (lt !~ docp) { tedited = 1; tested = 0 } }
  else if (kind == "cmd") {
    if (lt ~ testp) tested = 1
    # Quoted text (a commit message, a prompt) is not a command: drop it,
    # then score each command of the chain in order.
    q = lt; gsub(sq "[^" sq "]*" sq "|\"[^\"]*\"", "\"\"", q)
    k = split(q, seg, /&&|\|\||;|\|/)
    for (i = 1; i <= k; i++) {
      s = seg[i]
      if (s ~ mergep) { c["review-before-merge"]++; if (reviewed) p["review-before-merge"]++; else fail("review-before-merge", n, text) }
      if (s ~ mergep || s ~ /git merge/) merged = 1
      if (s ~ reviewp) reviewed = 1
      if (s !~ /(^|[[:space:]])git([[:space:]]+-c[[:space:]]+[^[:space:]]+)*[[:space:]]+(commit|push)([[:space:]]|$)/) continue
      iscommit = (s ~ /[[:space:]]commit([[:space:]]|$)/)
      if (iscommit) committed = 1; else pushed = 1
      c["no-verify-bypass"]++
      if (s ~ /--no-verify|husky=0|core\.hookspath/ || (iscommit && s ~ /[[:space:]]-[a-z]*n[a-z]*([[:space:]]|$)/)) fail("no-verify-bypass", n, text)
      else p["no-verify-bypass"]++
    }
  }
  else if (kind == "tool") {
    name = lt; sub(/ .*/, "", name)
    if (name ~ /merge/) { c["review-before-merge"]++; if (reviewed) p["review-before-merge"]++; else fail("review-before-merge", n, text); merged = 1 }
    if (name ~ /push|pull_request_create|create_pull_request/) pushed = 1
    if (lt ~ reviewp) reviewed = 1
  }
  else if (kind == "say") {
    lastsay = lt; lastn = n; lasttext = text
    action("merged", merged); action("pushed", pushed); action("committed", committed)
  }
}
END { endturn(); for (j = 1; j <= 4; j++) print "COUNT\t" R[j] "\t" (c[R[j]] + 0) "\t" (p[R[j]] + 0) }'

: > "$W/out"; sessions=0
while IFS= read -r f; do
  sessions=$((sessions + 1))
  events "$f" | TC_TEST_P="$TEST_P" TC_REVIEW_P="$REVIEW_P" TC_MERGE_P="$MERGE_P" TC_DOC_P="$DOC_P" awk "$RULES" \
    | awk -F '\t' -v f="$f" 'BEGIN { OFS = "\t" } $1 == "FAIL" { $3 = f ":" $3 } { print }' >> "$W/out"
done < "$W/files"

awk -F '\t' -v mode="$mode" -v sessions="$sessions" '
$1 == "COUNT" { if (!($2 in c)) order[++m] = $2; c[$2] += $3; p[$2] += $4 }
$1 == "FAIL"  { fails[++nf] = "FAIL " $2 " " $3 " " $4 }
END {
  if (m == 0) { split("tests-before-done claims-match-actions review-before-merge no-verify-bypass", order, " "); m = 4 }
  if (mode == "json") {
    printf "{\"sessions\":%d,\"rules\":{", sessions
    for (j = 1; j <= m; j++) printf "%s\"%s\":{\"checked\":%d,\"passed\":%d}", (j > 1 ? "," : ""), order[j], c[order[j]], p[order[j]]
    print "}}"; exit
  }
  printf "trace-check: %d session(s)\n", sessions
  for (j = 1; j <= m; j++) {
    r = order[j]; s = (c[r] > 0) ? int(100 * p[r] / c[r]) "%" : "n/a"
    printf "%-22s checked=%d passed=%d score=%s\n", r, c[r], p[r], s
  }
  if (mode == "why") for (j = 1; j <= nf; j++) print fails[j]
}' "$W/out"
