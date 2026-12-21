#!/usr/bin/env bash
# test-update-rules.sh — tests for `install.sh --update-rules`.
#
# The option replaces an old, unedited level section and never an edited one.
# Each test uses a throwaway project and a framework copy whose list of
# released sections holds a made-up old version. Rule numbers: ADR-0011.
#
# usage: scripts/test-update-rules.sh [bash-binary ...]   (default as test-levels.sh)
# Exit 0 = all passed.
set -uo pipefail
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/agf-test-update.XXXXXX"); trap 'rm -rf "$WORK"' EXIT
fails=0
pass() { echo "  ok: $1"; }
fail() { echo "  FAIL: $1"; fails=$((fails+1)); }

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
mkfw() { # mkfw <name> -> FW gets a framework copy with an editable known-sections
  FW="$WORK/$1"; mkdir -p "$FW"
  cp -R "$SRC/scripts" "$SRC/templates" "$SRC/hooks" "$SRC/skills" "$FW/"
}
old_section() { # old_section <level> <out>: a made-up older section; prints its hash
  awk -v e="<!-- /agf:level-$1 -->" '$0 == e { print "<!-- v0.2.0 wording -->" } { print }' \
    "$SRC/templates/instructions/level-$1.md.template" > "$2"
  git hash-object --stdin < "$2"
}
put_old() { # put_old <file> <section>: insert a section above the marker
  local f="$1" line tmp
  line=$(grep -n '^<!-- agf:levels' "$f" | head -1 | cut -d: -f1)
  tmp="$f.old"
  awk -v l="$line" 'NR < l' "$f" > "$tmp" &&
  cat "$2" >> "$tmp" && printf '\n' >> "$tmp" &&
  sed -n "${line},\$p" "$f" >> "$tmp" && mv "$tmp" "$f"
}
outside_snap() { # outside_snap <file> <level> <prefix>: save the bytes outside the section
  local s e
  s=$(start_line "$1" "$2"); e=$(grep -nF "<!-- /agf:level-$2 -->" "$1" | head -1 | cut -d: -f1)
  awk -v b="$s" 'NR < b' "$1" > "$3.pre"
  tail -n +"$((e + 1))" "$1" > "$3.post"
}
outside_same() { # outside_same <file> <level> <prefix>: cmp both outside parts
  local s e
  s=$(start_line "$1" "$2"); e=$(grep -nF "<!-- /agf:level-$2 -->" "$1" | head -1 | cut -d: -f1)
  awk -v b="$s" 'NR < b' "$1" > "$3.now.pre"
  tail -n +"$((e + 1))" "$1" > "$3.now.post"
  cmp -s "$3.pre" "$3.now.pre" && cmp -s "$3.post" "$3.now.post"
}
run_fw() { # run_fw <bash> <level> [args...] -> OUT, ERR, RC from the temp framework
  local b="$1" n="$2"; shift 2
  OUT=$("$b" "$FW/scripts/install.sh" --level "$n" --target . "$@" 2>"$WORK/err-$tag"); RC=$?
  ERR=$(cat "$WORK/err-$tag")
}

