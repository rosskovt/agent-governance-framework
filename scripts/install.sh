#!/usr/bin/env bash
# install.sh — copy framework files into a target project by adoption level.
#
# Usage: scripts/install.sh --level {0|1|2|3} [--target <dir>] [--force] [--update-rules]
#   --level N   installs level N's file set ONLY (levels are cumulative by
#               running 0..N yourself; each run installs one level's files)
#               Levels 1-3 add one marked rules section to instruction files
#               made by level 0 (see templates/instructions/).
#   --target    project directory (default: current directory)
#   --force     overwrite existing files (default: NEVER overwrite; skip + warn)
#               never replaces a level rules section
#   --update-rules  replace a completed level rules section with the current
#               template only when its text is an old, unedited release listed
#               in templates/instructions/known-sections.txt. An edited section
#               is refused (exit 1). Needs --level 1, 2 or 3.
#
# Levels (see curriculum/):
#   0  shared state: CLAUDE/AGENTS skeletons, SPRINT_STATE, STATUS, ADR, reports README, BACKLOG
#   1  workflow: sprint plan/dispatch/closeout templates, QUALITY_GATES, shared-backlog scripts
#   2  evidence: verify-closeout.sh, pre-commit + pre-push hooks, 3 skills
#   3  full governance: remaining hooks + config, handoff nudge, compaction
#      snapshot/resume hooks, templates, memory system
#      + memory tools, worktree preflight, remaining skills
set -euo pipefail

FRAMEWORK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LEVEL="" TARGET="$(pwd)" FORCE=0 UPDATE_RULES=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --level)  LEVEL="${2:?}"; shift 2 ;;
    --target) TARGET="${2:?}"; shift 2 ;;
    --force)  FORCE=1; shift ;;
    --update-rules) UPDATE_RULES=1; shift ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done
[[ "$LEVEL" =~ ^[0-3]$ ]] || { echo "usage: $0 --level {0|1|2|3} [--target <dir>] [--force] [--update-rules]" >&2; exit 2; }
[[ $UPDATE_RULES -eq 0 || "$LEVEL" != 0 ]] || { echo "usage: --update-rules needs --level 1, 2 or 3" >&2; exit 2; }
[[ -d "$TARGET" ]] || { echo "target dir not found: $TARGET" >&2; exit 2; }

TARGET=$(cd "$TARGET" && pwd -P)
installed=0 skipped=0 refused=0 replaced=0

# Check the complete destination list before copying. A level is one transaction.
sources=() paths=() created_dirs=() changed=()
put() {
  local src="$FRAMEWORK_DIR/$1" dest="$TARGET/$2" parent
  [[ -e "$src" ]] || { echo "MISSING in framework: $1" >&2; exit 1; }
  parent=$dest
  while [[ "$parent" != "$TARGET" ]]; do
    [[ ! -L "$parent" ]] || { echo "Refusing symlink: $parent" >&2; exit 1; }
    if [[ "$parent" != "$dest" && -e "$parent" && ! -d "$parent" ]]; then
      echo "Not a directory: $parent" >&2; exit 1
    fi
    parent=${parent%/*}
  done
  if [[ -e "$dest" ]]; then
    if ! { [[ -f "$src" && -f "$dest" ]] || [[ -d "$src" && -d "$dest" ]]; }; then
      echo "Conflicting path: $2" >&2; exit 1
    fi
    if [[ $FORCE -eq 0 ]]; then
      echo "  skip (exists): $2"; skipped=$((skipped+1)); return
    fi
    # --force must never remove unrelated files inside an existing skill.
    if [[ -d "$src" ]]; then
      local child
      for child in "$src"/*; do put "${child#"$FRAMEWORK_DIR"/}" "$2/${child##*/}"; done
      return
    fi
  fi
  sources+=("$src"); paths+=("$dest")
}

ensure_parent() {
  [[ "$1" == "$TARGET" ]] && return 0
  [[ ! -L "$1" ]] || exit 1
  if [[ ! -d "$1" ]]; then
    ensure_parent "${1%/*}"
    mkdir "$1"
    created_dirs+=("$1")
  fi
}

