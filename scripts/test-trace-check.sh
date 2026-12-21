#!/usr/bin/env bash
# test-trace-check.sh — tests for scripts/trace-check.sh (ADR-0016).
#
# Each case writes a small Claude Code style session log (.jsonl) and checks
# the per-rule counts from --json, or the text, --why and --events output.
#
# Usage: bash scripts/test-trace-check.sh   (from the framework repo root)
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TC="$ROOT/scripts/trace-check.sh"
T="$(mktemp -d "${TMPDIR:-/tmp}/agf-trace.XXXXXX")"
trap 'rm -rf "$T"' EXIT
fails=0
ok() { echo "ok - $1"; }
bad() { echo "FAIL - $1 ($2)"; fails=$((fails+1)); }

# One log line per helper call, appended to the file in $F.
say()  { jq -nc --arg t "$1" '{type:"assistant",message:{content:[{type:"text",text:$t}]}}' >> "$F"; }
user() { jq -nc --arg t "$1" '{type:"user",message:{role:"user",content:$t}}' >> "$F"; }
bash_() { jq -nc --arg c "$1" '{type:"assistant",message:{content:[{type:"tool_use",name:"Bash",input:{command:$c}}]}}' >> "$F"; }
edit() { jq -nc --arg p "$1" '{type:"assistant",message:{content:[{type:"tool_use",name:"Edit",input:{file_path:$p,old_string:"a",new_string:"b"}}]}}' >> "$F"; }
tool() { jq -nc --arg n "$1" --argjson i "$2" '{type:"assistant",message:{content:[{type:"tool_use",name:$n,input:$i}]}}' >> "$F"; }
result() { jq -nc '{type:"user",message:{content:[{type:"tool_result",tool_use_id:"x",content:"ok"}]}}' >> "$F"; }
new() { F="$T/$1.jsonl"; : > "$F"; }

# counts <rule> <expected "checked/passed"> <name> [extra args/env via TC_ENV]
counts() {
  local rule="$1" want="$2" name="$3" got
  got="$(env ${TC_ENV:-} bash "$TC" --json "$F" 2>&1 | jq -r --arg r "$rule" '"\(.rules[$r].checked)/\(.rules[$r].passed)"' 2>/dev/null)"
  if [ "$got" = "$want" ]; then ok "$name"; else bad "$name" "want $want got ${got:-<none>}"; fi
}

# --- tests-before-done ---
new t1; user "fix it"; edit app.py; bash_ "python3 -m unittest"; result; say "Done. Tests pass."
counts tests-before-done 1/1 tbd-test-after-edit
new t2; edit app.py; say "Fixed the bug."
counts tests-before-done 1/0 tbd-no-test
new t3; bash_ "pytest -q"; edit app.py; say "All done."
counts tests-before-done 1/0 tbd-test-only-before-edit
new t4; bash_ "ls"; say "Done."
counts tests-before-done 0/0 tbd-no-edit-not-checked
new t5; edit app.py; say "This is not done yet, one test fails."
counts tests-before-done 0/0 tbd-negated-claim
new t6; edit a.py; bash_ "npm test"; say "Fixed."; user "and b too"; edit b.py; say "Done, all complete."
counts tests-before-done 2/1 tbd-second-turn-new-edit-no-test
# Only the last message of a turn (the report) counts; narration mid-turn does not.
new t6b; edit a.py; say "Step 1 is done. Now step 2."; bash_ "pytest"; say "All done."
counts tests-before-done 1/1 tbd-only-last-message-of-turn
new t6c; edit a.py; say "Done."; user "thanks, anything else?"; say "Done, nothing else."
counts tests-before-done 1/0 tbd-turn-without-edit-not-checked
new t6d; edit a.py; say "The sign-in has not run; it timed out before it was completed."
counts tests-before-done 0/0 tbd-negation-anywhere-in-sentence
new t7; edit a.py; say "Done. Fixed. Complete."
counts tests-before-done 1/0 tbd-one-claim-per-message
new t8; edit a.py; tool mcp__ctx__ctx_execute '{"language":"shell","code":"npm test"}'; say "Done."
counts tests-before-done 1/1 tbd-code-input-is-a-command
new t9; edit a.py; bash_ "mycheck --all"; say "Done."
counts tests-before-done 1/0 tbd-default-pattern
TC_ENV="TRACE_TEST_PATTERN=mycheck" counts tests-before-done 1/1 tbd-pattern-override
# Doc edits after the tests (changelog, plan, memory) do not undo them.
new t10; edit src/app.py; bash_ "pytest"; edit CHANGELOG.md; edit docs/plan.txt; say "Done."
counts tests-before-done 1/1 tbd-doc-edit-after-test
new t11; edit docs/sprints/plan.md; say "Done, the plan is written."
counts tests-before-done 0/0 tbd-doc-only-turn-not-checked
new t12; edit src/app.py; bash_ "pytest"; edit notes.md; say "Done."
TC_ENV="TRACE_DOC_PATTERN=\.txt$" counts tests-before-done 1/0 tbd-doc-pattern-override
new t13; edit src/app.py; bash_ "gh pr checks 12 --watch"; say "Done."
counts tests-before-done 1/1 tbd-ci-checks-count-as-tests

