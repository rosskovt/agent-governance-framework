#!/usr/bin/env bash
# test-levels.sh — graduation test for install.sh levels 1-3.
#
# Builds throwaway projects, installs Beginner with get.sh, then runs
# install.sh levels 1, 2, 3 with the given bash. After each level it checks:
# one marked section per file, byte-identical instruction files, no leftover
# placeholders, no dangling repo paths, sections in order, the level marker
# still last, and a second run changing nothing. It also checks that a user's
# own CLAUDE.md and a symlinked CLAUDE.md are left alone with a NOTE, and that
# the handoff nudge is silent by default and fires only with a threshold.
#
# usage: scripts/test-levels.sh [bash-binary ...]   (default: bash on PATH,
#        plus /bin/bash when it differs, so macOS bash 3.2 is covered)
# Exit 0 = all passed.
set -uo pipefail
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/agf-test-levels.XXXXXX"); trap 'rm -rf "$WORK"' EXIT
fails=0
pass() { echo "  ok: $1"; }
fail() { echo "  FAIL: $1"; fails=$((fails+1)); }

no_dangling() { # no_dangling <file>: every repo path and root .md name must exist
  local f="$1" tok bad=0
  if [[ ! -f "$f" ]]; then fail "$f missing (cannot check its paths)"; return 1; fi
  if grep -qF 'none yet/' "$f" || grep -qF 'none yet.md' "$f" \
     || grep -qE '(^|[^0-9])0 rows' "$f"; then
    fail "$f has a dangling placeholder value (none yet/... or 0 rows)"
    bad=1
  fi
  for tok in $(sed -E 's#https?://[^[:space:])>]+##g' "$f" \
      | grep -oE '(docs|scripts|memory|\.claude|\.githooks)/[A-Za-z0-9._/-]*' \
      | sed 's/\.*$//' | sort -u); do
    [[ -e "$tok" ]] || { fail "$f points at a missing path: $tok"; bad=1; }
  done
  for tok in $(sed -E 's#https?://[^[:space:])>]+##g' "$f" \
      | grep -oE '([^A-Za-z0-9_/.-]|^)[A-Z_]+\.md' | sed -E 's/^[^A-Z_]//' | sort -u); do
    case "$tok" in CLAUDE.md|AGENTS.md|GEMINI.md) continue ;; esac
    [[ -e "$tok" ]] || { fail "$f points at a missing file: $tok"; bad=1; }
  done
  [[ $bad -eq 0 ]] && pass "$f has no dangling paths"
  return "$bad"
}

