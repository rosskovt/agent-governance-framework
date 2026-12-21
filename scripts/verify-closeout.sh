#!/usr/bin/env bash
# verify-closeout.sh — verify a closeout's TDD Evidence table against git REALITY.
#
# Checks per evidence row (red SHA, green SHA):
#   1. both commits exist            (git cat-file -e)
#   2. both reachable from HEAD      (git merge-base --is-ancestor <sha> HEAD)
#   3. red is an ancestor of green   (git merge-base --is-ancestor <red> <green>)
#   4. red != green                  (bundled test+fix commits are not TDD evidence)
#   5. red changes only test files   (git diff-tree --name-only; CLOSEOUT_TEST_PATTERN, else
#                                     TDD_TEST_PATTERN from .claude/hooks.config, an ERE)
#
# A verification-adjustment row (the red cell starts with "verification-adjustment"
# and names impl=<sha>) checks impl instead of red: both commits exist and are
# reachable, impl is an ancestor of green, impl != green, and green changes only
# test files. It records work shipped before its test, not TDD evidence.
#
# Why reachability and not just format: a rebase rewrites SHAs; a format-only
# checker keeps passing while the table cites dead objects (false green).
#
# Usage: scripts/verify-closeout.sh <closeout.md> [--repo <dir>]
# Table format expected (markdown): | Task | Red commit | Fix commit | ... |
# SHAs are taken from columns 2 and 3 of rows under a "TDD Evidence" heading.
# Exit 0 = all rows verified; exit 1 = any failure; exit 2 = usage/parse error.
set -euo pipefail

CLOSEOUT="${1:-}"
REPO="."
[[ "${2:-}" == "--repo" && -n "${3:-}" ]] && REPO="$3"

DEFAULT_TEST_PATTERN='(^|/)(tests?|__tests__|spec)/|\.(test|spec)\.[^/]+$|_test\.[^/]+$|(^|/)test_[^/]+$'
# Order: CLOSEOUT_TEST_PATTERN, then TDD_TEST_PATTERN from the project's
# .claude/hooks.config (the pre-push gate's pattern, so both gates agree on
# what a test file is), then the default.
CONFIG_TEST_PATTERN=""
if [[ -z "${CLOSEOUT_TEST_PATTERN:-}" && -f "$REPO/.claude/hooks.config" ]]; then
  # shellcheck source=/dev/null
  CONFIG_TEST_PATTERN=$( . "$REPO/.claude/hooks.config" >/dev/null 2>&1; printf '%s' "${TDD_TEST_PATTERN:-}" )
fi
TEST_PATTERN="${CLOSEOUT_TEST_PATTERN:-${CONFIG_TEST_PATTERN:-$DEFAULT_TEST_PATTERN}}"

if [[ -z "$CLOSEOUT" || ! -f "$CLOSEOUT" ]]; then
  echo "usage: $0 <closeout.md> [--repo <dir>]" >&2
  exit 2
fi
git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1 || { echo "FAIL: $REPO is not a git repo" >&2; exit 2; }

fail=0
rows=0
in_table=0

check() { # check <desc> <cmd...>
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then
    echo "  ok: $desc"
  else
    echo "  FAIL: $desc" >&2
    fail=1
  fi
}

