#!/usr/bin/env bash
# test-secret-scan-real.sh — secret scan cases that run the real gitleaks
# (skipped when it is not installed). Helpers come from test-secret-scan.sh.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
# shellcheck disable=SC2034  # read by the sourced file
SECRET_SCAN_HELPERS_ONLY=1
# shellcheck source=scripts/test-secret-scan.sh
. scripts/test-secret-scan.sh

case_m_real_gitleaks() {
  local token blocked clean
  if ! command -v gitleaks >/dev/null 2>&1; then
    echo "skip - real-gitleaks (not installed)"
    return 0
  fi
  new_repo m-real-gitleaks
  token="$(openssl rand -hex 18)"
  printf 'token = "ghp_%s"\n' "$token" > "$REPO/app.js"
  git -C "$REPO" add app.js
  commit_case "$REPO"
  if [ "$STATUS" -ne 0 ] && [ "$HEAD_BEFORE" = "$HEAD_AFTER" ] \
     && contains "$OUT" 'secret scan found a possible secret'; then
    blocked=1
  else
    blocked=0
  fi

  git -C "$REPO" reset -q
  printf 'hello\n' > "$REPO/app.js"
  git -C "$REPO" add app.js
  commit_case "$REPO"
  if [ "$STATUS" -eq 0 ] && [ "$HEAD_BEFORE" != "$HEAD_AFTER" ]; then
    clean=1
  else
    clean=0
  fi

  if [ "$blocked" -eq 1 ] && [ "$clean" -eq 1 ]; then
    ok real-gitleaks
  else
    bad real-gitleaks
  fi
}

# n. The .gitleaks.toml example in hooks/README.md keeps gitleaks' default
#    rules: a real-looking token still blocks the commit with it in place.
case_n_readme_allowlist_keeps_defaults() {
  local token
  if ! command -v gitleaks >/dev/null 2>&1; then
    echo "skip - readme-allowlist (not installed)"
    return 0
  fi
  new_repo n-readme-allowlist
  sed -n '/^```toml$/,/^```$/p' hooks/README.md | sed '1d;$d' > "$REPO/.gitleaks.toml"
  if [ ! -s "$REPO/.gitleaks.toml" ]; then
    bad "readme-allowlist (no toml example in hooks/README.md)"
    return 0
  fi
  token="$(openssl rand -hex 18)"
  printf 'token = "ghp_%s"\n' "$token" > "$REPO/app.js"
  git -C "$REPO" add app.js .gitleaks.toml
  commit_case "$REPO"
  if [ "$STATUS" -ne 0 ] && [ "$HEAD_BEFORE" = "$HEAD_AFTER" ]; then
    ok readme-allowlist
  else
    bad readme-allowlist
  fi
}

case_m_real_gitleaks
case_n_readme_allowlist_keeps_defaults

echo
if [ "$FAIL" -eq 0 ]; then
  echo "SECRET SCAN REAL TESTS PASSED"
  exit 0
fi
echo "$FAIL case(s) failed"
exit 1