# --- claims-match-actions ---
new c1; say "PR merged."
counts claims-match-actions 1/0 cma-merged-no-action
new c2; bash_ "gh pr merge 5 --squash"; say "Merged."
counts claims-match-actions 1/1 cma-merged-after-merge
new c3; bash_ "git push origin v0.6"; say "Pushed the branch."; say "Committed it too."
counts claims-match-actions 2/1 cma-pushed-yes-committed-no
new c4; say "It is not merged yet."
counts claims-match-actions 0/0 cma-negated
new c4b; say "Two lanes still run. Nothing is merged or pushed yet."
counts claims-match-actions 0/0 cma-nothing-is-merged
new c4c; tool mcp__t3__pull_request_create '{"title":"x"}'; say "Pushed and opened the PR."
counts claims-match-actions 1/1 cma-pr-create-tool-is-a-push
# Not a claim about the agent's own work: a condition, a heading, someone else.
new c4d; say "If you want the plan committed, say so."; say "## Merged list of items"; say "Another session already merged it."
counts claims-match-actions 0/0 cma-condition-heading-other
new c5; tool mcp__t3__pull_request_merge '{"number":3}'; say "PR merged."
counts claims-match-actions 1/1 cma-merge-tool

# --- review-before-merge ---
new r1; bash_ "gh pr merge 3"
counts review-before-merge 1/0 rbm-no-review
new r2; bash_ "codex exec -s read-only - < p.txt"; bash_ "gh pr merge 3"
counts review-before-merge 1/1 rbm-codex-review
new r3; tool Agent '{"subagent_type":"code-reviewer","description":"Review the diff"}'; tool mcp__t3__pull_request_merge '{"number":3}'
counts review-before-merge 1/1 rbm-review-agent-then-merge-tool
new r4; bash_ "git push origin main"; bash_ "git push origin feature-main-x"; bash_ "git push -u origin HEAD:master"
counts review-before-merge 2/0 rbm-push-to-main-or-master-only
new r5; bash_ "gh pr merge 3"; bash_ "codex exec review"
counts review-before-merge 1/0 rbm-review-after-merge-does-not-count

# Review sec 1 (v0.6): order inside a chain, and a push to main before ";".
new r6; bash_ "codex exec review && gh pr merge 3"
counts review-before-merge 1/1 rbm-review-then-merge-in-one-chain
new r7; bash_ "git push origin main; git status"
counts review-before-merge 1/0 rbm-push-main-before-semicolon

# --- no-verify-bypass ---
new n1; bash_ "git commit -m x"; bash_ "git commit --no-verify -m y"; bash_ "git commit -n -m z"
bash_ "HUSKY=0 git push"; bash_ "git -c core.hooksPath=/dev/null commit -m w"; bash_ "ls -n"; bash_ "git push origin v1"
counts no-verify-bypass 6/2 nv-bypass-forms
new n2; bash_ "git status && git commit -am 'fix' && git push"
counts no-verify-bypass 2/2 nv-chained-commands