check_test_only() { # check_test_only <red|green> <sha>
  local label="$1" sha="$2"
  local parent_count files file bad_count=0 bad_list=""
  # A merge commit has more than one parent; its diff is not the row's change.
  parent_count=$(git -C "$REPO" cat-file -p "$sha" 2>/dev/null | grep -c '^parent ' || true)
  if [[ ${parent_count:-0} -gt 1 ]]; then
    echo "  FAIL: $label $sha is a merge commit" >&2
    fail=1
    return
  fi
  # core.quotePath=false: a non-ASCII name stays as it is, not "\321...".
  files=$(git -C "$REPO" -c core.quotePath=false diff-tree --no-commit-id --name-only -r --root "$sha" 2>/dev/null || true)
  if [[ -z "$files" ]]; then
    echo "  FAIL: $label $sha changes no files" >&2
    fail=1
    return
  fi
  while IFS= read -r file; do
    [[ -z "$file" ]] && continue
    if [[ ! "$file" =~ $TEST_PATTERN ]]; then
      bad_count=$((bad_count + 1))
      if [[ $bad_count -le 5 ]]; then
        if [[ -z "$bad_list" ]]; then bad_list="$file"; else bad_list="$bad_list, $file"; fi
      fi
    fi
  done <<< "$files"
  if [[ $bad_count -gt 0 ]]; then
    if [[ $bad_count -gt 5 ]]; then bad_list="$bad_list (+$((bad_count - 5)) more)"; fi
    echo "  FAIL: $label $sha changes non-test files: $bad_list" >&2
    fail=1
  else
    echo "  ok: $label changes only test files"
  fi
}

