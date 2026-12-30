#!/usr/bin/env bash
# verify-install.sh — inspect a project's AGF install without executing it.
#
# Usage: scripts/verify-install.sh --level <level> [--target <dir>]
#   beginner | intermediate | advanced, or a number 0 | 1 | 2 | 3.
#   A number N checks levels 0 through N. intermediate checks 0-2.
#
# The default run is static. It never sources the target hooks.config and never
# runs the target memory checker or hooks. Hook and script content is compared
# with the framework's known copies. Different content is reported UNVERIFIED,
# while missing files, bad executable bits and missing settings are FAIL.
# The trusted framework memory checker validates hub content when available;
# Claude runtime behavior is not tested by this command.
set -uo pipefail

FRAMEWORK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LEVEL="" TARGET="$(pwd)"
while [[ $# -gt 0 ]]; do
  if [[ $# -lt 2 ]]; then echo "missing argument for $1" >&2; exit 2; fi
  case "$1" in
    --level)  LEVEL="${2:-}"; shift 2 ;;
    --target) TARGET="${2:-}"; shift 2 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done
case "$LEVEL" in
  beginner) MAX=0 ;; intermediate) MAX=2 ;; advanced) MAX=3 ;;
  0|1|2|3) MAX="$LEVEL" ;;
  *) echo "usage: $0 --level {beginner|intermediate|advanced|0|1|2|3} [--target <dir>]" >&2; exit 2 ;;
esac
[[ -d "$TARGET" ]] || { echo "target dir not found: $TARGET" >&2; exit 2; }
TARGET="$(cd "$TARGET" && pwd -P)" || exit 2
cd "$TARGET" || exit 2

fail=0
unverified=0
ok()   { echo "  ok: $1"; }
bad()  { echo "  FAIL: $1"; fail=1; }
unver() { echo "  UNVERIFIED: $1"; unverified=1; }
info() { echo "  info: $1"; }
need_file() { [[ -f "$1" ]] && ok "$1" || bad "$1 missing"; }
need_dir()  { [[ -f "$1/SKILL.md" ]] && ok "$1/ (static files present)" || bad "$1/SKILL.md missing"; }
PH='\{\{[A-Za-z0-9_-]+\}\}'
placeholder_lines() { local n; n=$(grep -cE "$PH" "$1" 2>/dev/null || true); printf '%s' "${n:-0}"; }
uniq_names() { local n seen=$'\n'; while IFS= read -r n; do
    [[ -n "$n" ]] || continue
    case $seen in *$'\n'"$n"$'\n'*) ;; *) printf '%s\n' "$n"; seen+="$n"$'\n' ;; esac
  done; }
placeholder_names() { grep -oE "$PH" "$1" 2>/dev/null | sed -E 's/^\{\{//; s/\}\}$//' | uniq_names; return 0; }
agf_marked() { grep -q '^<!-- agf:levels' "$1" 2>/dev/null; }
first_heading() { local line; while IFS= read -r line || [[ -n "$line" ]]; do
    case "$line" in '# '*) printf '%s\n' "$line"; return ;; esac
  done < "$1"; }
known_names() { # known_names <template>...; returns 1 when a template is missing
  local t
  for t in "$@"; do [[ -f "$t" ]] || return 1; done
  for t in "$@"; do placeholder_names "$t"; done
  return 0
}
user_placeholders() { # user_placeholders <file>
  local n; n=$(placeholder_lines "$1")
  [[ "$n" -eq 0 ]] || unver "$1 holds $n line(s) with {{...}} text that may be the user's own template syntax and was not judged"
}
judge_known() { # judge_known <file> <known-names> <what>
  local f="$1" known="$2" what="$3" name re="" lines=0 unknown=0
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    re="${re:+$re|}\\{\\{$name\\}\\}"
  done <<<"$known"
  if [[ -n "$re" ]]; then lines=$(grep -cE "$re" "$f" 2>/dev/null || true); lines=${lines:-0}; fi
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    case $'\n'"$known"$'\n' in
      *$'\n'"$name"$'\n'*) ;;
      *) unknown=$((unknown + 1)) ;;
    esac
  done <<<"$(placeholder_names "$f")"
  if [[ "$lines" -gt 0 ]]; then
    bad "$f still has $lines line(s) with {{PLACEHOLDERS}} from the AGF $what:"
    grep -nE "$re" "$f" | head -5 | sed 's/^/        /'
  else
    ok "$f has no {{PLACEHOLDERS}} from the AGF $what"
  fi
  [[ "$unknown" -eq 0 ]] || info "$f has $unknown other {{...}} name(s) outside the AGF $what; each was left alone"
}
judge_template_file() { # judge_template_file <file> <template> <what>
  local f="$1" t="$2" what="$3" hf ht
  if [[ ! -f "$t" ]]; then unver "$f: framework template $t is missing; placeholders were not judged"; return; fi
  hf=$(first_heading "$f"); ht=$(first_heading "$t")
  if [[ -n "$ht" && "$hf" == "$ht" ]]; then
    judge_known "$f" "$(known_names "$t")" "$what"
  else
    user_placeholders "$f"
  fi
}