BASHES=("$@")
if [[ ${#BASHES[@]} -eq 0 ]]; then
  BASHES=("$(command -v bash)")
  [[ -x /bin/bash && "$(command -v bash)" != /bin/bash ]] && BASHES+=(/bin/bash)
fi

newrepo() { # newrepo <name> -> creates and cds into a fresh git repo
  mkdir -p "$WORK/$1" && cd "$WORK/$1" && git init -q -b main . \
    && git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m init
}
run_get() { # run_get <bash> [args...] -> output in $OUT, exit in $RC
  local b="$1"; shift
  OUT=$(AGF_SOURCE="$SRC" "$b" -s -- "$@" < "$SRC/get.sh" 2>&1); RC=$?
}
run_install() { # run_install <bash> <level> -> output in $OUT, exit in $RC
  local b="$1" n="$2"; shift 2
  OUT=$("$b" "$SRC/scripts/install.sh" --level "$n" --target . "$@" 2>&1); RC=$?
}
start_line() { grep -nF "<!-- agf:level-$2 -->" "$1" | head -1 | cut -d: -f1; }
section_count() { grep -cF "<!-- agf:level-$2 -->" "$1" || true; }

hook_tmp="$WORK/hook-tmp"; mkdir -p "$hook_tmp"
hook_cfg() { # hook_cfg <name> [threshold line] -> prints the config path
  local cfg="$WORK/hook-$1.config"
  printf "HANDOFF_DIR='handoffs'\n" > "$cfg"
  if [[ -n "${2:-}" ]]; then printf '%s\n' "$2" >> "$cfg"; fi
  printf '%s' "$cfg"
}
hook_transcript() { # hook_transcript <tokens> -> prints the transcript path
  local tr="$WORK/hook-$1.jsonl"
  printf '{"message":{"usage":{"input_tokens":%s,"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}\n' "$1" > "$tr"
  printf '%s' "$tr"
}
hook_run() { # hook_run <config> <transcript> <session> -> OUT, RC
  OUT=$(printf '{"hook_event_name":"UserPromptSubmit","session_id":"%s","transcript_path":"%s"}' "$3" "$2" \
    | TMPDIR="$hook_tmp" HOOKS_CONFIG="$1" "$HOOK_BASH" "$SRC/hooks/session-handoff-nudge.sh" 2>&1); RC=$?
}
hook_silent() { # hook_silent <label> <config> <transcript> <session>
  hook_run "$2" "$3" "$4"
  if [[ $RC -eq 0 && -z "$OUT" && ! -e "$hook_tmp/session-handoff-nudge-$4" ]]; then
    pass "$1"
  else
    fail "$1 (exit $RC, output: $OUT)"
  fi
}

for B in "${BASHES[@]}"; do
  HOOK_BASH=$B tag=${B//\//_}
  echo "-- session-handoff-nudge under $B: off by default, fires only with a threshold"
  hook_silent "nudge is silent with no threshold key" \
    "$(hook_cfg unset)" "$(hook_transcript 320000)" "off-unset-${tag}"
  hook_silent "nudge is silent at 0" \
    "$(hook_cfg zero 'HANDOFF_TOKEN_THRESHOLD=0')" "$(hook_transcript 320000)" "off-zero-${tag}"
  hook_silent "nudge treats 00 as 0 and stays silent" \
    "$(hook_cfg zeros 'HANDOFF_TOKEN_THRESHOLD=00')" "$(hook_transcript 320000)" "off-zeros-${tag}"
  hook_silent "nudge is silent on a threshold that overflows to a negative number" \
    "$(hook_cfg huge 'HANDOFF_TOKEN_THRESHOLD=9223372036854775808')" "$(hook_transcript 320000)" "off-huge-${tag}"
  hook_silent "nudge is silent on a threshold that wraps to a small number" \
    "$(hook_cfg wrap 'HANDOFF_TOKEN_THRESHOLD=18446744073709551617')" "$(hook_transcript 320000)" "off-wrap-${tag}"
  hook_silent "nudge is silent on a non-numeric threshold" \
    "$(hook_cfg text 'HANDOFF_TOKEN_THRESHOLD=abc')" "$(hook_transcript 320000)" "off-text-${tag}"
  hook_run "$(hook_cfg on 'HANDOFF_TOKEN_THRESHOLD=300000')" "$(hook_transcript 320000)" "on-above-${tag}"
  if [[ $RC -eq 0 && "$OUT" == *'"hookEventName":"UserPromptSubmit"'* \
        && "$OUT" == *'Context threshold crossed (~320000 tokens'* \
        && -e "$hook_tmp/session-handoff-nudge-on-above-${tag}" ]]; then
    pass "nudge fires at 300000 with a 320000-token transcript"
  else
    fail "nudge did not fire above the threshold (exit $RC, output: $OUT)"
  fi
  hook_silent "nudge is silent at 300000 with a 250000-token transcript" \
    "$(hook_cfg on 'HANDOFF_TOKEN_THRESHOLD=300000')" "$(hook_transcript 250000)" "on-below-${tag}"
done

for B in "${BASHES[@]}"; do
  echo "== $B ($("$B" -c 'echo $BASH_VERSION')) =="
  tag=${B//\//_}

  echo "-- Beginner install"
  newrepo "grad-${tag}"
  run_get "$B"
  [[ $RC -eq 0 ]] && pass "Beginner installed" || { fail "Beginner exit $RC"; echo "$OUT"; }
  cmp -s CLAUDE.md AGENTS.md && pass "instruction files start byte-identical" \
    || fail "Beginner instruction files differ"
  [[ $(tail -n 1 CLAUDE.md) == '<!-- agf:levels (higher levels add their rules above this line; keep it) -->' ]] \
    && pass "level marker is last after Beginner" || fail "level marker not last after Beginner"
  ! grep -q '<!-- agf:level-1 -->' CLAUDE.md && pass "no level rules at Beginner" \
    || fail "level 1 section present before level 1"
  above="$WORK/above-${tag}.md"
  awk '/^<!-- agf:levels/{exit} {print}' CLAUDE.md > "$above"

  prev=0
  for n in 1 2 3; do
    echo "-- level $n"
    run_install "$B" "$n"
    [[ $RC -eq 0 ]] && pass "level $n installed (exit 0)" || { fail "level $n exit $RC"; echo "$OUT"; }
    for f in CLAUDE.md AGENTS.md; do
      [[ -f "$f" ]] || { fail "$f missing after level $n"; continue; }
      [[ $(section_count "$f" "$n") -eq 1 ]] && pass "$f has level $n section once" \
        || fail "$f has level $n section $(section_count "$f" "$n") times"
      grep -qF "<!-- /agf:level-$n -->" "$f" && pass "$f has the level $n end marker" \
        || fail "$f lacks the level $n end marker"
      ! grep -q '{{' "$f" && pass "$f has no {{ placeholders" || fail "$f still has {{"
      [[ $(tail -n 1 "$f") == '<!-- agf:levels (higher levels add their rules above this line; keep it) -->' ]] \
        && pass "$f keeps the level marker last" || fail "$f level marker is not last"
      no_dangling "$f"
    done
    cmp -s CLAUDE.md AGENTS.md && pass "instruction files byte-identical after level $n" \
      || fail "instruction files differ after level $n"

    if [[ $n -eq 2 ]]; then
      intake=$(grep -nF '### Session intake card' CLAUDE.md | head -1 | cut -d: -f1 || true)
      count=$(grep -nF '### Reviewer count' CLAUDE.md | head -1 | cut -d: -f1 || true)
      [[ -n "$intake" && -n "$count" && "$intake" -lt "$count" ]] \
        && pass "level 2 has the session intake card before the reviewer count" \
        || fail "level 2 intake card order wrong (intake ${intake:-none}, count ${count:-none})"
    fi

    line=$(start_line CLAUDE.md "$n")
    [[ -n "$line" && "$line" -gt "$prev" ]] && pass "level $n section is after level $((n - 1))" \
      || fail "level $n section order wrong (line ${line:-none}, prev $prev)"
    prev=$line
    awk '/^<!-- agf:level-1 -->/{exit} {print}' CLAUDE.md > "$WORK/above-now-${tag}.md"
    cmp -s "$above" "$WORK/above-now-${tag}.md" && pass "text above the level sections is unchanged" \
      || fail "level $n changed the level-0 text"

    sum_c=$(cksum < CLAUDE.md); sum_a=$(cksum < AGENTS.md)
    run_install "$B" "$n"
    [[ $RC -eq 0 ]] && pass "level $n re-run exit 0" || { fail "level $n re-run exit $RC"; echo "$OUT"; }
    [[ "$(cksum < CLAUDE.md)" == "$sum_c" && "$(cksum < AGENTS.md)" == "$sum_a" ]] \
      && pass "level $n re-run changed neither file" || fail "level $n re-run changed a file"
    grep -qF "skip (exists): level $n rules in CLAUDE.md" <<<"$OUT" \
      && grep -qF "skip (exists): level $n rules in AGENTS.md" <<<"$OUT" \
      && pass "level $n re-run reports both sections already present" \
      || fail "level $n re-run did not report the existing sections"
    [[ $(section_count CLAUDE.md "$n") -eq 1 ]] && pass "level $n re-run did not duplicate the section" \
      || fail "level $n section duplicated on re-run"
  done

  echo "-- --target from another working directory"
  newrepo "grad-target-${tag}"
  run_get "$B"
  cd "$SRC" || exit 1
  OUT=$("$B" "$SRC/scripts/install.sh" --level 1 --target "$WORK/grad-target-${tag}" 2>&1); RC=$?
  [[ $RC -eq 0 ]] && grep -q '<!-- agf:level-1 -->' "$WORK/grad-target-${tag}/CLAUDE.md" \
    && pass "--target was updated from the framework directory" \
    || { fail "--target not updated from another cwd (exit $RC)"; echo "$OUT"; }
  grep -qF 'updated: CLAUDE.md (level 1 rules added)' <<<"$OUT" \
    && pass "--target update names the file, not a path" || fail "--target update message wrong"
  cd "$WORK/grad-target-${tag}" || exit 1

  echo "-- a user's own CLAUDE.md is not changed"
  newrepo "grad-own-${tag}"
  printf '# My rules\nBe careful.\n' > CLAUDE.md
  sum=$(cksum < CLAUDE.md)
  run_get "$B" --agent claude
  run_install "$B" 1
  [[ "$(cksum < CLAUDE.md)" == "$sum" ]] && pass "own CLAUDE.md unchanged" || fail "own CLAUDE.md changed"
  grep -qF 'CLAUDE.md is yours, not changed' <<<"$OUT" && pass "own-file NOTE printed" \
    || fail "own-file NOTE missing"
  grep -qF 'Level 1 rules are in templates/instructions/level-1.md.template' <<<"$OUT" \
    && pass "own-file NOTE names the section file" || fail "own-file NOTE lacks the section path"
  ! grep -q '<!-- agf:level-1 -->' CLAUDE.md && pass "no level 1 section in the own file" \
    || fail "level 1 section written into the own file"

  echo "-- a symlinked CLAUDE.md is not changed"
  newrepo "grad-lnk-${tag}"
  outside="$WORK/claude-target-${tag}.md"
  printf '# Outside rules\nBe careful.\n<!-- agf:levels (marker) -->\n' > "$outside"
  ln -s "$outside" CLAUDE.md
  sum=$(cksum < "$outside")
  run_install "$B" 1
  [[ -L CLAUDE.md && "$(cksum < "$outside")" == "$sum" ]] \
    && pass "symlink and target unchanged" || fail "symlink or target changed"
  grep -qF 'CLAUDE.md is a symlink or not a regular file; level 1 rules not added' <<<"$OUT" \
    && pass "symlink NOTE printed" || fail "symlink NOTE missing"
  grep -qF '(by hand: templates/instructions/level-1.md.template)' <<<"$OUT" \
    && pass "symlink NOTE names the section file" || fail "symlink NOTE lacks the section path"

  echo "-- a damaged section is refused by the installer and the verifier"
  newrepo "grad-bad-${tag}"; run_get "$B" --agent claude
  chmod 600 CLAUDE.md; run_install "$B" 1
  [[ $(ls -l CLAUDE.md | cut -c1-10) == "-rw-------" && -z $(ls CLAUDE.md.agf.* 2>/dev/null) ]] \
    && pass "file mode kept, no temp file left" || fail "mode changed or temp file left"
  sed -i.bak '/<!-- \/agf:level-1 -->/d' CLAUDE.md && rm -f CLAUDE.md.bak; sum=$(cksum < CLAUDE.md)
  run_install "$B" 1
  [[ $RC -ne 0 && "$(cksum < CLAUDE.md)" == "$sum" ]] && grep -q 'damaged level 1 section' <<<"$OUT" \
    && pass "installer refuses, file unchanged" || fail "damaged section accepted (exit $RC)"
  OUT=$("$B" "$SRC/scripts/verify-install.sh" --level 1 --target . 2>&1)
  grep -q 'FAIL: CLAUDE.md has no complete level 1 rules' <<<"$OUT" && pass "verifier reports it" || fail "verifier accepts it"

  echo "-- no instruction file at all"
  newrepo "grad-none-${tag}"
  run_install "$B" 1
  [[ $RC -eq 0 ]] && grep -qF 'no CLAUDE.md, AGENTS.md, or GEMINI.md here' <<<"$OUT" \
    && pass "one NOTE when no instruction file exists" || fail "missing no-instruction-file NOTE"
done

echo
[[ $fails -eq 0 ]] && echo "LEVEL TESTS PASSED" || echo "LEVEL TESTS FAILED ($fails)"
exit $(( fails > 0 ))
