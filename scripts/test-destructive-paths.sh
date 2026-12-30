#!/usr/bin/env bash
# test-destructive-paths.sh — exempt paths in hooks/pre-write-destructive-scan.sh
# count from the project root. A parent folder named docs or memory must not
# switch the hook off for the whole project.
#
# Every case runs with jq, with python3 only and with neither. Disposable
# folders only; the hook reads events and no file is written by them.
# Usage: bash scripts/test-destructive-paths.sh
# Set SCAN_HOOK=<path> to test another copy of the hook.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOOK="${SCAN_HOOK:-$ROOT/hooks/pre-write-destructive-scan.sh}"
T="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/agf-dpaths.XXXXXX")" && pwd -P)"
trap 'rm -rf "$T"' EXIT
fails=0
PY3="$(python3 -c 'import sys; print(sys.executable)')" || { echo "FAIL - python3 is required"; exit 1; }
for b in cat grep sed tr head dirname readlink; do
  mkdir -p "$T/py" "$T/base" "$T/nolink"
  ln -s "$(command -v "$b")" "$T/py/$b"; ln -s "$(command -v "$b")" "$T/base/$b"
  [ "$b" = readlink ] || ln -s "$(command -v "$b")" "$T/nolink/$b"
done
ln -s "$PY3" "$T/py/python3"

payload() { # payload <file_path> [cwd]
  "$PY3" -c 'import json,sys
d={"tool_name":"Write","tool_input":{"file_path":sys.argv[1],"content":"DELETE FROM agf_check;"}}
if len(sys.argv)>2: d["cwd"]=sys.argv[2]
print(json.dumps(d))' "$@"
}
check() { # check <deny|allow> <name> <file_path> [cwd]; ENVDIR = CLAUDE_PROJECT_DIR
  local want="$1" name="$2" out rc got=allow; shift 2
  out="$(cd "$RUNDIR" && payload "$@" | env PATH="$BINS" CLAUDE_PROJECT_DIR="$ENVDIR" HOOKS_CONFIG= "${BASH:-/bin/bash}" "$P/.claude/hooks/scan.sh" 2>/dev/null)"; rc=$?
  case "$out" in *'"permissionDecision":"deny"'*) got=deny ;; '') ;; *) got=broken ;; esac
  if [ "$rc" -eq 0 ] && [ "$got" = "$want" ]; then echo "ok - $MODE/$PARENT/$name"
  else echo "FAIL - $MODE/$PARENT/$name (exit $rc, want $want, got $got)"; fails=$((fails+1)); fi
}

for PARENT in plain docs memory notes.md; do
  P="$T/$PARENT/my project"; O="$T/$PARENT/outside"
  mkdir -p "$P/.claude/hooks" "$P/docs" "$P/src" "$O/docs"
  cp "$HOOK" "$P/.claude/hooks/scan.sh"
  cp "$ROOT/hooks/hooks.config.example" "$P/.claude/hooks.config"
  ln -s "$P" "$T/$PARENT/alias"; ln -s "$O" "$P/docs/out"; ln -s ../src "$P/docs/in"
  ln -s ../src/x.sql "$P/docs/file.sql"; ln -s loop "$P/docs/loop"
  for MODE in jq python3 neither; do
    case "$MODE" in jq) command -v jq >/dev/null 2>&1 || continue; BINS="$PATH" ;; python3) BINS="$T/py" ;; *) BINS="$T/base" ;; esac
    ENVDIR="$P"; RUNDIR="$P"
    check deny  absolute "$P/src/x.sql"
    check deny  project-root "$P/x.sql"
    check deny  relative src/x.sql "$P"
    check deny  nested-cwd x.sql "$P/src"
    check deny  leave-docs ../x.sql "$P/docs"
    check deny  dots-in-absolute "$P/docs/../src/x.sql"
    check allow docs "$P/docs/x.sql"
    check allow docs-new-folder "$P/docs/new/deep/x.sql"
    check allow memory "$P/memory/x.sql"
    check allow markdown "$P/src/notes.md"
    check allow relative-docs docs/x.sql "$P"
    check allow nested-cwd-docs x.sql "$P/docs"
    check allow no-cwd-docs docs/x.sql
    check deny  outside-docs "$O/docs/x.sql"
    check deny  outside-markdown "$O/x.md"
    check deny  outside-cwd docs/x.sql "$O"
    check deny  look-alike-parent "$P-2/docs/x.sql"
    # shellcheck disable=SC2088 # the hook must not expand it either
    check deny  tilde '~/docs/x.sql' "$P"
    check deny  no-path ""
    check allow link-to-project "$T/$PARENT/alias/docs/x.sql"
    check deny  link-to-project-code "$T/$PARENT/alias/x.sql"
    check deny  link-out-of-project "$P/docs/out/docs/x.sql"
    check deny  link-to-code "$P/docs/in/x.sql"
    check deny  file-link-to-code "$P/docs/file.sql"
    check deny  link-loop "$P/docs/loop/x.sql"
    # Without the variable the hook uses its own place in <project>/.claude/hooks.
    ENVDIR=""; RUNDIR="$O"
    check deny  no-env-code "$P/src/x.sql"
    check allow no-env-docs "$P/docs/x.sql"
    ENVDIR="$T/nonexistent"
    check deny  bad-env-code "$P/src/x.sql"
    check allow bad-env-docs "$P/docs/x.sql"
  done
  MODE=no-readlink; BINS="$T/nolink"; ENVDIR="$P"; RUNDIR="$P"
  check deny  link-unknown "$P/docs/in/x.sql"
  check allow docs "$P/docs/x.sql"
done
[ "$fails" -eq 0 ] && { echo "DESTRUCTIVE PATH TESTS PASSED"; exit 0; }
echo "DESTRUCTIVE PATH TESTS FAILED: $fails"; exit 1