inspect_copy() { # inspect_copy <installed> <known-copy> <label>
  local got="$1" src="$2" label="$3"
  if [[ ! -f "$got" ]]; then bad "$label missing: $got"; return; fi
  if [[ ! -x "$got" ]]; then bad "$label is not executable: $got (chmod +x '$got')"; else ok "$label has its executable bit"; fi
  if [[ ! -f "$src" ]]; then unver "$label has no framework copy to compare"; return; fi
  if cmp -s "$got" "$src"; then ok "$label matches the framework copy (static content only)"
  else unver "$label differs from the framework copy; custom content and runtime behavior were not tested"; fi
}

section_complete() { # section_complete <file> <level>
  tr -d '\r' < "$1" | awk -v s="<!-- agf:level-$2 -->" -v e="<!-- /agf:level-$2 -->" '
    $0 == s { starts++; if (ends) damaged = 1; next }
    $0 == e { ends++; if (!starts) damaged = 1; next }
    starts && !ends && NF { body++ }
    END { exit !(starts == 1 && ends == 1 && body && !damaged) }'
}

config_value() { # config_value <key> <file>; static text read, never sourced
  awk -v key="$1" '
    { line=$0; sub(/^[[:space:]]+/, "", line)
      sub(/^export[[:space:]]+/, "", line)
      if (line ~ ("^" key "=")) {
        sub("^" key "=", "", line)
        sub(/[[:space:]]+$/, "", line)
        last=line
      }
    } END { print last }' "$2"
}
nonplain_config_lines() { # nonplain_config_lines <file>: line numbers that are not plain KEY=value text
  LC_ALL=C awk '
    function tail(t) { return t == "" || t ~ /^[ \t]+$/ || t ~ /^[ \t]+#/ }
    function plain(s,   rest, i, c) {
      if (index(s, cr)) return 0
      sub(/^[ \t]+/, "", s)
      if (s == "" || s ~ /^#/) return 1
      if (s ~ /^export[ \t]/) sub(/^export[ \t]+/, "", s)
      if (!match(s, /^[A-Za-z_][A-Za-z0-9_]*=/)) return 0
      rest = substr(s, RLENGTH + 1)
      if (substr(rest, 1, 1) == q) {
        i = index(substr(rest, 2), q)
        return i ? tail(substr(rest, i + 2)) : 0
      }
      if (substr(rest, 1, 1) == "\"") {
        for (i = 2; i <= length(rest); i++) {
          c = substr(rest, i, 1)
          if (c == "\"") return tail(substr(rest, i + 1))
          if (c == "$" || c == "`") return 0
          # Bash keeps a backslash here unless one of these follows it.
          if (c == "\\" && (i == length(rest) || index("$`\"\\", substr(rest, i + 1, 1)))) return 0
        }
        return 0
      }
      for (i = 1; i <= length(rest) && index(allowed, substr(rest, i, 1)); i++) ;
      return tail(substr(rest, i))
    }
    BEGIN { cr = sprintf("%c", 13); q = "\047"
      allowed = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_./:@%+,-" }
    !plain($0) { out = out (out == "" ? "" : ", ") NR }
    END { if (out != "") print out }
  ' "$1"
}
reserved_config_lines() { # reserved_config_lines <file>: lines that assign names the shell or hooks read
  LC_ALL=C awk '
    BEGIN { split("PATH IFS ENV UID EUID PPID SHELLOPTS CDPATH GLOBIGNORE POSIXLY_CORRECT LANG CLAUDE_PROJECT_DIR HOOKS_CONFIG", a)
      for (i in a) ex[a[i]] = 1 }
    { s = $0; sub(/^[ \t]+/, "", s); if (s ~ /^export[ \t]+/) sub(/^export[ \t]+/, "", s)
      if (!match(s, /^[A-Za-z_][A-Za-z0-9_]*\+?=/)) next
      n = substr(s, 1, RLENGTH - 1); sub(/\+$/, "", n)
      if ((n in ex) || n ~ /^(BASH|LC_|LD_|DYLD_|GIT_|GREP_|PYTHON)/)
        out = out (out == "" ? "" : ", ") "line " NR " (" n ")" }
    END { if (out != "") print out }' "$1"
}
grep_ere_ok() { # grep_ere_ok <key> <pattern>
  local key="$1" pat="$2" rc
  case "$pat" in
    -*) bad "$key starts with '-', which grep -E would read as an option"; return 1 ;;
  esac
  grep -E "$pat" </dev/null >/dev/null 2>&1; rc=$?
  if [[ $rc -le 1 ]]; then return 0; fi
  bad "$key is not a valid extended regex"
  return 1
}
bash_ere_ok() { # bash_ere_ok <key> <pattern>; same engine as the hooks' [[ =~ ]]
  local key="$1" pat="$2" rc
  ( [[ x =~ $pat ]] ) >/dev/null 2>&1; rc=$?
  if [[ $rc -le 1 ]]; then return 0; fi
  bad "$key is not a valid extended regex for Bash [[ =~ ]]"
  return 1
}
exempt_paths_ok() { # exempt_paths_ok <pattern>: probe the hook's grep decision on nonexistent code paths
  local pat="$1" p hits=0
  for p in /zq/kx.sh /zq/kx.sql /zq/kx.py /zq/kx.ts; do
    grep -qE "$pat" < <(printf '%s' "$p") && hits=$((hits + 1)); done
  if [[ $hits -eq 4 ]]; then bad "SCAN_EXEMPT_PATHS matches every sample path, so the destructive-write hook skips all files"; return; fi
  # The hook matches from the project root, so a parent folder name is no issue.
  for p in /kx.sh /kx.sql /kx.py /kx.ts; do
    grep -qE "$pat" < <(printf '%s' "$p") && hits=$((hits + 1)); done
  if [[ $hits -gt 0 ]]; then unver "SCAN_EXEMPT_PATHS matches ordinary code paths in this project; the destructive-write hook skips those files, inspect by hand"
  else ok "SCAN_EXEMPT_PATHS does not match the sample code paths"; fi
}
# Only accept literal assignments that can be read without shell evaluation.
# A dollar sign in a single-quoted regex is a literal end anchor.
read_setting() {
  local key="$1" raw
  setting=""
  raw=$(config_value "$key" .claude/hooks.config)
  case "$raw" in
    \'*\') setting=${raw:1:${#raw}-2}
      if [[ "$setting" == *"'"* ]]; then unver "$key needs manual inspection"; setting=""; return; fi ;;
    *'$'*|*'`'*) unver "$key is dynamic, unable to check statically"; return ;;
    \"*'\\'*|\"*'\"'*) unver "$key needs manual inspection"; return ;;
    \"*\") setting=${raw:1:${#raw}-2}
      if [[ "$setting" == *'"'* ]]; then unver "$key needs manual inspection"; setting=""; return; fi ;;
    *[!a-zA-Z0-9_./-]*) unver "$key needs manual inspection"; return ;;
    *) setting="$raw" ;;
  esac
  if [[ -z "$setting" && "$key" != INJECT_FILES && "$key" != SCAN_EXEMPT_PATHS ]]; then bad "$key is empty or missing"
  else
    case "$key" in
      PRECOMMIT_SOURCE_PATTERN|TDD_SOURCE_PATTERN)
        grep_ere_ok "$key" "$setting" || { setting=""; return; } ;;
      TDD_TEST_PATTERN)
        grep_ere_ok "$key" "$setting" || { setting=""; return; }
        bash_ere_ok "$key" "$setting" || { setting=""; return; } ;;
      DESTRUCTIVE_PATTERNS|ENV_BLOCK_PATTERN|SCAN_EXEMPT_PATHS)
        grep_ere_ok "$key" "$setting" || { setting=""; return; }
        if [[ "$key" == ENV_BLOCK_PATTERN ]]; then bash_ere_ok "$key" "$setting" || { setting=""; return; }; fi ;;
    esac
    ok "$key inspected as a literal assignment"
  fi
}

