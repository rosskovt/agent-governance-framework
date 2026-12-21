#!/usr/bin/env bash
# test-gates.sh — regression tests for the framework's machine checks: the two
# sanitization gates and the closeout Review section.
#
# Builds disposable git repos in mktemp -d from this working tree's tracked
# files (scripts/banlist.private excluded), so the result does not depend on
# whether the changes are committed, and runs positive and negative cases.
# Never touches this repo and never reads the real scripts/banlist.private.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
SRC=$PWD
TMPROOT="${TMPDIR:-/tmp}"
TMPROOT="${TMPROOT%/}"
WORK=$(mktemp -d "$TMPROOT/agf-gates.XXXXXX") || { echo "cannot create temp dir" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT

PASS=0
FAIL=0

ok() { PASS=$((PASS + 1)); echo "  PASS: $1"; }
bad() { FAIL=$((FAIL + 1)); echo "  FAIL: $1" >&2; }

make_repo() {
  local name=$1
  REPO="$WORK/$name"
  mkdir -p "$REPO" || { echo "setup: mkdir $name failed" >&2; exit 1; }
  if ! ( cd "$SRC" && git ls-files -- . ':!scripts/banlist.private' \
           | tar -cf - -T - | tar -xf - -C "$REPO" ); then
    echo "setup: copy of the tracked working tree failed" >&2
    exit 1
  fi
  if ! ( cd "$REPO" && git init -q -b main && git add -A &&
         git -c user.name=gate-test -c user.email=gate-test@example.com commit -q -m init ); then
    echo "setup: git init/commit in $name failed" >&2
    exit 1
  fi
}

commit_banlist() {
  local repo=$1; shift
  printf '%s\n' "$@" > "$repo/scripts/banlist.private"
  if ! ( cd "$repo" && git add -f scripts/banlist.private &&
         git -c user.name=gate-test -c user.email=gate-test@example.com commit -q -m 'test ban-list' ); then
    echo "setup: committing test ban-list failed" >&2
    exit 1
  fi
}

commit_all() {
  local repo=$1 msg=${2:-change}
  if ! ( cd "$repo" && git add -A &&
         git -c user.name=gate-test -c user.email=gate-test@example.com commit -q -m "$msg" ); then
    echo "setup: commit in $repo failed" >&2
    exit 1
  fi
}

verify_case() {
  local name=$1 repo=$2 list=$3 want=$4 verified=$5
  local out="$WORK/$name.log" status=0 why=""
  FRAMEWORK_PRIVATE_BANLIST="$list" bash "$repo/scripts/verify-framework.sh" >"$out" 2>&1 || status=$?
  if [[ $status -ne $want ]]; then
    why="exit $status, want $want"
  fi
  if [[ "$verified" == "yes" ]]; then
    if ! grep -q 'FRAMEWORK VERIFIED' "$out"; then
      why="${why:+$why; }missing FRAMEWORK VERIFIED"
    fi
  else
    if grep -q 'FRAMEWORK VERIFIED' "$out"; then
      why="${why:+$why; }printed FRAMEWORK VERIFIED"
    fi
  fi
  if [[ -z "$why" ]]; then
    ok "$name"
  else
    bad "$name ($why)"
  fi
}

export_case() {
  local name=$1 repo=$2 target=$3 want=$4 mode=$5
  local out="$WORK/$name.log" status=0 why=""
  ( cd "$repo" && bash scripts/export-public.sh HEAD "$target" ) >"$out" 2>&1 || status=$?
  if [[ $status -ne $want ]]; then
    why="exit $status, want $want"
  fi
  if [[ "$mode" == "refused" ]]; then
    if ! grep -q 'REFUSED' "$out"; then
      why="${why:+$why; }no REFUSED"
    fi
  else
    if ! grep -qF '[export-public] OK' "$out"; then
      why="${why:+$why; }no export OK"
    fi
  fi
  if [[ -z "$why" ]]; then
    ok "$name"
  else
    bad "$name ($why)"
  fi
}

BWORD=$(printf 'zz%szz' banned)
# Built from parts: this file ships too, so a whole plan path in it would itself
# be a dangling reference.
SPRINT_DAY=2026-01-02
SPRINT_SLUG=secret-plan
SPRINT_SUFFIX=.md
SPRINT_NAME="$SPRINT_DAY-$SPRINT_SLUG$SPRINT_SUFFIX"
SPRINT_PATH="docs/sprints/$SPRINT_NAME"
NESTED_DIR=nested
NESTED_NAME="x$SPRINT_SUFFIX"
NESTED_PATH="docs/sprints/$NESTED_DIR/$NESTED_NAME"
printf '%s\n' "$BWORD" > "$WORK/ban-ok"
AGF_URL=$(sed -nE 's#^AGF_URL="([^"]*)"$#\1#p' "$SRC/get.sh")
OWNER=${AGF_URL#https://github.com/}
OWNER=${OWNER%%/*}
printf '%s\n' "$OWNER" > "$WORK/ban-owner"
printf '%s\n' 'a(' > "$WORK/ban-bad"
printf '%s\n' '(a' 'b)' > "$WORK/ban-split"

echo "verify-framework.sh"

make_repo c1
verify_case "case 1 clean tree" "$REPO" "$WORK/ban-ok" 0 yes

make_repo c2
printf '%s\n' "Canonical: https://raw.githubusercontent.com/$OWNER/agent-governance-framework/v0.6.0/get.sh" >> "$REPO/README.md"
verify_case "case 2 canonical raw URL is allowed" "$REPO" "$WORK/ban-ok" 0 yes
verify_case "case 4b canonical URL with owner ban-word" "$REPO" "$WORK/ban-owner" 0 yes

make_repo c3
sed 's#^AGF_URL=".*"$#AGF_URL="https://github.com/someowner/agent-governance-framework"#' "$REPO/get.sh" > "$REPO/get.sh.new"
mv "$REPO/get.sh.new" "$REPO/get.sh"
verify_case "case 3 changed AGF_URL owner fails" "$REPO" "$WORK/ban-ok" 1 no

make_repo c4
printf '%s\n' "Dev: https://github.com/$OWNER/agent-governance-framework-dev" >> "$REPO/README.md"
verify_case "case 4 private -dev URL is scanned" "$REPO" "$WORK/ban-owner" 1 no

make_repo c5
printf '%s\n' "Both: $AGF_URL and $BWORD" >> "$REPO/README.md"
verify_case "case 5 allowed URL plus banned word fails" "$REPO" "$WORK/ban-ok" 1 no

make_repo c6
verify_case "case 6 malformed ban-list fails closed" "$REPO" "$WORK/ban-bad" 1 no

make_repo c9
verify_case "case 9 split invalid entries fail closed" "$REPO" "$WORK/ban-split" 1 no

make_repo c10
printf 'caf\xe9 %s\n' "$BWORD" > "$REPO/notes.md"
commit_all "$REPO"
verify_case "case 10 non-UTF-8 byte does not hide a hit" "$REPO" "$WORK/ban-ok" 1 no

make_repo c11
printf 'caf\xe9 gpt-%s\n' 4 > "$REPO/a-bytes.md"
printf '%s\n' "$BWORD" > "$REPO/z-banned.md"
commit_all "$REPO"
verify_case "case 11 later hit after a non-UTF-8 file still fails" "$REPO" "$WORK/ban-ok" 1 no

echo "export-public.sh"

make_repo c7
commit_banlist "$REPO" 'a('
export_case "case 7 export refuses malformed ban-list" "$REPO" "$WORK/out7" 1 refused

make_repo c8
commit_banlist "$REPO" "$BWORD"
# Even a force-added local handoff must not cross the export boundary.
printf 'private' > "$REPO/AGF-private-handoff.md"
printf 'private' > "$REPO/AGF-story-example.md"
git -C "$REPO" add -f AGF-private-handoff.md AGF-story-example.md
commit_all "$REPO"
export_case "case 8 clean export succeeds" "$REPO" "$WORK/out8" 0 ok
if [[ -e "$WORK/out8/AGF-private-handoff.md" || -e "$WORK/out8/AGF-story-example.md" ]]; then
  echo "FAIL: private handoff or story in export" >&2
  exit 1
fi

make_repo c9x
commit_banlist "$REPO" '(a' 'b)'
export_case "case 9 export refuses split invalid entries" "$REPO" "$WORK/out9" 1 refused

make_repo c10x
printf 'caf\xe9 %s\n' "$BWORD" > "$REPO/notes.md"
commit_all "$REPO"
commit_banlist "$REPO" "$BWORD"
export_case "case 10 export refuses a non-UTF-8 tree" "$REPO" "$WORK/out10" 1 refused

make_repo c11x
printf 'caf\xe9 gpt-%s\n' 4 > "$REPO/a-bytes.md"
printf '%s\n' "$BWORD" > "$REPO/z-banned.md"
commit_all "$REPO"
commit_banlist "$REPO" "$BWORD"
export_case "case 11 export refuses a later hit after a non-UTF-8 file" "$REPO" "$WORK/out11" 1 refused

# Scans use LC_ALL=C, where -i folds ASCII only: a non-ASCII entry is refused.
NONASCII=$(printf 'caf\303\251%s' "$BWORD")
printf '%s\n' "$NONASCII" > "$WORK/ban-nonascii"
make_repo c12
verify_case "case 12 non-ASCII ban-list entry fails closed" "$REPO" "$WORK/ban-nonascii" 1 no
make_repo c12x
commit_banlist "$REPO" "$NONASCII"
export_case "case 12 export refuses a non-ASCII ban-list entry" "$REPO" "$WORK/out12" 1 refused

make_repo s1
mkdir -p "$REPO/docs/sprints/$NESTED_DIR" "$REPO/docs/reports"
printf '# Secret plan\n' > "$REPO/$SPRINT_PATH"
printf '# Nested notes\n' > "$REPO/$NESTED_PATH"
printf '# private\n' > "$REPO/docs/agf-Private-notes.md"
printf '# story\n' > "$REPO/docs/reports/AGF-story-x.md"
printf '# handoff\n' > "$REPO/AGF-private-handoff.md"
# A common name is also in ordinary docs: that alone is not a reference.
printf '# index\n' > "$REPO/${SPRINT_PATH%/*}/README$SPRINT_SUFFIX"
printf '# story\n' > "$REPO/AGF-story-example.md"
commit_all "$REPO" sprint-and-private
commit_banlist "$REPO" "$BWORD"
export_case "case 13 export drops sprint plans and private files" "$REPO" "$WORK/out13" 0 ok
for p in docs/sprints "$SPRINT_PATH" "$NESTED_PATH" \
         docs/agf-Private-notes.md docs/reports/AGF-story-x.md \
         AGF-private-handoff.md AGF-story-example.md; do
  [[ ! -e "$WORK/out13/$p" ]] && ok "case 13 absent: $p" || bad "case 13 still present: $p"
done
history_names=$(git -C "$WORK/out13" log --all --name-only --format=)
if grep -Eiq 'docs/sprints|AGF-(private|story)' <<<"$history_names"; then
  bad "case 13 private path in git history"
else
  ok "case 13 private paths absent from git history"
fi
[[ -f "$WORK/out13/templates/sprints/draft-plan.md.template" ]] \
  && ok "case 13 templates/sprints shipped" || bad "case 13 templates/sprints missing"
[[ -f "$REPO/$SPRINT_PATH" && -f "$REPO/$NESTED_PATH" \
   && -f "$REPO/docs/agf-Private-notes.md" && -f "$REPO/AGF-private-handoff.md" ]] \
  && ok "case 13 private source files stayed put" || bad "case 13 source files were removed"

make_repo s2
mkdir -p "$REPO/docs/sprints"
printf '# Secret plan\n' > "$REPO/$SPRINT_PATH"
printf '\nSee %s for the plan.\n' "$SPRINT_PATH" >> "$REPO/README.md"
commit_all "$REPO" dangling-reference
commit_banlist "$REPO" "$BWORD"
export_case "case 14 export refuses a dangling sprint reference" "$REPO" "$WORK/out14" 1 refused
make_repo s3
mkdir -p "$REPO/docs/sprints"
printf '# Secret plan\n' > "$REPO/$SPRINT_PATH"
printf '\nSee the plan %s.\n' "$SPRINT_NAME" >> "$REPO/README.md"
commit_all "$REPO" bare-name-reference
commit_banlist "$REPO" "$BWORD"
export_case "case 15 export refuses a bare dated plan name" "$REPO" "$WORK/out15" 1 refused
grep -qF 'README.md' "$WORK/case 14 export refuses a dangling sprint reference.log" \
  && ok "case 14 names the exported file" || bad "case 14 did not name README.md"
[[ -f "$REPO/$SPRINT_PATH" ]] \
  && ok "case 14 private source stayed put" || bad "case 14 source file was removed"

echo "verify-closeout.sh — Review section"

make_repo c13
mkdir -p "$REPO/tests"
printf 'x\n' > "$REPO/tests/test_placeholder.py"
commit_all "$REPO" red
CRED=$( cd "$REPO" && git rev-parse HEAD )
printf 'x\n' > "$REPO/change.txt"
commit_all "$REPO" green
CGREEN=$( cd "$REPO" && git rev-parse HEAD )
CREPO=$REPO

closeout_fixture() { # closeout_fixture <file> <review-block> [omit-review]
  local f=$1 review=$2 mode=${3:-}
  {
    printf '# Closeout\n\n## TDD Evidence\n\n'
    printf '| Task | Red commit | Fix commit | Delta | First failing output |\n'
    printf '|---|---|---|---|---|\n'
    printf '| t | `%s` | `%s` | one file | `assert` |\n\n' "$CRED" "$CGREEN"
    if [[ "$mode" != omit-review ]]; then
      printf '## Review\n\n%s\n\n' "$review"
    fi
    printf '## Deviations from plan\n\nnone\n'
  } > "$f"
}

review_case() { # review_case <name> <file> <want-exit> <want-text>
  local name=$1 f=$2 want=$3 want_text=$4
  local out="$WORK/$name.log" status=0 why=""
  ( cd "$CREPO" && bash scripts/verify-closeout.sh "$f" ) > "$out" 2>&1 || status=$?
  [[ $status -ne $want ]] && why="exit $status, want $want"
  if [[ -n "$want_text" ]] && ! grep -qF -- "$want_text" "$out"; then
    why="${why:+$why; }missing '$want_text'"
  fi
  if [[ -z "$why" ]]; then ok "$name"; else bad "$name ($why)"; fi
}

closeout_fixture "$WORK/rv-pass0.md" $'Author: alice\nReviewers: 0 — docs only, no code'
review_case "review pass 0" "$WORK/rv-pass0.md" 0 "ok: reviewers 0"
closeout_fixture "$WORK/rv-pass1.md" $'Author: alice\nReviewers: 1 – bob'
review_case "review pass 1" "$WORK/rv-pass1.md" 0 "ok: reviewers 1"
closeout_fixture "$WORK/rv-pass2.md" $'Author: alice\nReviewers: 2 - bob + carol'
review_case "review pass 2" "$WORK/rv-pass2.md" 0 "ok: reviewers 2"

closeout_fixture "$WORK/rv-missing.md" $'Author: alice\nReviewers: 1 — bob' omit-review
review_case "review fails without the section" "$WORK/rv-missing.md" 1 "FAIL: missing '## Review'"
closeout_fixture "$WORK/rv-noauthor.md" $'Reviewers: 1 — bob'
review_case "review fails without Author" "$WORK/rv-noauthor.md" 1 "FAIL: '## Review' has no Author: line"
closeout_fixture "$WORK/rv-noreviewers.md" $'Author: alice'
review_case "review fails without Reviewers" "$WORK/rv-noreviewers.md" 1 "FAIL: '## Review' has no Reviewers: line"
closeout_fixture "$WORK/rv-authorph.md" $'Author: {{EXECUTOR}}\nReviewers: 1 — bob'
review_case "review fails on an Author placeholder" "$WORK/rv-authorph.md" 1 "FAIL: Author: still has a placeholder"
closeout_fixture "$WORK/rv-reviewersph.md" $'Author: alice\nReviewers: {{N}} — bob'
review_case "review fails on a Reviewers placeholder" "$WORK/rv-reviewersph.md" 1 "FAIL: Reviewers: still has a placeholder"
closeout_fixture "$WORK/rv-form.md" $'Author: alice\nReviewers: 0 — <reason>'
review_case "review fails on a copied form" "$WORK/rv-form.md" 1 "FAIL: Reviewers: still has a placeholder"
closeout_fixture "$WORK/rv-count3.md" $'Author: alice\nReviewers: 3 — bob + carol + dave'
review_case "review fails on count 3" "$WORK/rv-count3.md" 1 "FAIL: Reviewers count '3' is not 0, 1 or 2"
closeout_fixture "$WORK/rv-zero.md" $'Author: alice\nReviewers: 0 —'
review_case "review fails on 0 without a reason" "$WORK/rv-zero.md" 1 "FAIL: Reviewers 0 needs a reason after the separator"
closeout_fixture "$WORK/rv-names.md" $'Author: alice\nReviewers: 1 — bob + carol'
review_case "review fails on a name-count mismatch" "$WORK/rv-names.md" 1 "FAIL: Reviewers 1 has 2 name(s), expected 1"
closeout_fixture "$WORK/rv-dupe.md" $'Author: alice\nReviewers: 2 — bob + Bob'
review_case "review fails on repeated names" "$WORK/rv-dupe.md" 1 "FAIL: reviewer 'bob' is listed twice"
closeout_fixture "$WORK/rv-self.md" $'Author: Alice\nReviewers: 1 —   alice'
review_case "review fails when the reviewer is the author" "$WORK/rv-self.md" 1 "FAIL: reviewer 'alice' is the author"
F3='```'
closeout_fixture "$WORK/rv-hint.md" $'Author: alice\nReviewers: 0 — <names or reason>'
review_case "review fails on the copied hint" "$WORK/rv-hint.md" 1 "FAIL: Reviewers: still has a placeholder"
closeout_fixture "$WORK/rv-fence.md" "$F3"$'markdown\n## Review\nAuthor: alice\nReviewers: 1 — bob\n'"$F3"$'\nAuthor: alice\nReviewers: 1 — alice'
review_case "review ignores lines inside a code fence" "$WORK/rv-fence.md" 1 "FAIL: reviewer 'alice' is the author"
closeout_fixture "$WORK/rv-tilde.md" $'~~~~\n## Review\nAuthor: alice\nReviewers: 1 — bob\n~~~\n~~~~' omit-review
printf '\n~~~~\n## Review\nAuthor: alice\nReviewers: 1 — bob\n~~~\n~~~~\n' >> "$WORK/rv-tilde.md"
review_case "review section only inside a fence is missing" "$WORK/rv-tilde.md" 1 "FAIL: missing '## Review'"
closeout_fixture "$WORK/rv-fencecomment.md" "$F3"$'\n<!-- cut off\n## Not a heading\n'"$F3"$'\nAuthor: alice\nReviewers: 1 — bob'
review_case "an open comment or a heading inside a fence does not hide the lines" "$WORK/rv-fencecomment.md" 0 "ok: reviewers 1"
closeout_fixture "$WORK/rv-dup.md" $'Author: alice\nReviewers: 1 — bob\nReviewers: 2 — bob'
review_case "review fails on two Reviewers lines" "$WORK/rv-dup.md" 1 "FAIL: '## Review' has 2 Reviewers: lines"
closeout_fixture "$WORK/rv-dupauthor.md" $'Author: alice\nAuthor: dan\nReviewers: 1 — bob'
review_case "review fails on two Author lines" "$WORK/rv-dupauthor.md" 1 "FAIL: '## Review' has 2 Author: lines"
closeout_fixture "$WORK/rv-dupsec.md" $'Author: alice\nReviewers: 1 — bob\n\n## Review\n'
review_case "review fails on two Review sections" "$WORK/rv-dupsec.md" 1 "FAIL: 2 '## Review' sections"
closeout_fixture "$WORK/rv-dangling.md" $'Author: alice\nReviewers: 1 — bob + '
review_case "review fails on a dangling +" "$WORK/rv-dangling.md" 1 "FAIL: Reviewers 1 has an empty name"
closeout_fixture "$WORK/rv-tbd.md" $'Author: alice\nReviewers: 1 — TBD'
review_case "review fails on TBD" "$WORK/rv-tbd.md" 1 "FAIL: Reviewers: still has a placeholder"
closeout_fixture "$WORK/rv-nested.md" $'1. Example:\n\n    '"$F3"$'\n    Author: dan\n    Reviewers: 1 — eve\n    '"$F3"$'\n\nAuthor: alice\nReviewers: 1 — bob'
review_case "a fence nested under a list item does not count" "$WORK/rv-nested.md" 0 "ok: reviewers 1 — bob"
closeout_fixture "$WORK/rv-unclosed.md" $'    '"$F3"$'sh\n\nAuthor: alice\nReviewers: 1 — bob'
review_case "an unclosed marker in indented code hides nothing" "$WORK/rv-unclosed.md" 0 "ok: reviewers 1 — bob"
closeout_fixture "$WORK/rv-nested2.md" $'1. Example\n   more text\n\n    '"$F3"$'\n    Author: dan\n    Reviewers: 1 — eve\n    '"$F3"$'\n\nAuthor: alice\nReviewers: 1 — bob'
review_case "a fence under a two-line list item does not count" "$WORK/rv-nested2.md" 0 "ok: reviewers 1 — bob"
closeout_fixture "$WORK/rv-indented.md" $'    Author: dan\n    Reviewers: 1 — eve\n\nAuthor: alice\nReviewers: 1 — alice'
review_case "indented lines never count" "$WORK/rv-indented.md" 1 "FAIL: reviewer 'alice' is the author"
closeout_fixture "$WORK/rv-deeper.md" $'1. Example\n\n   '"$F3"$'text\n   Sample\n    '"$F3"$'\n\nAuthor: alice\nReviewers: 1 — bob'
review_case "a list fence may close one space deeper than it opens" "$WORK/rv-deeper.md" 0 "ok: reviewers 1 — bob"
closeout_fixture "$WORK/rv-deeper2.md" $'1. Example\n\n   '"$F3"$'text\n   Sample\n    '"$F3"$'\n\n'"$F3"$'\nAuthor: alice\nReviewers: 1 — bob\n'"$F3"
review_case "a record only in a later fence does not count" "$WORK/rv-deeper2.md" 1 "FAIL: '## Review' has no Author: line"
closeout_fixture "$WORK/rv-shown.md" $''"$F3"$'text\n    '"$F3"$'\nAuthor: alice\nReviewers: 1 — bob\n'"$F3"
review_case "an indented marker shown inside a fence does not close it" "$WORK/rv-shown.md" 1 "FAIL: '## Review' has no Author: line"
closeout_fixture "$WORK/rv-comment4.md" $'Example review record:\n    <!--\nAuthor: alice\nReviewers: 1 — bob\n-->'
review_case "a comment that opens on an indented line still hides its lines" "$WORK/rv-comment4.md" 1 "FAIL: '## Review' has no Author: line"
closeout_fixture "$WORK/rv-comment.md" $'<!--\nAuthor: alice\nReviewers: 1 — bob\n-->'
review_case "review ignores lines inside a comment" "$WORK/rv-comment.md" 1 "FAIL: '## Review' has no Author: line"

echo
if [[ $FAIL -eq 0 ]]; then
  echo "GATE TESTS PASSED"
  exit 0
fi
echo "GATE TESTS FAILED ($FAIL)"
exit 1