for B in "${BASHES[@]}"; do
  tag=${B//\//_}
  echo "== $B: --update-rules =="
  mkfw "fw-upd-${tag}"
  old="$WORK/old-level-2-${tag}.md"
  oldhash=$(old_section 2 "$old")
  printf '2 %s v0.test\n' "$oldhash" > "$FW/templates/instructions/known-sections.txt"
  echo "-- rule 2: a section equal to the current template is skipped"
  newrepo "rule2-${tag}"; run_get "$B" --agent claude
  run_install "$B" 2
  sum=$(cksum < CLAUDE.md)
  run_install "$B" 2 --update-rules
  [[ $RC -eq 0 && "$(cksum < CLAUDE.md)" == "$sum" ]] && grep -qF 'skip (exists): level 2 rules in CLAUDE.md' <<<"$OUT" \
    && pass "rule 2: current section is skipped, with and without --update-rules" \
    || fail "rule 2: current section was not skipped (exit $RC)"
  echo "-- rule 3: an old listed section is noted, then replaced"
  newrepo "rule3-${tag}"; run_get "$B"
  put_old CLAUDE.md "$old"; put_old AGENTS.md "$old"; chmod 640 CLAUDE.md
  outside_snap CLAUDE.md 2 "$WORK/r3-${tag}"
  sum=$(cksum < CLAUDE.md)
  run_fw "$B" 2
  ok=1
  [[ $RC -eq 0 && "$(cksum < CLAUDE.md)" == "$sum" ]] || ok=0
  [[ $(grep -cF 'NOTE: CLAUDE.md has an older level 2 rules section' <<<"$OUT") -eq 1 ]] || ok=0
  grep -qF -- '--update-rules' <<<"$OUT" || ok=0
  run_fw "$B" 2 --update-rules
  [[ $RC -eq 0 ]] || ok=0
  grep -qF 'updated: CLAUDE.md (level 2 rules replaced)' <<<"$OUT" || ok=0
  outside_same CLAUDE.md 2 "$WORK/r3-${tag}" || ok=0
  [[ $(ls -l CLAUDE.md | cut -c1-10) == "-rw-r-----" ]] || ok=0
  [[ -z $(ls CLAUDE.md.agf.* 2>/dev/null) ]] || ok=0
  [[ "$(sed -n '/<!-- agf:level-2 -->/,/<!-- \/agf:level-2 -->/p' CLAUDE.md | git hash-object --stdin)" \
     == "$(git hash-object --stdin < "$SRC/templates/instructions/level-2.md.template")" ]] || ok=0
  [[ $ok -eq 1 ]] && pass "rule 3: old section noted, replaced, bytes outside and mode kept" \
    || fail "rule 3: old-section update failed (exit $RC)"
  echo "-- rule 3: a large file (more than one pipe buffer)"
  newrepo "rule3big-${tag}"; run_get "$B" --agent claude
  put_old CLAUDE.md "$old"
  awk 'BEGIN { for (i = 0; i < 4000; i++) print "a long line of the user, to fill more than one pipe buffer" }' >> CLAUDE.md
  outside_snap CLAUDE.md 2 "$WORK/r3big-${tag}"; ok=1; big="$WORK/big-${tag}"; mkdir -p "$big"
  TMPDIR="$big" run_fw "$B" 2
  [[ $RC -eq 0 ]] && grep -qF 'older level 2 rules section' <<<"$OUT" || ok=0
  TMPDIR="$big" run_fw "$B" 2 --update-rules
  [[ $RC -eq 0 ]] && grep -qF 'updated: CLAUDE.md (level 2 rules replaced)' <<<"$OUT" || ok=0
  outside_same CLAUDE.md 2 "$WORK/r3big-${tag}" || ok=0
  TMPDIR="$big" run_fw "$B" 2
  [[ $RC -eq 0 ]] && grep -qF 'skip (exists): level 2 rules in CLAUDE.md' <<<"$OUT" || ok=0
  [[ -z $(ls -A "$big") ]] || ok=0
  [[ $ok -eq 1 ]] && pass "rule 3: a file of more than 200 KB is noted, replaced and then skipped" \
    || fail "rule 3: a large file failed (exit $RC)"
  newrepo "rule8-${tag}"; run_get "$B"
  put_old CLAUDE.md "$old"; put_old AGENTS.md "$old"; run_fw "$B" 2 --update-rules
  echo "-- rule 8: a replace says the other files are not updated"
  [[ $(grep -cF 'NOTE: other files (for example scripts/verify-closeout.sh and the templates) are not updated by this option; compare them by hand' <<<"$OUT") -eq 1 ]] \
    && pass "rule 8: replace NOTE names verify-closeout.sh and the templates" \
    || fail "rule 8: replace NOTE missing"
  echo "-- rule 4: an edited section is skipped, refused with the option, other files continue"
  newrepo "rule4-${tag}"; run_get "$B"
  put_old CLAUDE.md "$old"; put_old AGENTS.md "$old"
  sed -i.bak 's/v0.2.0 wording/edited by the user/' CLAUDE.md && rm -f CLAUDE.md.bak
  sumc=$(cksum < CLAUDE.md); suma=$(cksum < AGENTS.md)
  run_fw "$B" 2
  ok=1
  [[ $RC -eq 0 && "$(cksum < CLAUDE.md)" == "$sumc" ]] || ok=0
  grep -qF 'skip (exists): level 2 rules in CLAUDE.md' <<<"$OUT" || ok=0
  run_fw "$B" 2 --update-rules
  [[ $RC -eq 1 ]] || ok=0
  [[ "$(cksum < CLAUDE.md)" == "$sumc" ]] || ok=0
  [[ "$(cksum < AGENTS.md)" != "$suma" ]] || ok=0
  grep -qF 'REFUSED: CLAUDE.md level 2 rules were edited; not changed' <<<"$ERR" || ok=0
  grep -qF 'updated: AGENTS.md (level 2 rules replaced)' <<<"$OUT" || ok=0
  [[ $ok -eq 1 ]] && pass "rule 4: edited skipped, refused on stderr, other files continue, exit 1" \
    || fail "rule 4: edited-section behaviour wrong (exit $RC)"
  echo "-- rule 5: a missing known-sections.txt or git is treated as edited"
  mkfw "fw-nolist-${tag}"
  rm -f "$FW/templates/instructions/known-sections.txt"
  newrepo "rule5-${tag}"; run_get "$B" --agent claude
  put_old CLAUDE.md "$old"
  sum=$(cksum < CLAUDE.md)
  run_fw "$B" 2 --update-rules
  ok=1
  [[ $RC -eq 1 && "$(cksum < CLAUDE.md)" == "$sum" ]] || ok=0
  grep -qF 'REFUSED: CLAUDE.md level 2 rules were edited; not changed' <<<"$ERR" || ok=0
  run_fw "$B" 2
  [[ $RC -eq 0 && "$(cksum < CLAUDE.md)" == "$sum" ]] || ok=0
  grep -qF 'skip (exists): level 2 rules in CLAUDE.md' <<<"$OUT" || ok=0
  [[ $ok -eq 1 ]] && pass "rule 5: missing known-sections.txt is treated as edited" \
    || fail "rule 5: missing known-sections.txt was not treated as edited (exit $RC)"
  printf '1 %s v0.test\n' "$oldhash" > "$FW/templates/instructions/known-sections.txt"
  run_fw "$B" 2 --update-rules
  [[ $RC -eq 1 && "$(cksum < CLAUDE.md)" == "$sum" ]] \
    && pass "rule 5: a hash listed only for another level is treated as edited" \
    || fail "rule 5: a hash of another level was accepted (exit $RC)"
  FW="$WORK/fw-upd-${tag}"
  bin="$WORK/bin-${tag}"; mkdir -p "$bin"
  for c in dirname mktemp cp mkdir awk grep tr cat sed mv rm head tail cmp; do
    ln -s "$(command -v "$c")" "$bin/$c"
  done
  newrepo "rule5b-${tag}"; run_get "$B" --agent claude
  put_old CLAUDE.md "$old"; sum=$(cksum < CLAUDE.md)
  OUT=$(PATH="$bin" "$B" "$FW/scripts/install.sh" --level 2 --target . --update-rules 2>&1); RC=$?
  [[ $RC -eq 1 && "$(cksum < CLAUDE.md)" == "$sum" ]] && grep -qF 'level 2 rules were edited; not changed' <<<"$OUT" \
    && pass "rule 5: missing git is treated as edited" \
    || fail "rule 5: missing git was not treated as edited (exit $RC)"
  echo "-- rule 6: level 0 usage, --force and a symlink never change a section"
  newrepo "rule6-${tag}"; run_get "$B" --agent claude
  put_old CLAUDE.md "$old"; sum=$(cksum < CLAUDE.md)
  run_install "$B" 0 --update-rules
  ok=1
  [[ $RC -eq 2 ]] || ok=0
  [[ "$(cksum < CLAUDE.md)" == "$sum" ]] || ok=0
  grep -qF -- '--update-rules needs --level 1, 2 or 3' <<<"$OUT" || ok=0
  FW="$WORK/fw-upd-${tag}"
  run_fw "$B" 2 --force
  [[ $RC -eq 0 && "$(cksum < CLAUDE.md)" == "$sum" ]] || ok=0
  ! grep -qF 'rules replaced' <<<"$OUT" || ok=0
  lnk="$WORK/rule6-link-${tag}.md"
  printf '# own\n<!-- agf:levels -->\n' > "$lnk"
  newrepo "rule6ln-${tag}"; ln -s "$lnk" CLAUDE.md; sum=$(cksum < "$lnk")
  run_fw "$B" 2 --update-rules
  [[ $RC -eq 0 && -L CLAUDE.md && "$(cksum < "$lnk")" == "$sum" ]] && grep -qF 'CLAUDE.md is a symlink or not a regular file' <<<"$OUT" || ok=0
  [[ $ok -eq 1 ]] && pass "rule 6: level 0 exits 2, --force and a symlink leave sections alone" \
    || fail "rule 6: usage/--force/symlink behaviour wrong (exit $RC)"
  newrepo "rule6own-${tag}"; cat "$old" > CLAUDE.md; sum=$(cksum < CLAUDE.md)
  run_fw "$B" 2 --update-rules
  echo "-- rule 6: a damaged section and a file without the marker"
  [[ $RC -eq 0 && "$(cksum < CLAUDE.md)" == "$sum" ]] && grep -qF 'skip (exists): level 2 rules in CLAUDE.md' <<<"$OUT" \
    && pass "rule 6: a file without the agf:levels marker is never changed" \
    || fail "rule 6: a file without the agf:levels marker was changed (exit $RC)"
  newrepo "rule6dmg-${tag}"; run_get "$B" --agent claude
  put_old CLAUDE.md "$old"
  grep -vF '<!-- /agf:level-2 -->' CLAUDE.md > c.tmp && mv c.tmp CLAUDE.md; sum=$(cksum < CLAUDE.md)
  run_fw "$B" 2 --update-rules
  [[ $RC -eq 1 && "$(cksum < CLAUDE.md)" == "$sum" ]] && grep -qF 'damaged level 2 section' <<<"$ERR" \
    && pass "rule 6: a damaged section stops the run and stays unchanged" \
    || fail "rule 6: damaged section handling wrong (exit $RC)"
  echo "-- rule 4: NUL bytes and a save during the update"
  newrepo "rule4nul-${tag}"; run_get "$B" --agent claude
  put_old CLAUDE.md "$old"
  awk -v s='<!-- agf:level-2 -->' '$0 == s { print; getline; printf "%s@NUL@user text\n", $0; next } { print }' CLAUDE.md \
    | sed 's/@NUL@/@/' | tr '@' '\000' > c.tmp && mv c.tmp CLAUDE.md; sum=$(cksum < CLAUDE.md)
  run_fw "$B" 2 --update-rules
  [[ $RC -eq 1 && "$(cksum < CLAUDE.md)" == "$sum" ]] && grep -qF 'REFUSED: CLAUDE.md' <<<"$ERR" \
    && pass "rule 4: a file with a NUL byte is refused and unchanged" \
    || fail "rule 4: a file with a NUL byte was not refused (exit $RC)"
  newrepo "rule4save-${tag}"; run_get "$B" --agent claude
  put_old CLAUDE.md "$old"
  # a fake tail saves a user line into CLAUDE.md while the new file is built
  save="$WORK/save-${tag}"; mkdir -p "$save"
  printf '#!/bin/sh\necho "late user line" >> CLAUDE.md\nexec %s "$@"\n' "$(command -v tail)" > "$save/tail"; chmod +x "$save/tail"
  OUT=$(PATH="$save:$PATH" "$B" "$FW/scripts/install.sh" --level 2 --target . --update-rules 2>&1); RC=$?
  [[ $RC -eq 1 ]] && grep -qF 'late user line' CLAUDE.md && grep -qF 'changed during the update' <<<"$OUT" \
    && grep -qF 'v0.2.0 wording' CLAUDE.md && [[ -z $(ls CLAUDE.md.agf.* 2>/dev/null) ]] \
    && pass "rule 4: a file that changes during the update is kept" \
    || fail "rule 4: a save during the update was lost (exit $RC)"
  # a fake grep saves the file right after the marker check, before the snapshot
  for what in stray-end no-marker; do
    newrepo "rule4early-$what-${tag}"; run_get "$B" --agent claude
    put_old CLAUDE.md "$old"; early="$WORK/early-$what-${tag}"; mkdir -p "$early"
    if [[ $what == stray-end ]]; then edit='printf "early user line\n<!-- /agf:level-2 -->\n" >> CLAUDE.md'
    else edit='grep -v "^<!-- agf:levels" CLAUDE.md > c.tmp; echo "early user line" >> c.tmp; mv c.tmp CLAUDE.md'; fi
    { echo '#!/bin/sh'; echo "PATH='$PATH'"; echo 'grep "$@"; rc=$?'
      echo "if [ \"\$2\" = '^<!-- agf:levels' ] && [ ! -f '$early/done' ]; then touch '$early/done'; $edit; fi"
      echo 'exit $rc'; } > "$early/grep"; chmod +x "$early/grep"
    OUT=$(PATH="$early:$PATH" "$B" "$FW/scripts/install.sh" --level 2 --target . --update-rules 2>&1); RC=$?
    [[ -f "$early/done" && $RC -eq 1 ]] && grep -qF 'early user line' CLAUDE.md && grep -qF 'v0.2.0 wording' CLAUDE.md \
      && grep -qF 'changed during the update' <<<"$OUT" \
      && pass "rule 4: a save before the snapshot is kept ($what)" \
      || fail "rule 4: a save before the snapshot was not handled ($what, exit $RC)"
  done
  echo "-- rule 7: CRLF line ends hash without CR and are never replaced"
  FW="$WORK/fw-upd-${tag}"
  newrepo "rule7-${tag}"; run_get "$B" --agent claude
  put_old CLAUDE.md "$old"
  awk '{ printf "%s\r\n", $0 }' CLAUDE.md > "$WORK/crlf-${tag}.md" && cp "$WORK/crlf-${tag}.md" CLAUDE.md
  sum=$(cksum < CLAUDE.md)
  run_fw "$B" 2
  ok=1
  [[ $RC -eq 0 && "$(cksum < CLAUDE.md)" == "$sum" ]] || ok=0
  grep -qF 'older level 2 rules section' <<<"$OUT" || ok=0
  run_fw "$B" 2 --update-rules
  [[ $RC -eq 1 && "$(cksum < CLAUDE.md)" == "$sum" ]] || ok=0
  grep -qF 'REFUSED: CLAUDE.md has CRLF line ends' <<<"$ERR" || ok=0
  [[ $ok -eq 1 ]] && pass "rule 7: CRLF hash ignores CR; --update-rules refuses and leaves it" \
    || fail "rule 7: CRLF handling wrong (exit $RC)"
done

echo
[[ $fails -eq 0 ]] && echo "UPDATE TESTS PASSED" || echo "UPDATE TESTS FAILED ($fails)"
exit $(( fails > 0 ))