echo "Inspecting install (level 0-$MAX) in $TARGET (static, read-only)"

echo "== Level 0 (Beginner): shared state =="
git rev-parse --is-inside-work-tree >/dev/null 2>&1 && ok "git repo" || bad "not a git repo"
INSTR=()
for f in CLAUDE.md AGENTS.md GEMINI.md; do [[ -f "$f" ]] && INSTR+=("$f"); done
if [[ ${#INSTR[@]} -eq 0 ]]; then bad "no agent instruction file (CLAUDE.md, AGENTS.md, or GEMINI.md)"
else
  for f in ${INSTR[@]+"${INSTR[@]}"}; do
    # The agf:levels marker means AGF owns the file. Without it the file is
    # the user's, so {{...}} text is reported as unverified, never failed.
    if agf_marked "$f"; then
      if known=$(known_names "$FRAMEWORK_DIR/templates/CLAUDE.md.template" \
                            "$FRAMEWORK_DIR/templates/AGENTS.md.template"); then
        judge_known "$f" "$known" "instruction templates"
      else
        unver "$f: an AGF instruction template is missing from the framework copy; placeholders were not judged"
      fi
    else
      user_placeholders "$f"
    fi
    grep -q 'SPRINT_STATE.md' "$f" && ok "$f tells the agent to read SPRINT_STATE.md" \
      || bad "$f does not mention SPRINT_STATE.md (the read-state-first rule)"
    if grep -q '^<!-- agf:levels' "$f"; then
      for n in 1 2 3; do
        [[ $n -le $MAX ]] || continue
        section_complete "$f" "$n" && ok "$f has level $n rules" \
          || bad "$f has no complete level $n rules (run scripts/install.sh --level $n from the framework)"
      done
    else
      unver "$f has custom rules without an agf:levels marker; level $MAX rule coverage was not inspected"
    fi
  done
fi
need_file SPRINT_STATE.md
# No marker in these two files: use the template's first "# " heading as the
# ownership signal, then judge only that template's placeholder names.
[[ -f SPRINT_STATE.md ]] && judge_template_file SPRINT_STATE.md \
  "$FRAMEWORK_DIR/templates/SPRINT_STATE.md.template" "SPRINT_STATE template"
for f in STATUS.md BACKLOG.md docs/adr/TEMPLATE.md docs/reports/README.md; do need_file "$f"; done

if [[ $MAX -ge 1 ]]; then
  echo "== Level 1 (Intermediate): workflow =="
  for f in docs/sprints/templates/draft-plan.md docs/sprints/templates/dispatch.md \
           docs/sprints/templates/closeout.md docs/process/QUALITY_GATES.md; do need_file "$f"; done
  inspect_copy scripts/next-backlog-id.sh "$FRAMEWORK_DIR/scripts/next-backlog-id.sh" "scripts/next-backlog-id.sh"
  inspect_copy scripts/close-backlog-task.sh "$FRAMEWORK_DIR/scripts/close-backlog-task.sh" "scripts/close-backlog-task.sh"
fi
if [[ $MAX -ge 2 ]]; then
  echo "== Level 2 (Intermediate): evidence =="
  inspect_copy scripts/verify-closeout.sh "$FRAMEWORK_DIR/scripts/verify-closeout.sh" "scripts/verify-closeout.sh"
  inspect_copy .githooks/pre-commit "$FRAMEWORK_DIR/hooks/pre-commit" ".githooks/pre-commit"
  inspect_copy .githooks/pre-push "$FRAMEWORK_DIR/hooks/pre-push" ".githooks/pre-push"
  hp=$(git config --get core.hooksPath || true)
  [[ "$hp" == ".githooks" ]] && ok "git core.hooksPath = .githooks" \
    || bad "git core.hooksPath is '${hp:-unset}'; expected .githooks (inspect the existing setting before changing it)"
  if [[ -f .claude/hooks.config ]]; then
    ok ".claude/hooks.config present (not sourced)"
    if ! LC_ALL=C tr -d '\000' < .claude/hooks.config | cmp -s - .claude/hooks.config; then
      unver ".claude/hooks.config holds a NUL byte; Bash versions read it differently, inspect by hand"
    elif ! plain_err=$(nonplain_config_lines .claude/hooks.config); then unver ".claude/hooks.config could not be read line by line"
    elif [[ -z "$plain_err" ]]; then ok ".claude/hooks.config holds only plain KEY=value lines"
    else unver ".claude/hooks.config line(s) $plain_err: not a plain KEY=value line; Bash may read it differently, inspect by hand"; fi
    if ! reserved_err=$(reserved_config_lines .claude/hooks.config); then
      unver ".claude/hooks.config could not be read while checking reserved names; inspect by hand"
    elif [[ -n "$reserved_err" ]]; then unver ".claude/hooks.config $reserved_err: sets a reserved shell name, which can stop the hooks from working; inspect by hand"; fi
    for k in PRECOMMIT_SOURCE_PATTERN TDD_TEST_PATTERN TDD_SOURCE_PATTERN; do
      read_setting "$k"
    done
  else
    bad ".claude/hooks.config missing (the git hooks fail open without it)"
  fi
  for s in closeout-evidence-auditor investigation-discipline inventory-first; do need_dir ".claude/skills/$s"; done
fi
if [[ $MAX -ge 3 ]]; then
  echo "== Level 3 (Advanced): full governance =="
  for h in pre-write-destructive-scan session-start-inject-memory pre-read-env-rewrite \
           session-handoff-nudge pre-compact-snapshot post-compact-resume; do
    inspect_copy ".claude/hooks/$h.sh" "$FRAMEWORK_DIR/hooks/$h.sh" ".claude/hooks/$h.sh"
  done
  if [[ ! -f .claude/hooks.config ]]; then bad ".claude/hooks.config missing"
  else
    read_setting BYPASS_SALT
    [[ "$setting" != *'{{GENERATED_AT_INSTALL}}'* ]] || bad "BYPASS_SALT not generated"
    read_setting DESTRUCTIVE_PATTERNS
    read_setting SCAN_EXEMPT_PATHS
    [[ -z "$setting" ]] || exempt_paths_ok "$setting"
    read_setting ENV_BLOCK_PATTERN
    read_setting MEMORY_DIR
    [[ "$setting" == memory ]] || unver "custom memory hub requires manual inspection"
    read_setting INJECT_FILES
    injected=()
    read -r -a injected <<<"$setting"
    for name in ${injected[@]+"${injected[@]}"}; do
      case "$name" in */*|.|..) unver "custom injection path requires manual inspection" ;;
        *) need_file "memory/$name" ;;
      esac
    done
    if [[ -n "$(config_value BACKUP_DIR .claude/hooks.config)" ]]; then
      unver "retire legacy BACKUP_DIR and verify private storage outside this worktree"
    fi
  fi

  SNIP="$FRAMEWORK_DIR/hooks/settings.snippet.json"
  if [[ ! -f .claude/settings.json ]]; then bad ".claude/settings.json missing (merge the hooks snippet into it)"
  elif command -v jq >/dev/null 2>&1; then
    if ! jq empty .claude/settings.json 2>/dev/null; then bad ".claude/settings.json is not valid JSON"
    else
      ok ".claude/settings.json is valid JSON"
      for settings in .claude/settings.json .claude/settings.local.json; do
        [[ -f "$settings" ]] || continue
        jq -e 'type == "object" and .disableAllHooks != true' "$settings" >/dev/null 2>&1 \
          || bad "$settings is invalid or disables hooks"
      done
      Q='[.hooks // {} | to_entries[] | .key as $e | .value[] | (.matcher // "") as $m | .hooks[]? | select(.type == "command") | "\($e) [\($m)] \(.command)"] | .[]'
      have=$(jq -r "$Q" .claude/settings.json) || bad "invalid hook definitions"
      wanted=$(jq -r "$Q" "$SNIP") || bad "invalid framework hook snippet"
      [[ -n "$wanted" ]] || bad "missing expected hook list"
      while IFS= read -r want; do
        grep -qxF "$want" <<<"$have" && ok "hook wired: $want" || bad "hook not wired: $want"
      done <<<"$wanted"
      acw=$(jq -r '.autoCompactWindow // empty' .claude/settings.json)
      [[ -n "$acw" ]] && info "autoCompactWindow = $acw (optional ceiling is ON)" \
        || info "autoCompactWindow not set (optional ceiling is OFF, the default)"
    fi
  else bad "jq not found: cannot check .claude/settings.json (install jq, or check it by hand)"; fi

  need_file .claude/rules/session-handoff.md
  [[ -f .claude/rules/session-handoff.md ]] && judge_template_file .claude/rules/session-handoff.md \
    "$FRAMEWORK_DIR/templates/rules/session-handoff.md.template" "session-handoff template"
  for f in ${INSTR[@]+"${INSTR[@]}"}; do
    grep -q '@.claude/rules/session-handoff.md' "$f" && ok "$f references @.claude/rules/session-handoff.md" \
      || bad "$f does not reference @.claude/rules/session-handoff.md"
  done
  need_file docs/handoffs/TEMPLATE.md
  for f in check-memory-index link-claude-memory worktree-preflight; do
    inspect_copy "scripts/$f.sh" "$FRAMEWORK_DIR/scripts/$f.sh" "scripts/$f.sh"
  done
  for s in data-mutation-sentinel tracker-steward review-triage-validation lead-agent-operating-mode; do
    need_dir ".claude/skills/$s"
  done

  if [[ -f memory/MEMORY.md && -x "$FRAMEWORK_DIR/scripts/check-memory-index.sh" ]]; then
    tmp_root=$(mktemp -d "${TMPDIR:-/tmp}/agf-verify.XXXXXX") || tmp_root=""
    if [[ -n "$tmp_root" ]] && out=$( (cd "$tmp_root" && unset HOOKS_CONFIG && export CLAUDE_PROJECT_DIR="$tmp_root" && \
         "$FRAMEWORK_DIR/scripts/check-memory-index.sh" --hub "$TARGET/memory") 2>&1 ); then
      ok "memory hub content matches its index (trusted framework checker; runtime injection not tested)"
    else
      bad "memory hub content check failed (trusted framework checker):"; printf '%s\n' "$out" | tail -5 | sed 's/^/        /'
    fi
    [[ -z "$tmp_root" ]] || rm -rf "$tmp_root"
  else
    unver "memory hub or trusted framework checker unavailable; memory behavior was not tested"
  fi
fi
# The static/runtime boundary is part of this command's output contract.
left=$(grep -rlE "$PH" --include='*.md' . 2>/dev/null | grep -v '^./.git/' | wc -l | tr -d ' ')
info "$left template file(s) still hold {{PLACEHOLDERS}}; these can be AGF templates or the user's own files. Fill only AGF templates, when you first use one"
info "static checks do not prove Claude hook behavior; runtime was not tested"
echo
if [[ $fail -ne 0 ]]; then
  echo "INSTALL VERIFICATION FAILED (level 0-$MAX); RUNTIME NOT TESTED"; exit 1
elif [[ $unverified -ne 0 ]]; then
  echo "INSTALL VERIFICATION HAS UNVERIFIED ITEMS (level 0-$MAX); RUNTIME NOT TESTED"; exit 1
else
  echo "STATIC INSTALL VERIFIED (level 0-$MAX); RUNTIME NOT TESTED"; exit 0
fi
# The static/runtime boundary is part of this command's output contract.
