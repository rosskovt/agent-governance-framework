#!/usr/bin/env bash
# test-secret-leak-scan.sh — tests for scripts/secret-leak-scan.sh.
#
# Everything is built at runtime in a temp dir: a dotenv file with a comment,
# a blank line, exported and quoted values, a short value and a malformed
# line; then session-log fixtures for the plain, JSON and base64 forms.
# The leak and argv cases prove a value never leaves the script.
#
# Usage: bash scripts/test-secret-leak-scan.sh   (from the repo root)
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCAN="$ROOT/scripts/secret-leak-scan.sh"
T="$(mktemp -d "${TMPDIR:-/tmp}/agf-sls-test.XXXXXX")" || exit 1
trap 'rm -rf "$T"' EXIT
fails=0
ok() { echo "ok - $1"; }
bad() { echo "FAIL - $1 ($2)"; fails=$((fails + 1)); }

V_TOKEN='fake-test-token-0001'
V_PASS='fake pass \"q\" 0002'
V_URL='https://example.com/fake-0003'

D="$T/data"
mkdir -p "$D/sub"
ENV="$T/env"
cat > "$ENV" <<'EOF'
# comment line

export API_TOKEN='fake-test-token-0001'
DB_PASSWORD="fake pass \"q\" 0002"
SHORT=abc
URL=https://example.com/fake-0003
this line is malformed
EOF

printf '{"msg":"%s and %s"}\n' "$V_TOKEN" "$V_TOKEN" > "$D/a.jsonl"
esc=$(printf '%s' "$V_PASS" | sed 's/\\/\\\\/g; s/"/\\"/g')
printf '{"pw":"%s"}\n' "$esc" > "$D/b.jsonl"
: > "$D/c.log"
for k in 0 1 2; do
  blob=$( { if [ "$k" -gt 0 ]; then head -c "$k" /dev/zero; fi; printf '%s' "$V_TOKEN"; printf 'ZZZZZ'; } | base64 | tr -d '\n' )
  printf 'line %s: %s\n' "$k" "$blob" >> "$D/c.log"
done
printf '{"msg":"nothing to see"}\n' > "$D/clean.jsonl"
printf '{"msg":"%s"}\n' "$V_TOKEN" > "$D/sub/deep.jsonl"

# row <output> <key> -> "plain json base64 total" for that key
row() {
  printf '%s\n' "$1" | awk -v k="$2" '$5 == k { print $1, $2, $3, $4 }'
}
summary_hits() {
  printf '%s\n' "$1" | sed -n 's/^scanned [0-9]* files, \([0-9]*\) hits in [0-9]* files, [0-9]* keys searched$/\1/p'
}

out=$(bash "$SCAN" --secrets "$ENV" "$D/a.jsonl" 2>/dev/null)
[ "$(row "$out" API_TOKEN)" = "2 0 0 2" ] && ok plain-twice || bad plain-twice "$(row "$out" API_TOKEN)"

out=$(bash "$SCAN" --secrets "$ENV" "$D/b.jsonl" 2>/dev/null)
[ "$(row "$out" DB_PASSWORD)" = "0 1 0 1" ] && ok json-form || bad json-form "$(row "$out" DB_PASSWORD)"

out=$(bash "$SCAN" --secrets "$ENV" "$D/c.log" 2>/dev/null)
[ "$(row "$out" API_TOKEN)" = "0 0 3 3" ] && ok base64-offsets || bad base64-offsets "$(row "$out" API_TOKEN)"

out=$(bash "$SCAN" --secrets "$ENV" "$D/clean.jsonl" 2>/dev/null)
if [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] && printf '%s' "$out" | grep -q '^scanned 1 files, 0 hits in 0 files, 3 keys searched$'; then
  ok clean-no-row
else
  bad clean-no-row "$out"
fi

out=$(bash "$SCAN" --secrets "$ENV" "$D" 2>/dev/null)
if printf '%s' "$out" | grep -q 'a.jsonl' && ! printf '%s' "$out" | grep -q 'deep.jsonl'; then
  ok dir-no-recursion
else
  bad dir-no-recursion "$out"
fi
out=$(bash "$SCAN" --secrets "$ENV" --recursive "$D" 2>/dev/null)
if printf '%s' "$out" | grep -q 'deep.jsonl' && [ "$(summary_hits "$out")" = 7 ]; then
  ok recursive-finds-subdir
else
  bad recursive-finds-subdir "$out"
fi

printf 'value abc here\n' > "$D/short.log"
out=$(bash "$SCAN" --secrets "$ENV" "$D/short.log" 2>"$T/err-short")
if [ -z "$(row "$out" SHORT)" ] && grep -q 'skipped (shorter than 8): SHORT' "$T/err-short" \
   && printf '%s' "$out" | grep -q '^scanned 1 files, 0 hits in 0 files, 3 keys searched$'; then
  ok short-skipped
else
  bad short-skipped "$out / $(cat "$T/err-short")"
fi