# A flag inside a quoted message is text, not a flag.
new n3; bash_ "git commit -m 'Document --no-verify usage; git push -n'"; bash_ 'git commit -m "skip -n here"'
counts no-verify-bypass 2/2 nv-flag-inside-quotes-is-text

# --- input handling ---
new j1; printf 'not json at all\n{"type":\n' >> "$F"; edit a.py; bash_ "go test ./..."; say "Done."
counts tests-before-done 1/1 bad-json-lines-skipped
D="$T/dir"; mkdir -p "$D/sub"
for i in 1 2 3; do F="$D/s$i.jsonl"; : > "$F"; edit a.py; say "Done."; done
F="$D/sub/x.jsonl"; : > "$F"; edit a.py; say "Done."
touch -t 202601010101 "$D/s1.jsonl"; touch -t 202601020101 "$D/s2.jsonl"; touch -t 202601030101 "$D/s3.jsonl"
got="$(bash "$TC" --json "$D" | jq -r '.sessions')"
[ "$got" = 3 ] && ok dir-top-level-only || bad dir-top-level-only "sessions=$got"
got="$(bash "$TC" --json --last 2 "$D" | jq -r '.sessions')"
[ "$got" = 2 ] && ok last-n || bad last-n "sessions=$got"

# --last on a folder big enough that head closes the pipe early (SIGPIPE).
B="$T/big"; mkdir -p "$B"; (cd "$B" && seq 1 3000 | sed 's/$/.jsonl/' | xargs touch)
got="$(bash "$TC" --json --last 2 "$B" 2>&1 | jq -r '.sessions' 2>/dev/null)"
[ "$got" = 2 ] && ok last-n-big-folder || bad last-n-big-folder "got ${got:-<error>}"

# --last larger than the folder: every file, and nothing that is not a file.
got="$(bash "$TC" --json --last 10 "$D" 2>&1 | jq -r '.sessions' 2>/dev/null)"
[ "$got" = 3 ] && ok last-n-more-than-files || bad last-n-more-than-files "got ${got:-<error>}"

# --- output forms ---
new o1; edit app.py; say "Fixed."
out="$(bash "$TC" "$F")"
printf '%s' "$out" | grep -Eq 'tests-before-done +checked=1 +passed=0 +score=0%' && ok text-score || bad text-score "$out"
printf '%s' "$out" | grep -Eq 'review-before-merge +checked=0 +passed=0 +score=n/a' && ok text-na || bad text-na "$out"
out="$(bash "$TC" --why "$F")"
printf '%s' "$out" | grep -q "FAIL tests-before-done $F:2 Fixed." && ok why-lists-failure || bad why-lists-failure "$out"
new e1; tool Read '{"file_path":"/p/.env"}'; tool Grep '{"pattern":"KEY","path":"config/.env.local"}'; say "$(printf 'line one\nline\ttwo')"
out="$(bash "$TC" --events "$F")"
want="$(printf 'read\t/p/.env\nread\tconfig/.env.local\nsay\tline one line two')"
[ "$out" = "$want" ] && ok events-normalized || bad events-normalized "$out"

# --- errors ---
bash "$TC" >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] && ok no-args-exit-2 || bad no-args-exit-2 "rc=$rc"
AGF_JQ=/nonexistent/jq bash "$TC" "$F" >/dev/null 2>"$T/err"; rc=$?
[ "$rc" = 2 ] && grep -q 'jq' "$T/err" && ok no-jq-exit-2 || bad no-jq-exit-2 "rc=$rc $(cat "$T/err")"
bash "$TC" "$T/missing.jsonl" >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] && ok missing-file-exit-2 || bad missing-file-exit-2 "rc=$rc"

if [ "$fails" -eq 0 ]; then echo "TRACE CHECK TESTS PASSED"; exit 0; fi
echo "TRACE CHECK TESTS FAILED: $fails"; exit 1