# Extract table rows following a "TDD Evidence" heading until the next heading.
while IFS= read -r line; do
  if [[ "$line" =~ ^#+[[:space:]].*TDD[[:space:]]Evidence ]]; then in_table=1; continue; fi
  [[ $in_table -eq 1 && "$line" =~ ^#+[[:space:]] ]] && in_table=0
  [[ $in_table -eq 1 && "$line" == \|* ]] || continue
  # skip header + separator rows
  [[ "$line" =~ Red[[:space:]]commit || "$line" =~ ^[\|[:space:]:-]+$ ]] && continue

  task=$(echo "$line" | awk -F'|' '{gsub(/^ +| +$/,"",$2); print $2}')
  red_cell=$(echo "$line" | awk -F'|' '{gsub(/^ +| +$/,"",$3); print $3}')
  green_cell=$(echo "$line" | awk -F'|' '{gsub(/^ +| +$/,"",$4); print $4}')

  rows=$((rows+1))
  echo "row $rows — task: ${task:-<unnamed>}"

  # Verification adjustment: work shipped before its test. Detect before SHA parsing.
  red_text="${red_cell#\`}"
  red_text="${red_text%\`}"
  if [[ "$red_text" == verification-adjustment* ]]; then
    impl=$(printf '%s\n' "$red_text" | grep -oE 'impl=[0-9a-f]{7,40}' | head -1 | cut -d= -f2 || true)
    green=$(printf '%s\n' "$green_cell" | grep -oE '[0-9a-f]{7,40}' | head -1 || true)
    if [[ -z "$impl" ]]; then
      echo "  FAIL: verification-adjustment row has no impl=<sha>" >&2
      fail=1
    elif [[ -z "$green" ]]; then
      echo "  FAIL: verification-adjustment row has no green SHA" >&2
      fail=1
    else
      check "impl $impl exists"  git -C "$REPO" cat-file -e "$impl^{commit}"
      check "green $green exists" git -C "$REPO" cat-file -e "$green^{commit}"
      if git -C "$REPO" cat-file -e "$impl^{commit}" 2>/dev/null && git -C "$REPO" cat-file -e "$green^{commit}" 2>/dev/null; then
        check "impl reachable from HEAD"  git -C "$REPO" merge-base --is-ancestor "$impl" HEAD
        check "green reachable from HEAD" git -C "$REPO" merge-base --is-ancestor "$green" HEAD
        check "impl is ancestor of green" git -C "$REPO" merge-base --is-ancestor "$impl" "$green"
        if [[ "$(git -C "$REPO" rev-parse "$impl")" == "$(git -C "$REPO" rev-parse "$green")" ]]; then
          echo "  FAIL: impl == green (verification adjustment needs separate commits)" >&2
          fail=1
        else
          echo "  ok: impl != green"
        fi
        check_test_only green "$green"
      fi
    fi
    echo "  note: verification adjustment — not TDD evidence"
    continue
  fi

  red=$(printf '%s\n' "$red_cell" | grep -oE '[0-9a-f]{7,40}' | head -1 || true)
  green=$(printf '%s\n' "$green_cell" | grep -oE '[0-9a-f]{7,40}' | head -1 || true)

  if [[ -z "$red" || -z "$green" ]]; then
    echo "  FAIL: row has no parseable red/green SHA pair" >&2
    fail=1
    continue
  fi

  check "red $red exists"            git -C "$REPO" cat-file -e "$red^{commit}"
  check "green $green exists"        git -C "$REPO" cat-file -e "$green^{commit}"
  # only meaningful if both exist:
  if git -C "$REPO" cat-file -e "$red^{commit}" 2>/dev/null && git -C "$REPO" cat-file -e "$green^{commit}" 2>/dev/null; then
    check "red reachable from HEAD"   git -C "$REPO" merge-base --is-ancestor "$red" HEAD
    check "green reachable from HEAD" git -C "$REPO" merge-base --is-ancestor "$green" HEAD
    check "red is ancestor of green"  git -C "$REPO" merge-base --is-ancestor "$red" "$green"
    if [[ "$(git -C "$REPO" rev-parse "$red")" == "$(git -C "$REPO" rev-parse "$green")" ]]; then
      echo "  FAIL: red == green (bundled commit is not TDD evidence)" >&2
      fail=1
    else
      echo "  ok: red != green"
    fi
  fi

  # The red commit must carry only test files; the fix lands in green.
  if git -C "$REPO" cat-file -e "$red^{commit}" 2>/dev/null; then
    check_test_only red "$red"
  fi
done < "$CLOSEOUT"

# Review: the closeout names its author and how many reviewers ran.
# The count must match the names, a 0 needs a written reason, and a reviewer
# is never the author. Names compare trimmed and case-insensitive. Lines
# inside HTML comments or code fences never count, and —, – or " - " separate the count.
trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

lc() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

review_placeholder() { # unfilled {{...}}, or a form copied from the template comment
  case "$1" in *'{{'*|*'}}'*|*'<reason>'*|*'<names or reason>'*|*'<reviewer'*|*'<executor>'*) return 0 ;; esac
  [[ " $1 " =~ [^[:alnum:]]TBD[^[:alnum:]] ]] # not filled in yet
}

review_text=$(awk '{
  line=$0; sub(/\r$/, "", line); out=""; skip=0
  # Code fences (``` or ~~~): nothing inside counts, and an open comment inside
  # one does not swallow the lines after it. A line indented 4 or more (or with a
  # tab) is code or list content: it never counts and never opens a fence. After
  # a blank line it is code; after text it can still open a comment. A fence
  # closes at most 3 spaces deeper than it opened, as under a list item.
  if (!inc) {
    t=line; sub(/^ ? ? ?\t/, "    ", t); match(t, /^ */); ind=RLENGTH
    if (fence=="" && ind>=4) { skip=1; if (code) { print ""; next } }
    else code=(t ~ /^[ \t]*$/)
    t=substr(t, ind+1); c=substr(t, 1, 1); n=0
    if (c=="`" || c=="~") while (substr(t, n+1, 1)==c) n++
    if (fence!="") {
      if (c==fence && n>=flen && ind<=find+3 && substr(t, n+1) ~ /^[ \t]*$/) fence=""
      print ""; next
    }
    if (!skip && n>=3 && !(c=="`" && index(substr(t, n+1), "`"))) { fence=c; flen=n; find=ind; print ""; next }
  }
  while (1) {
    if (inc) {
      p=index(line, "-->")
      if (p==0) { line=""; break }
      line=substr(line, p+3); inc=0
    } else {
      p=index(line, "<!--")
      if (p==0) { out=out line; break }
      out=out substr(line, 1, p-1)
      line=substr(line, p+4); inc=1
    }
  }
  print (skip ? "" : out)
}' "$CLOSEOUT")

review_seen=0 in_review=0 have_author=0 have_reviewers=0
author="" reviewers=""
while IFS= read -r line; do
  if [[ $in_review -eq 0 ]]; then
    if [[ "$line" =~ ^##[[:space:]]Review[[:space:]]*$ ]]; then in_review=1; review_seen=$((review_seen + 1)); fi
    continue
  fi
  if [[ "$line" =~ ^##[[:space:]]Review[[:space:]]*$ ]]; then review_seen=$((review_seen + 1)); continue; fi
  if [[ "$line" =~ ^##[[:space:]] ]]; then in_review=0; continue; fi
  if [[ "$line" =~ ^[[:space:]]*Author:[[:space:]]*(.*)$ ]]; then
    author="${BASH_REMATCH[1]}"; have_author=$((have_author + 1))
  elif [[ "$line" =~ ^[[:space:]]*Reviewers:[[:space:]]*(.*)$ ]]; then
    reviewers="${BASH_REMATCH[1]}"; have_reviewers=$((have_reviewers + 1))
  fi
done <<< "$review_text"

echo "review:"
if [[ $review_seen -eq 0 ]]; then
  echo "  FAIL: missing '## Review' (write Author: <executor> and Reviewers: <0|1|2> — <names or reason>)" >&2
  fail=1
else
  if [[ $review_seen -gt 1 ]]; then
    echo "  FAIL: $review_seen '## Review' sections, expected 1" >&2
    fail=1
  fi
  author=$(trim "$author")
  if [[ $have_author -gt 1 ]]; then
    echo "  FAIL: '## Review' has $have_author Author: lines, expected 1" >&2
    fail=1
  elif [[ $have_author -eq 0 ]]; then
    echo "  FAIL: '## Review' has no Author: line" >&2
    fail=1
  elif [[ -z "$author" ]]; then
    echo "  FAIL: Author: line is empty" >&2
    fail=1
  elif review_placeholder "$author"; then
    echo "  FAIL: Author: still has a placeholder" >&2
    fail=1
  else
    echo "  ok: author $author"
  fi

  reviewers=$(trim "$reviewers")
  if [[ $have_reviewers -gt 1 ]]; then
    echo "  FAIL: '## Review' has $have_reviewers Reviewers: lines, expected 1" >&2
    fail=1
  elif [[ $have_reviewers -eq 0 ]]; then
    echo "  FAIL: '## Review' has no Reviewers: line" >&2
    fail=1
  elif [[ -z "$reviewers" ]]; then
    echo "  FAIL: Reviewers: line is empty" >&2
    fail=1
  elif review_placeholder "$reviewers"; then
    echo "  FAIL: Reviewers: still has a placeholder" >&2
    fail=1
  else
    count="" rest=""
    if [[ "$reviewers" =~ ^([0-9]+)[[:space:]]*(—|–)[[:space:]]*(.*)$ ]]; then
      count="${BASH_REMATCH[1]}"; rest="${BASH_REMATCH[3]}"
    elif [[ "$reviewers" =~ ^([0-9]+)[[:space:]]+-[[:space:]]+(.*)$ ]]; then
      count="${BASH_REMATCH[1]}"; rest="${BASH_REMATCH[2]}"
    fi
    rest=$(trim "$rest")
    rbad=0
    if [[ -z "$count" ]]; then
      echo "  FAIL: Reviewers: needs a count, a separator and the names (for example: 1 — alice)" >&2
      rbad=1
    elif [[ "$count" != 0 && "$count" != 1 && "$count" != 2 ]]; then
      echo "  FAIL: Reviewers count '$count' is not 0, 1 or 2" >&2
      rbad=1
    elif [[ "$count" == 0 ]]; then
      if [[ -z "$rest" ]]; then
        echo "  FAIL: Reviewers 0 needs a reason after the separator" >&2
        rbad=1
      fi
    else
      names=()
      part=$rest
      while [[ "$part" == *" + "* ]]; do
        names[${#names[@]}]=$(trim "${part%% + *}")
        part=${part#* + }
      done
      names[${#names[@]}]=$(trim "$part")
      dangling=0 # "bob +" and "+ bob": trim ate the space the split needs
      [[ "$rest" == *+ && "$rest" != *[![:space:]]+ ]] && dangling=1
      [[ "$rest" == +* ]] && dangling=1
      if [[ $dangling -eq 1 ]]; then
        echo "  FAIL: Reviewers $count has an empty name" >&2
        rbad=1
      elif [[ ${#names[@]} -ne $count ]]; then
        echo "  FAIL: Reviewers $count has ${#names[@]} name(s), expected $count" >&2
        rbad=1
      else
        for name in "${names[@]}"; do
          if [[ -z "$name" ]]; then
            echo "  FAIL: Reviewers $count has an empty name" >&2
            rbad=1
          fi
        done
      fi
      if [[ $rbad -eq 0 ]]; then
        i=0
        while [[ $i -lt ${#names[@]} ]]; do
          j=$((i + 1))
          while [[ $j -lt ${#names[@]} ]]; do
            if [[ "$(lc "${names[$i]}")" == "$(lc "${names[$j]}")" ]]; then
              echo "  FAIL: reviewer '$(lc "${names[$i]}")' is listed twice" >&2
              rbad=1
            fi
            j=$((j + 1))
          done
          i=$((i + 1))
        done
        for name in "${names[@]}"; do
          if [[ "$(lc "$name")" == "$(lc "$author")" ]]; then
            echo "  FAIL: reviewer '$(lc "$name")' is the author" >&2
            rbad=1
          fi
        done
      fi
    fi
    if [[ $rbad -eq 0 ]]; then
      echo "  ok: reviewers $count — $rest"
    else
      fail=1
    fi
  fi
fi

# Deviations from plan: the section must exist and say something real.
# Body = lines after the heading until the next "## " heading, minus blank lines and HTML comments.
# Pass: one line "none" / "None" / "None.", or bullets "- <what changed> — <why>" with both sides filled.
echo "deviations from plan:"
if ! grep -qE '^## Deviations from plan[[:space:]]*$' "$CLOSEOUT"; then
  echo "  FAIL: missing '## Deviations from plan' (write \"none\" if nothing changed)" >&2
  fail=1
else
  body=$(awk '/^## Deviations from plan[[:space:]]*$/{on=1;next} on&&/^## /{exit} on' "$CLOSEOUT" \
    | grep -vE '^[[:space:]]*$' | grep -vE '^[[:space:]]*<!--.*-->[[:space:]]*$' || true)
  if [[ -z "$body" ]]; then
    echo "  FAIL: '## Deviations from plan' is empty — write \"none\" or list deviations" >&2
    fail=1
  elif [[ "$(printf '%s' "$body" | tr -d '[:space:]')" =~ ^(none|None|None\.)$ ]]; then
    echo "  ok: none"
  else
    while IFS= read -r line; do
      what="${line%% — *}"; why="${line#* — }"
      what="${what#"${what%%[![:space:]]*}"}"; what="${what#[-*]}"
      if [[ ! "$line" =~ ^[[:space:]]*[-*][[:space:]] || "$line" != *" — "* \
            || -z "${what// /}" || -z "${why// /}" || "$line" == *"{{"* ]]; then
        echo "  FAIL: deviation line needs \"- <what changed> — <why>\": $line" >&2
        fail=1
      else
        echo "  ok: ${line:0:70}"
      fi
    done <<< "$body"
  fi
fi

if [[ $rows -eq 0 ]]; then
  echo "FAIL: no TDD Evidence table rows found in $CLOSEOUT" >&2
  exit 1
fi

echo
if [[ $fail -eq 0 ]]; then
  echo "VERIFIED: $rows row(s), all SHAs real, reachable, and correctly ordered."
else
  echo "REJECTED: evidence failed verification. If you rebased, regenerate the table with the new SHAs and re-run." >&2
fi
exit $fail
