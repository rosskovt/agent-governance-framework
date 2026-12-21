#!/usr/bin/env bash
# verify-framework.sh — self-test for the framework repo itself.
#
# Checks:
#   1. every tracked text file < 400 lines
#   2. bash -n on all shell scripts (+ shellcheck if installed)
#   3. relative markdown links resolve to existing files
#   4. sanitization ban-list: zero source-project-specific terms
#   5. no leftover {{GENERATED_AT_INSTALL}} outside hooks.config.example
#   6. released section list matches the current level templates
#   7. every "enforced by <file>" claim names a file a shipped hook or CI
#      example actually runs
# Exit 0 = clean; exit 1 = any violation.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
fail=0
# The one public repo URL this tree may carry. Trusted here, never read from
# the candidate tree: a changed AGF_URL must not whitelist another owner.
PUBLIC_REPO_URL="https://github.com/rosskovt/agent-governance-framework"

echo "== 1. line limits (<400) =="
while IFS= read -r f; do
  n=$(wc -l < "$f")
  if [[ $n -ge 400 ]]; then echo "  FAIL: $f has $n lines" >&2; fail=1; fi
done < <(git ls-files '*.md' '*.sh' '*.py' '*.template' '*.json' '*.example')
[[ $fail -eq 0 ]] && echo "  ok"

echo "== 2. shell syntax =="
while IFS= read -r f; do
  if ! bash -n "$f" 2>/dev/null; then echo "  FAIL: bash -n $f" >&2; fail=1; else echo "  ok: $f"; fi
  if command -v shellcheck >/dev/null 2>&1; then
    shellcheck -S warning "$f" || fail=1
  fi
done < <(git ls-files '*.sh'; git ls-files 'hooks/pre-commit' 'hooks/pre-push')

echo "== 3. relative markdown links resolve =="
# .template files excluded: they ship placeholder/example links by design.
# Inline-code spans stripped: `[Title](file.md)` inside backticks is an example.
# Fenced code blocks stripped too: copy-pasteable examples are not links either.
linkfail=0
while IFS= read -r f; do
  dir=$(dirname "$f")
  while IFS= read -r link; do
    tgt="${link%%#*}"
    [[ -z "$tgt" || "$tgt" == *'{{'* ]] && continue
    if [[ ! -e "$dir/$tgt" ]]; then
      echo "  FAIL: $f → broken link: $link" >&2; linkfail=1
    fi
  done < <(sed '/^[[:space:]]*```/,/^[[:space:]]*```/d' "$f" | sed 's/`[^`]*`//g' | grep -oE '\]\([^)]+\)' | sed 's/^](//;s/)$//' | grep -vE '^(http|#|mailto)' || true)
done < <(git ls-files '*.md')
[[ $linkfail -eq 0 ]] && echo "  ok" || fail=1

echo "== 4. sanitization ban-list =="
# Public part: generic leaks any fork must never ship (home paths, real
# emails, secret shapes, exact vendor model slugs). Measured notes may name a
# model family ("a Haiku model"); exact slugs belong in your own config.
PUBLIC_PATTERNS=(
  '/Users/[A-Za-z]'
  '/home/[a-z]'
  'sk-[A-Za-z0-9_-]{20,}'
  'ghp_[A-Za-z0-9]{30,}'
  'AKIA[0-9A-Z]{16}'
  '-----BEGIN [A-Z ]*PRIVATE KEY'
  'claude-(opus|sonnet|haiku|fable)-[0-9]'
  'gpt-[0-9]'
  'grok-[0-9]'
  'gemini-[0-9]'
)
# Emails: any address except RFC 2606 example domains and noreply addresses.
EMAIL='[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z.]{2,}'
ALLOW='^[^@]*@(example\.(com|org|net)|users\.noreply\.github\.com)$|^noreply@'
# Private part: words from the upstream project, kept in a file that the
# public export never ships (scripts/banlist.private, one ERE per line).
# FRAMEWORK_PRIVATE_BANLIST overrides the path (export-public.sh uses it to
# check an exported tree that no longer contains the file).
PRIV="${FRAMEWORK_PRIVATE_BANLIST:-scripts/banlist.private}"

# Fail closed: an invalid combined pattern must never read as "no hits".
# Validate every entry on its own first, without echoing the entry: a broken
# line must fail alone, even when the combined pattern happens to be valid.
c4_fail=0
ban_invalid=0
BAN=""
entry_no=0
for pat in "${PUBLIC_PATTERNS[@]}"; do
  entry_no=$((entry_no + 1))
  pat_status=0
  LC_ALL=C grep -E -- "$pat" </dev/null >/dev/null 2>&1 || pat_status=$?
  if [[ $pat_status -gt 1 ]]; then
    echo "  FAIL: ban-list entry $entry_no is invalid" >&2
    c4_fail=1
    ban_invalid=1
  fi
  BAN+="${BAN:+|}$pat"