check_leak() { # $1 label, $2 captured stdout+stderr
  local label=$1 o=$2 v b slen i
  for v in "$V_TOKEN" "$V_PASS" "$V_URL"; do
    case "$o" in *"$v"*) bad "$label" 'plain value in output'; return ;; esac
    b=$(printf '%s' "$v" | base64 | tr -d '\n')
    case "$o" in *"$b"*) bad "$label" 'base64 value in output'; return ;; esac
  done
  slen=${#V_TOKEN}
  i=0
  while [ $i -le $((slen - 8)) ]; do
    case "$o" in *"${V_TOKEN:$i:8}"*) bad "$label" 'token slice in output'; return ;; esac
    i=$((i + 1))
  done
  ok "$label"
}
check_leak leak-table "$(bash "$SCAN" --secrets "$ENV" "$D" 2>&1)"
check_leak leak-json "$(bash "$SCAN" --secrets "$ENV" --json "$D" 2>&1)"
check_leak leak-recursive "$(bash "$SCAN" --secrets "$ENV" --recursive "$D" 2>&1)"

REAL_GREP=$(command -v grep)
mkdir -p "$T/fakebin"
cat > "$T/fakebin/grep" <<EOF
#!/bin/sh
printf '%s\\n' "\$@" >> "$T/argv.log"
exec "$REAL_GREP" "\$@"
EOF
chmod +x "$T/fakebin/grep"
: > "$T/argv.log"
PATH="$T/fakebin:$PATH" bash "$SCAN" --secrets "$ENV" "$D" >/dev/null 2>&1
argv_out=$(cat "$T/argv.log")
argv_bad=0
for v in "$V_TOKEN" "$V_PASS" "$V_URL"; do
  case "$argv_out" in *"$v"*) argv_bad=1 ;; esac
  for k in 0 1 2; do
    core=$( { if [ "$k" -gt 0 ]; then head -c "$k" /dev/zero; fi; printf '%s' "$v"; } | base64 | tr -d '\n' )
    case $k in 0) d=0 ;; 1) d=2 ;; *) d=3 ;; esac
    core=${core:$d}
    if [ $(( (k + ${#v}) % 3 )) -ne 0 ]; then core=${core%????}; fi
    core=${core%%=*}
    len=${#core}
    if [ "$len" -ge 8 ]; then
      case "$argv_out" in *"$core"*) argv_bad=1 ;; esac
    fi
  done
done
[ "$argv_bad" -eq 0 ] && ok argv-no-values || bad argv-no-values 'a value reached grep argv'

if command -v jq >/dev/null 2>&1; then
  jout=$(bash "$SCAN" --secrets "$ENV" --json "$D/sub/deep.jsonl" 2>/dev/null)
  if printf '%s' "$jout" | jq -e . >/dev/null 2>&1; then ok json-parses; else bad json-parses "$jout"; fi
  jt=$(printf '%s' "$jout" | jq -r '.total' 2>/dev/null)
  tout=$(bash "$SCAN" --secrets "$ENV" "$D/sub/deep.jsonl" 2>/dev/null)
  tt=$(summary_hits "$tout")
  [ "$jt" = "$tt" ] && ok json-total-matches-table || bad json-total-matches-table "json=$jt table=$tt"
  [ "$(printf '%s' "$jout" | jq -r '.skipped | join(",")' 2>/dev/null)" = SHORT ] \
    && ok json-skipped-array || bad json-skipped-array "$jout"
else
  echo "SKIP - json-parses (jq not installed)"
  echo "SKIP - json-total-matches-table (jq not installed)"
  echo "SKIP - json-skipped-array (jq not installed)"
fi

bash "$SCAN" "$D/a.jsonl" >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] && ok no-secrets-exit-2 || bad no-secrets-exit-2 "rc=$rc"
bash "$SCAN" --secrets "$T/missing.env" "$D/a.jsonl" >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] && ok missing-secrets-exit-2 || bad missing-secrets-exit-2 "rc=$rc"
bash "$SCAN" --secrets "$ENV" "$T/missing.log" >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] && ok missing-log-exit-2 || bad missing-log-exit-2 "rc=$rc"

# A folder argument that is a symlink to a folder is scanned.
ln -s "$D" "$T/linklogs"
out=$(bash "$SCAN" --secrets "$ENV" "$T/linklogs" 2>/dev/null)
case "$out" in *"API_TOKEN"*) ok symlinked-folder-scanned ;; *) bad symlinked-folder-scanned "$out" ;; esac

# A log whose name starts with "-", passed after --, is a file, not a grep flag.
cp "$D/a.jsonl" "$T/-dash.jsonl"
out=$(cd "$T" && bash "$SCAN" --secrets "$ENV" -- -dash.jsonl 2>/dev/null)
case "$out" in *"API_TOKEN"*) ok dash-file-scanned ;; *) bad dash-file-scanned "$out" ;; esac

bash "$SCAN" --secrets "$ENV" "$D/a.jsonl" >/dev/null 2>&1; rc=$?
[ "$rc" = 0 ] && ok hits-still-exit-0 || bad hits-still-exit-0 "rc=$rc"

if [ "$fails" -eq 0 ]; then echo "SECRET LEAK SCAN TESTS PASSED"; exit 0; fi
echo "SECRET LEAK SCAN TESTS FAILED: $fails"
exit 1
