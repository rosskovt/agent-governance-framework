#!/usr/bin/env bash
# Exercise the release check in fresh repositories using the working-tree files.
set -euo pipefail

unset CLAUDE_PROJECT_DIR FRAMEWORK_PRIVATE_BANLIST
while IFS= read -r name; do
  case "$name" in GIT_*) unset "$name" ;; esac
done < <(compgen -e)

cd "$(dirname "${BASH_SOURCE[0]}")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/agf-known-sections.XXXXXX")
trap 'rm -rf "$work"' EXIT
git ls-files -z | tar -cf "$work/tracked.tar" --null -T -

list=templates/instructions/known-sections.txt
template=templates/instructions/level-1.md.template
failures=0

run_case() {
  local id=$1 label=$2 expected_status=1 expected output status=0 section hash line
  mkdir "$work/$id"
  cd "$work/$id"
  tar -xf "$work/tracked.tar"
  git init -q
  git add -f -- .

  case "$id" in
    a)
      git rm -q --cached -- "$list"
      expected="$list is missing or untracked."
      ;;
    b)
      printf '\ninvalid release entry\n' >> "$list"
      line=$(awk 'END { print NR }' "$list")
      expected="$list line $line is invalid."
      ;;
    c)
      hash=$(git hash-object -- "$template")
      printf '\n1 %s v0.0.0\n' "$hash" >> "$list"
      expected="repeats level 1 hash $hash."
      ;;
    d)
      hash=$(git hash-object -- "$template")
      awk -v hash="$hash" '$1 != 1 || $2 != hash' "$list" > "$work/filtered"
      mv "$work/filtered" "$list"
      expected="$list is missing level 1 hash $hash."
      ;;
    e)
      printf '\nextra line after closing marker\n' >> "$template"
      hash=$(git hash-object -- "$template")
      printf '\n1 %s v0.0.0\n' "$hash" >> "$list"
      expected="$template needs exact boundary markers."
      ;;
    a-missing)
      rm "$list"
      expected="$list is missing or untracked."
      ;;
    e-cr)
      awk 'NR == 2 { $0 = $0 "\r" } { print }' "$template" > "$work/cr"
      mv "$work/cr" "$template"
      expected="$template contains a CR."
      ;;
    e-first)
      printf 'extra first line\n' | cat - "$template" > "$work/first"
      mv "$work/first" "$template"
      expected="$template needs exact boundary markers."
      ;;
    d-filter)
      # a git clean filter must not hide that the real text is not listed
      section=$(git show ":$template")
      printf '%s\n' "$section" > "$work/listed"
      hash=$(git hash-object --stdin < "$work/listed")
      awk 'NR == 2 { $0 = $0 " changed" } { print }' "$template" > "$work/changed"
      mv "$work/changed" "$template"
      printf '%s filter=old\n' "$template" > .gitattributes
      git config filter.old.clean "cat '$work/listed'"
      hash=$(git hash-object --stdin < "$template")
      expected="$list is missing level 1 hash $hash."
      ;;
    e-nolf)
      section=$(cat "$template")
      printf '%s' "$section" > "$template"
      hash=$(git hash-object --stdin < "$template")
      printf '1 %s v0.0.0\n' "$hash" >> "$list"
      expected="$template has no line end after the last line."
      ;;
    e-double)
      awk 'NR == 3 { print "<!-- agf:level-1 -->" } { print }' "$template" > "$work/double"
      mv "$work/double" "$template"
      hash=$(git hash-object --stdin < "$template")
      printf '1 %s v0.0.0\n' "$hash" >> "$list"
      expected="$template needs each marker once and text between them."
      ;;
    e-empty)
      printf '<!-- agf:level-1 -->\n\n<!-- /agf:level-1 -->\n' > "$template"
      hash=$(git hash-object --stdin < "$template")
      printf '1 %s v0.0.0\n' "$hash" >> "$list"
      expected="$template needs each marker once and text between them."
      ;;
    clean)
      expected_status=0
      expected="  ok"
      ;;
  esac

  output=$("$BASH" scripts/verify-framework.sh 2>&1) || status=$?
  section=$(awk '
    /^== 6[.] released section list ==$/ { in_check = 1; next }
    in_check && /^== / { exit }
    in_check && /^FRAMEWORK / { exit }
    in_check && NF { print }
  ' <<< "$output")
  if [[ $status -eq $expected_status ]]; then
    if [[ $expected_status -eq 0 && $section == "$expected" &&
          $output == *$'\nFRAMEWORK VERIFIED' ]]; then
      printf 'ok - %s\n' "$label"
      return
    fi
    if [[ $expected_status -eq 1 && $section == "  FAIL: "*"$expected"* &&
          $section != *$'\n'* ]]; then
      printf 'ok - %s\n' "$label"
      return
    fi
  fi
  printf 'FAIL - %s (expected exit %d, got %d)\n%s\n' \
    "$label" "$expected_status" "$status" "$output" >&2
  failures=$((failures + 1))
}

run_case a 'rule a: untracked release list'
run_case b 'rule b: malformed release entry'
run_case c 'rule c: duplicate level and hash'
run_case d 'rule d: current template hash missing'
run_case e 'rule e: closing marker is not the last line'
run_case a-missing 'rule a: release list missing'
run_case e-cr 'rule e: CR in a template'
run_case e-first 'rule e: opening marker is not the first line'
run_case d-filter 'rule d: a git filter cannot hide an unlisted text'
run_case e-nolf 'rule e: no line end after the closing marker'
run_case e-double 'rule e: a marker twice'
run_case e-empty 'rule e: no text between the markers'
run_case clean 'unbroken copy'
exit "$((failures > 0))"