done
if [[ -f "$PRIV" ]]; then
  priv_line=0
  while IFS= read -r w || [[ -n $w ]]; do
    priv_line=$((priv_line + 1))
    if [[ -z "$w" || "$w" == \#* ]]; then continue; fi
    w_status=0
    LC_ALL=C grep -E -- "$w" </dev/null >/dev/null 2>&1 || w_status=$?
    if [[ $w_status -gt 1 ]]; then
      echo "  FAIL: ban-list entry $priv_line is invalid" >&2
      c4_fail=1
      ban_invalid=1
    fi
    # Scans run with LC_ALL=C (byte-safe), where -i folds ASCII only, so a
    # non-ASCII entry could miss its other-case form: refuse it.
    if LC_ALL=C grep -q '[^ -~]' <<<"$w"; then
      echo "  FAIL: ban-list entry $priv_line is not ASCII; add each case form as its own ASCII-safe entry" >&2
      c4_fail=1
      ban_invalid=1
    fi
    BAN+="|$w"
  done < "$PRIV"
fi

# Validate it once, without echoing the pattern.
ban_status=0
LC_ALL=C grep -E -- "$BAN" </dev/null >/dev/null 2>&1 || ban_status=$?
if [[ $ban_status -gt 1 ]]; then
  echo "  FAIL: ban-list pattern is invalid" >&2
  c4_fail=1
fi
# get.sh may not rename the public repo to whitelist another owner.
if [[ -f get.sh ]]; then
  agf_status=0
  agf_url=$(sed -nE 's#^AGF_URL="([^"]*)"$#\1#p' get.sh) || agf_status=$?
  if [[ $agf_status -ne 0 || "$agf_url" != "$PUBLIC_REPO_URL" ]]; then
    echo "  FAIL: get.sh AGF_URL must be exactly $PUBLIC_REPO_URL" >&2
    c4_fail=1
  fi
fi
EXCL=(':!scripts/verify-framework.sh' ':!scripts/banlist.private')
# The LICENSE copyright line and the exact public repo URL are deliberate public entries.
# The one allowed public repo URL is PUBLIC_REPO_URL above; any other owner or
# repo (for example the private -dev repo) is still scanned.
strip_pub() {
  local re path; re=$(printf '%s' "$PUBLIC_REPO_URL" | sed 's/[.]/\\./g'); path="${re#https://github\\.com/}"
  LC_ALL=C sed -E "s#https://raw\\.githubusercontent\\.com/$path/##g; s#$re([^A-Za-z0-9._-]|\$)#\\1#g"
}
hits=""
if [[ $ban_status -le 1 && $ban_invalid -eq 0 ]]; then
  scan_status=0
  scan_out=$(LC_ALL=C git grep -inE "$BAN" -- "${EXCL[@]}" 2>/dev/null) || scan_status=$?
  if [[ $scan_status -gt 1 ]]; then
    echo "  FAIL: ban-list scan failed (git grep status $scan_status)" >&2
    c4_fail=1
  fi
  filter_status=0
  filtered=$(printf '%s\n' "$scan_out" | LC_ALL=C grep -vE '^LICENSE:[0-9]+:Copyright \(c\) [0-9]{4} ') || filter_status=$?
  if [[ $filter_status -gt 1 ]]; then
    echo "  FAIL: ban-list scan failed (grep status $filter_status)" >&2
    c4_fail=1
  fi
  strip_status=0
  stripped=$(printf '%s\n' "$filtered" | strip_pub) || strip_status=$?
  if [[ $strip_status -ne 0 ]]; then
    echo "  FAIL: URL normalization failed (strip_pub status $strip_status)" >&2
    c4_fail=1
  fi
  rescan_status=0
  hits=$(printf '%s\n' "$stripped" | LC_ALL=C grep -iE -- "$BAN" 2>/dev/null) || rescan_status=$?
  if [[ $rescan_status -gt 1 ]]; then
    echo "  FAIL: ban-list scan failed (grep status $rescan_status)" >&2
    c4_fail=1
  fi
  email_status=0
  email_hits=$(LC_ALL=C git grep -inoE "$EMAIL" -- "${EXCL[@]}" 2>/dev/null) || email_status=$?
  if [[ $email_status -gt 1 ]]; then
    echo "  FAIL: ban-list scan failed (git grep status $email_status)" >&2
    c4_fail=1
  fi
  while IFS= read -r m; do
    [[ -z "$m" ]] && continue
    addr="${m#*:*:}"
    LC_ALL=C grep -qiE -- "$ALLOW" <<<"$addr" || hits+=$'\n'"$m"
  done <<< "$email_hits"
  hits="${hits#$'\n'}"
fi
if [[ -n "$hits" ]]; then
  echo "  FAIL: ban-list terms found:" >&2
  printf '%s\n' "$hits" | head -10 >&2
  c4_fail=1
fi
if [[ $c4_fail -eq 0 ]]; then
  if [[ -f "$PRIV" ]]; then echo "  ok (private list loaded)"; else echo "  ok (public list only)"; fi
else
  fail=1
fi

echo "== 4b. no OS junk files tracked =="
if grep -qE '(^|/)(\.DS_Store|Thumbs\.db)$' < <(git ls-files); then
  echo "  FAIL: tracked OS junk files:" >&2; git ls-files | grep -E '(^|/)(\.DS_Store|Thumbs\.db)$' >&2; fail=1
else
  echo "  ok"
fi

echo "== 5. install-time placeholders =="
if git grep -l '{{GENERATED_AT_INSTALL}}' -- ':!hooks/hooks.config.example' ':!hooks/README.md' ':!scripts/*' >/dev/null 2>&1; then
  echo "  FAIL: {{GENERATED_AT_INSTALL}} leaked outside hooks.config.example" >&2; fail=1
else
  echo "  ok"
fi

check_released_sections() {
  local list=templates/instructions/known-sections.txt
  local problem level template hash
  if [[ ! -f "$list" ]] || ! git ls-files --error-unmatch -- "$list" >/dev/null 2>&1; then
    echo "  FAIL: $list is missing or untracked. Restore it and add it to Git." >&2
    return 1
  fi

  # Preserve malformed binary rows for awk implementations that stop at NUL.
  if ! problem=$(LC_ALL=C tr '\000' '\001' < "$list" | LC_ALL=C awk '
    /^$/ || /^#/ { next }
    !/^[123] [0-9a-f]+ v[0-9]+\.[0-9]+\.[0-9]+$/ || length($2) != 40 {
      printf "line %d is invalid. Use <level 1-3> <40 lowercase hex digits> vX.Y.Z.\n", NR
      exit 1
    }
    seen[$1, $2]++ {
      printf "line %d repeats level %s hash %s. Keep only its first release entry.\n", NR, $1, $2
      exit 1
    }
  '); then
    echo "  FAIL: $list ${problem:-could not be read. Restore the readable release list.}" >&2
    return 1
  fi

  # Check template formatting before checking hashes, which also change when
  # the line endings or markers are damaged.
  for level in 1 2 3; do
    template="templates/instructions/level-$level.md.template"
    if [[ -f "$template" ]] && LC_ALL=C grep -aFq -- $'\r' "$template"; then
      echo "  FAIL: $template contains a CR. Remove all carriage returns." >&2
      return 1
    fi
    if [[ ! -f "$template" ]] ||
       ! head -n 1 "$template" | LC_ALL=C grep -axF -- "<!-- agf:level-$level -->" >/dev/null ||
       ! tail -n 1 "$template" | LC_ALL=C grep -axF -- "<!-- /agf:level-$level -->" >/dev/null; then
      echo "  FAIL: $template needs exact boundary markers. Restore <!-- agf:level-$level --> as the first line and <!-- /agf:level-$level --> as the last." >&2
      return 1
    fi
  done

  for level in 1 2 3; do
    template="templates/instructions/level-$level.md.template"
    # same rule as rules_state in install.sh
    if ! awk -v s="<!-- agf:level-$level -->" -v e="<!-- /agf:level-$level -->" '
         $0 == s { starts++; next } $0 == e { ends++; next } NF { body++ }
         END { exit !(starts == 1 && ends == 1 && body) }' "$template"; then
      echo "  FAIL: $template needs each marker once and text between them." >&2
      return 1
    fi
    if [[ -n "$(tail -c 1 "$template")" ]]; then
      echo "  FAIL: $template has no line end after the last line. Add one." >&2
      return 1
    fi
    if ! hash=$(git hash-object --stdin < "$template"); then
      echo "  FAIL: $template could not be hashed. Restore the readable template." >&2
      return 1
    fi
    if ! LC_ALL=C grep -q "^$level $hash v" "$list"; then
      echo "  FAIL: $list is missing level $level hash $hash. Append it with its first release version." >&2
      return 1
    fi
  done
}

echo "== 6. released section list =="
if check_released_sections; then
  echo "  ok"
else
  fail=1
fi

echo "== 7. enforcement claims =="
if bash scripts/check-enforcement-claims.sh "$PWD"; then
  echo "  ok"
else
  fail=1
fi

echo
[[ $fail -eq 0 ]] && echo "FRAMEWORK VERIFIED" || echo "FRAMEWORK VERIFICATION FAILED" >&2
exit $fail