finish() {
  local rc=$? i dest
  trap - EXIT INT TERM HUP
  if [[ $rc -ne 0 ]]; then
    for ((i=${#changed[@]}-1; i>=0; i--)); do
      dest=${changed[i]}
      if [[ ! -e "$stage/new$i" && -e "$dest" ]]; then mv "$dest" "$stage/new$i"; fi
      if [[ -e "$stage/old$i" ]]; then mv "$stage/old$i" "$dest"; fi
    done
    for ((i=${#created_dirs[@]}-1; i>=0; i--)); do
      rmdir "${created_dirs[i]}" 2>/dev/null || true
    done
  fi
  rm -rf "$stage"
  exit "$rc"
}

apply_files() {
  local i dest salt
  for ((i=0; i<${#paths[@]}; i++)); do
    dest=${paths[i]}
    cp -R "${sources[i]}" "$stage/new$i"
    if [[ "$dest" == "$TARGET/.claude/hooks.config" ]] && command -v openssl >/dev/null 2>&1; then
      salt=$(openssl rand -hex 8)
      sed "s/{{GENERATED_AT_INSTALL}}/$salt/" "$stage/new$i" > "$stage/salted"
      mv "$stage/salted" "$stage/new$i"
    fi
  done
  for ((i=0; i<${#paths[@]}; i++)); do
    dest=${paths[i]}
    ensure_parent "${dest%/*}"
    [[ ! -L "$dest" ]] || exit 1
    if [[ -e "$dest" && $FORCE -eq 0 ]]; then echo "Path appeared: $dest" >&2; exit 1; fi
    changed+=("$dest")
    if [[ -e "$dest" ]]; then mv "$dest" "$stage/old$i"; fi
    mv "$stage/new$i" "$dest"
    echo "  installed: ${dest#"$TARGET"/}"; installed=$((installed+1))
  done
}

rules_state() { # rules_state <file> <level> -> none | complete | broken
  # complete = one start line, then rule text, then one end line
  tr -d '\r' < "$1" | awk -v s="<!-- agf:level-$2 -->" -v e="<!-- /agf:level-$2 -->" '
    $0 == s { starts++; if (ends) bad = 1; next }
    $0 == e { ends++; if (!starts) bad = 1; next }
    starts && !ends && NF { body++ }
    END { if (!starts && !ends) print "none"
          else if (starts == 1 && ends == 1 && body && !bad) print "complete"
          else print "broken" }'
}

# awk reads its whole input here: an early exit kills tr with SIGPIPE on a large
# file, and pipefail then stops the run.
section_text() { # section_text <file> <level> <out>: the marked section, CR removed
  tr -d '\r' < "$1" | awk -v s="<!-- agf:level-$2 -->" -v e="<!-- /agf:level-$2 -->" '
    $0 == s { on = 1 }
    on { print }
    $0 == e { on = 0 }' > "$3"
}

section_hash() { # section_hash <file>: git blob hash, or nonzero when git is missing
  command -v git >/dev/null 2>&1 || return 1
  git hash-object --stdin < "$1" 2>/dev/null
}

template_hash() { # template_hash <level>: hash of the current section template
  section_hash "$FRAMEWORK_DIR/templates/instructions/level-$1.md.template"
}

known_hash() { # known_hash <level> <hash>: 0 when listed for that level
  local list="$FRAMEWORK_DIR/templates/instructions/known-sections.txt"
  [[ -f "$list" ]] || return 1
  tr -d '\r' < "$list" \
    | awk -v n="$1" -v h="$2" '$1 == n && $2 == h { found = 1 } END { exit !found }'
}

replace_rules() { # replace_rules <file> <name> <level> <section-file> <snapshot>: built from the snapshot
  local f="$1" name="$2" n="$3" section="$4" snap="$5" start end tmp
  start=$(tr -d '\r' < "$snap" | awk -v s="<!-- agf:level-$n -->" '!n && $0 == s { n = NR } END { print n }')
  end=$(tr -d '\r' < "$snap" | awk -v e="<!-- /agf:level-$n -->" '!n && $0 == e { n = NR } END { print n }')
  # same temp file + mv method as the insert: cp -p keeps the file mode
  tmp=$(mktemp "$f.agf.XXXXXX") && cp -p "$f" "$tmp" \
    || { rm -f "${tmp:-}"; echo "  FAIL: cannot create a temp file for $name; file unchanged" >&2; return 1; }
  if ! { awk -v b="$start" 'NR < b' "$snap" > "$tmp" &&
         cat "$section" >> "$tmp" &&
         tail -n +"$((end + 1))" "$snap" >> "$tmp"; }; then
    rm -f "$tmp"
    echo "  FAIL: could not build the updated $name; file unchanged" >&2
    return 1
  fi
  if ! cmp -s "$f" "$snap"; then
    rm -f "$tmp"
    echo "  FAIL: $name changed during the update; your file is kept, run this again" >&2
    return 1
  fi
  if [[ "$(rules_state "$tmp" "$n")" != complete ]] || ! mv -f "$tmp" "$f"; then
    rm -f "$tmp"
    echo "  FAIL: could not update $name; file unchanged" >&2
    return 1
  fi
  echo "  updated: $name (level $n rules replaced)"
  replaced=1
}

add_rules() { # add_rules <level>: insert the level's marked section once per file
  local n="$1" rel name f found=0 line tmp section section_tmp h t snap
  rel="templates/instructions/level-$n.md.template"
  section="$FRAMEWORK_DIR/$rel"
  [[ -f "$section" ]] || { echo "  FAIL: missing framework section $rel" >&2; exit 1; }
  for name in CLAUDE.md AGENTS.md GEMINI.md; do
    f="$TARGET/$name"
    [[ -e "$f" || -L "$f" ]] || continue
    found=1
    if [[ -L "$f" || ! -f "$f" ]]; then
      echo "  NOTE: $name is a symlink or not a regular file; level $n rules not added (by hand: $rel)"
      continue
    fi
    case "$(rules_state "$f" "$n")" in
      complete)
        if ! grep -q '^<!-- agf:levels' "$f"; then  # the user's own file: never changed
          echo "  skip (exists): level $n rules in $name"; continue
        fi
        # every step below reads one snapshot; the replace compares it with the live file
        snap=$(mktemp "${TMPDIR:-/tmp}/agf-snap.XXXXXX") && cat "$f" > "$snap" \
          || { rm -f "${snap:-}"; echo "  FAIL: cannot copy $name to a temp file; file unchanged" >&2; exit 1; }
        if ! tr -d '\000' < "$snap" | cmp -s - "$snap"; then  # awk can cut a line at a NUL byte
          rm -f "$snap"
          if [[ $UPDATE_RULES -eq 1 ]]; then
            echo "  REFUSED: $name has a NUL byte; not changed" >&2; refused=1
          else
            echo "  skip (exists): level $n rules in $name"
          fi
          continue
        fi
        # the checks above read the live file: repeat them on the snapshot
        if [[ "$(rules_state "$snap" "$n")" != complete ]] || ! grep -q '^<!-- agf:levels' "$snap"; then
          rm -f "$snap"
          echo "  FAIL: $name changed during the update; your file is kept, run this again" >&2; exit 1
        fi
        section_tmp=$(mktemp "${TMPDIR:-/tmp}/agf-section.XXXXXX") \
          || { rm -f "$snap"; echo "  FAIL: cannot create a temp file to compare $name; file unchanged" >&2; exit 1; }
        section_text "$snap" "$n" "$section_tmp"
        if h=$(section_hash "$section_tmp") && t=$(template_hash "$n") \
             && [[ -n "$h" && "$h" == "$t" ]]; then
          echo "  skip (exists): level $n rules in $name"
        elif h=$(section_hash "$section_tmp") && [[ -n "$h" ]] && known_hash "$n" "$h"; then
          if [[ $UPDATE_RULES -eq 0 ]]; then
            echo "  NOTE: $name has an older level $n rules section; a newer version exists (add --update-rules to replace it)"
          elif grep -q $'\r' "$snap"; then
            echo "  REFUSED: $name has CRLF line ends; level $n rules not replaced" >&2
            refused=1
          elif ! replace_rules "$f" "$name" "$n" "$section" "$snap"; then
            rm -f "$section_tmp" "$snap"; exit 1
          fi
        elif [[ $UPDATE_RULES -eq 1 ]]; then
          echo "  REFUSED: $name level $n rules were edited; not changed" >&2
          refused=1
        else
          echo "  skip (exists): level $n rules in $name"
        fi
        rm -f "$section_tmp" "$snap"
        continue ;;
      broken) echo "  FAIL: $name has a damaged level $n section. Delete its agf:level-$n lines and the text between them, then run this again. File unchanged." >&2
              exit 1 ;;
    esac
    if ! grep -q '^<!-- agf:levels' "$f"; then
      echo "  NOTE: $name is yours, not changed. Level $n rules are in $rel in the framework copy; add them by hand if the file does not have them already"
      continue
    fi
    line=$(awk '/^<!-- agf:levels/ { print NR; exit }' "$f")
    # temp file in the same folder, so the final mv replaces the file in one step;
    # cp -p first keeps the file mode
    tmp=$(mktemp "$f.agf.XXXXXX") && cp -p "$f" "$tmp" \
      || { rm -f "${tmp:-}"; echo "  FAIL: cannot create a temp file for $name; file unchanged" >&2; exit 1; }
    if ! { awk -v l="$line" 'NR < l' "$f" > "$tmp" &&
           cat "$section" >> "$tmp" &&
           printf '\n' >> "$tmp" &&
           sed -n "${line},\$p" "$f" >> "$tmp"; }; then
      rm -f "$tmp"
      echo "  FAIL: could not build the updated $name; file unchanged" >&2
      exit 1
    fi
    if [[ "$(rules_state "$tmp" "$n")" != complete ]] || ! grep -q '^<!-- agf:levels' "$tmp" || ! mv -f "$tmp" "$f"; then
      rm -f "$tmp"
      echo "  FAIL: could not update $name; file unchanged" >&2
      exit 1
    fi
    echo "  updated: $name (level $n rules added)"
  done
  [[ $found -eq 1 ]] || echo "  NOTE: no CLAUDE.md, AGENTS.md, or GEMINI.md here; level $n rules are in $rel"
}

echo "Installing level $LEVEL into $TARGET"
case "$LEVEL" in
  0)
    put templates/CLAUDE.md.template CLAUDE.md
    put templates/AGENTS.md.template AGENTS.md
    put templates/SPRINT_STATE.md.template SPRINT_STATE.md
    put templates/STATUS.md.template STATUS.md
    put templates/adr.md.template docs/adr/TEMPLATE.md
    put templates/reports-README.md.template docs/reports/README.md
    put templates/BACKLOG.md.template BACKLOG.md
    ;;
  1)
    put templates/sprints/draft-plan.md.template docs/sprints/templates/draft-plan.md
    put templates/sprints/dispatch.md.template docs/sprints/templates/dispatch.md
    put templates/sprints/closeout.md.template docs/sprints/templates/closeout.md
    put templates/QUALITY_GATES.md.template docs/process/QUALITY_GATES.md
    put scripts/next-backlog-id.sh scripts/next-backlog-id.sh
    put scripts/close-backlog-task.sh scripts/close-backlog-task.sh
    echo "  NOTE: chmod +x scripts/next-backlog-id.sh scripts/close-backlog-task.sh"
    ;;
  2)
    put hooks/hooks.config.example .claude/hooks.config
    put scripts/verify-closeout.sh scripts/verify-closeout.sh
    put hooks/pre-commit .githooks/pre-commit
    put hooks/pre-push .githooks/pre-push
    put skills/closeout-evidence-auditor .claude/skills/closeout-evidence-auditor
    put skills/investigation-discipline .claude/skills/investigation-discipline
    put skills/inventory-first .claude/skills/inventory-first
    echo "  NOTE: use scripts/manage-hooks.py from the framework to enable hooks after reviewing the config"
    echo "  NOTE: chmod +x scripts/verify-closeout.sh .githooks/pre-commit .githooks/pre-push"
    ;;
  3)
    put hooks/hooks.config.example .claude/hooks.config
    put hooks/pre-write-destructive-scan.sh .claude/hooks/pre-write-destructive-scan.sh
    put hooks/session-start-inject-memory.sh .claude/hooks/session-start-inject-memory.sh
    put hooks/pre-read-env-rewrite.sh .claude/hooks/pre-read-env-rewrite.sh
    put hooks/session-handoff-nudge.sh .claude/hooks/session-handoff-nudge.sh
    put hooks/pre-compact-snapshot.sh .claude/hooks/pre-compact-snapshot.sh
    put hooks/post-compact-resume.sh .claude/hooks/post-compact-resume.sh
    put hooks/settings.snippet.json .claude/hooks/settings.snippet.json
    put templates/handoff.md.template docs/handoffs/TEMPLATE.md
    put templates/rules/session-handoff.md.template .claude/rules/session-handoff.md
    put templates/MEMORY.md.template memory/MEMORY.md
    put templates/memory/feedback.md.template memory/TEMPLATE_feedback.md
    put templates/memory/project.md.template memory/TEMPLATE_project.md
    put templates/memory/reference.md.template memory/TEMPLATE_reference.md
    put templates/memory/user.md.template memory/TEMPLATE_user.md
    put scripts/check-memory-index.sh scripts/check-memory-index.sh
    put scripts/link-claude-memory.sh scripts/link-claude-memory.sh
    put scripts/worktree-preflight.sh scripts/worktree-preflight.sh
    put skills/data-mutation-sentinel .claude/skills/data-mutation-sentinel
    put skills/tracker-steward .claude/skills/tracker-steward
    put skills/review-triage-validation .claude/skills/review-triage-validation
    put skills/lead-agent-operating-mode .claude/skills/lead-agent-operating-mode
    echo "  NOTE: use scripts/manage-hooks.py enable --advanced after reviewing the config"
    echo "  NOTE: the level 3 rules below add the line @.claude/rules/session-handoff.md; add it by hand only to an instruction file of your own"
    echo "  NOTE: optional: add autoCompactWindow to settings for your own auto-compaction ceiling (see hooks/COMPACTION.md in the framework repo); the key is read at session start only"
    echo "  NOTE: add '.compact-snapshot-*.md' to .gitignore if your handoff dir is tracked"
    echo "  NOTE: hooks/README.md in the framework repo has a copy-paste self-test for every hook"
    ;;
esac

stage=$(mktemp -d "$TARGET/.agf-install.XXXXXX")
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
apply_files
# File copies are complete. Rule updates are independent per file, so a
# declined update must not silently undo copies already reported as installed.
changed=()
created_dirs=()
if [[ "$LEVEL" == 3 ]]; then
  config="$TARGET/.claude/hooks.config"
  # An earlier Intermediate install may have left the stock placeholder.
  placeholder="BYPASS_SALT='{{GENERATED_AT_INSTALL}}'"
  if [[ -f "$config" && ! -L "$config" ]] && grep -qxF "$placeholder" "$config"; then
    command -v openssl >/dev/null || { echo "Missing openssl for salt generation" >&2; exit 1; }
    salt=$(openssl rand -hex 8)
    cp -p "$config" "$stage/before"
    cp -p "$stage/before" "$stage/config"
    sed "s/^$placeholder$/BYPASS_SALT='$salt'/" "$stage/before" > "$stage/config"
    cmp -s "$stage/before" "$config" || { echo "Config changed during install" >&2; exit 1; }
    mv "$stage/config" "$config"
    echo "  updated: generated missing BYPASS_SALT in .claude/hooks.config"
  fi
fi
if [[ "$LEVEL" -ge 1 ]]; then add_rules "$LEVEL"; fi
[[ $replaced -eq 0 ]] || echo "  NOTE: other files (for example scripts/verify-closeout.sh and the templates) are not updated by this option; compare them by hand"

echo
echo "Done: $installed installed, $skipped skipped (existing files never overwritten without --force)."
echo "Next: open the matching curriculum page: curriculum/level-$LEVEL.md — fill {{PLACEHOLDERS}} before first use."
[[ $refused -eq 0 ]] || exit 1
