#!/usr/bin/env bash
# check-memory-index.sh — validate a memory hub: typed files + MEMORY.md index.
#
# A hub is the repo-tracked memory directory described in
# docs/concepts/04-memory.md. This validator is the enforcement counterpart of
# the single-source rule and of the in-repo symlink: it fails when a memory
# file has no usable frontmatter, when the index and the directory disagree,
# when the session-start injection set names a file that does not exist, or
# when the private agent memory path is a real directory instead of a symlink
# to the hub.
#
# Usage:
#   scripts/check-memory-index.sh [--hub <dir>] [--claude-symlink]
#                                 [--instruction-sync] [--instruction-files <csv>]
#                                 [--staged] [--ci]
#
# Hub resolution: --hub, else MEMORY_DIR from .claude/hooks.config (or
# $HOOKS_CONFIG), else "memory" relative to the repo root.
#
# --staged validates the git INDEX, never the working tree: the hub and the
# root instruction files are exported from the index into a temporary directory
# and every content check runs there. A file staged for deletion is absent, as
# it will be after the commit. Meant for hooks/pre-commit; the plain mode keeps
# reading the working tree for retrospectives and install verification.
#
# --ci skips machine-local checks. Today that is only --claude-symlink: it
# inspects this machine's agent home, which a CI runner does not share.
#
# --claude-symlink also asserts that ~/.claude/projects/<encoded>/memory is a
# symlink resolving to the hub, where <encoded> is the absolute repo root with
# every "/" and " " replaced by "-". A missing path is a warning (the agent has
# never written memory there); a real directory or a foreign symlink is a
# violation, and the fix command is printed.
#
# --instruction-sync asserts that all existing active instruction files among
# CLAUDE.md, AGENTS.md, and GEMINI.md at the repo root are byte-identical.
# --instruction-files <csv> implies --instruction-sync and requires every
# named file (e.g. "CLAUDE.md,AGENTS.md,GEMINI.md") to exist and match.
#
# Skipped by design: MEMORY.md / README.md (index and doc), TEMPLATE_*.md
# (format examples copied by install.sh), hidden files and subdirectories, and
# index targets containing "{{" (unfilled template rows).
#
# Exit: 0 clean · 1 violations · 2 usage / hub not found.
set -u

usage() {
  cat >&2 <<'EOF'
usage: check-memory-index.sh [--hub <dir>] [--claude-symlink]
                             [--instruction-sync] [--instruction-files <csv>]
                             [--staged] [--ci]

  --hub <dir>                memory hub to validate (default: MEMORY_DIR from
                             .claude/hooks.config, else ./memory)
  --claude-symlink           also check that the private agent memory path
                             (~/.claude/projects/<encoded>/memory) is a symlink to the hub
  --instruction-sync         assert existing instruction files (CLAUDE.md,
                             AGENTS.md, GEMINI.md) at repo root are byte-identical
  --instruction-files <csv>  require every listed root file to exist and be
                             byte-identical (implies --instruction-sync)
  --staged                   validate the git index, not the working tree
  --ci                       skip machine-local checks (--claude-symlink)
EOF
  exit 2
}

HUB_ARG=""
CHECK_SYMLINK=0
CI_MODE=0
USE_STAGED=0
CHECK_INSTR_SYNC=0
INSTR_FILES_SET=0
INSTR_FILES_ARG=""
while [ $# -gt 0 ]; do
  case "$1" in
    --hub)
      [ $# -ge 2 ] || usage
      HUB_ARG="$2"; shift 2 ;;
    --claude-symlink) CHECK_SYMLINK=1; shift ;;
    --ci) CI_MODE=1; shift ;;
    --staged) USE_STAGED=1; shift ;;
    --instruction-sync) CHECK_INSTR_SYNC=1; shift ;;
    --instruction-files)
      [ $# -ge 2 ] || usage
      CHECK_INSTR_SYNC=1
      INSTR_FILES_SET=1
      INSTR_FILES_ARG="$2"; shift 2 ;;
    -h|--help) usage ;;
    *) printf 'unknown argument: %s\n' "$1" >&2; usage ;;
  esac
done

violations=0
files_checked=0
index_lines=0
injected=0
symlink_state=""
STRIPPED=""
TARGETS=""
TMP_ROOT=""

warn() { printf '[memory-index] WARN: %s\n' "$1" >&2; }
viol() { printf '[memory-index] FAIL: %s\n' "$1" >&2; violations=$((violations+1)); }

cleanup() {
  [ -z "$TMP_ROOT" ] || rm -rf "$TMP_ROOT"
  [ -z "$STRIPPED" ] || rm -f "$STRIPPED"
  [ -z "$TARGETS" ] || rm -f "$TARGETS"
}
trap cleanup EXIT

ROOT="${CLAUDE_PROJECT_DIR:-}"
if [ -z "$ROOT" ]; then
  ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
fi
ROOT="$(cd "$ROOT" && pwd -P)"

CONFIG=""
for c in "${HOOKS_CONFIG:-}" "$ROOT/.claude/hooks.config" "$PWD/.claude/hooks.config"; do
  if [ -n "$c" ] && [ -f "$c" ]; then CONFIG="$c"; break; fi
done

cfg_memory_dir() { # read one key in a subshell so the config cannot leak in
  # shellcheck source=/dev/null
  ( set +u; . "$CONFIG" >/dev/null 2>&1 || true; printf '%s' "${MEMORY_DIR:-}" )
}
cfg_inject() {
  # shellcheck source=/dev/null
  ( set +u; . "$CONFIG" >/dev/null 2>&1 || true; printf '%s' "${INJECT_FILES:-}" )
}

if [ -n "$HUB_ARG" ]; then
  HUB="$HUB_ARG"
else
  HUB="$(cfg_memory_dir)"
  [ -n "$HUB" ] || HUB="memory"
fi
case "$HUB" in
  /*) : ;;
  *) HUB="$ROOT/$HUB" ;;
esac
if [ -d "$HUB" ]; then HUB="$(cd "$HUB" && pwd -P)"; fi

if [ "$USE_STAGED" -eq 1 ]; then
  case "$HUB" in
    "$ROOT"/*) hub_rel="${HUB#"$ROOT"/}" ;;
    *)
      printf '[memory-index] error: --staged needs the hub inside the repo: %s\n' "$HUB" >&2
      exit 2 ;;
  esac
  TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/memory-index-staged.XXXXXX")" || {
    printf '[memory-index] error: cannot create a temp dir\n' >&2; exit 2; }
  TMP_LIST="$TMP_ROOT/.index-paths"
  export_specs=("$hub_rel" CLAUDE.md AGENTS.md GEMINI.md)
  if [ "$INSTR_FILES_SET" -eq 1 ] && [ -n "$INSTR_FILES_ARG" ]; then
    IFS=',' read -r -a extra_files <<< "$INSTR_FILES_ARG"
    for rf in ${extra_files[@]+"${extra_files[@]}"}; do
      rf="$(printf '%s' "$rf" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
      [ -n "$rf" ] && export_specs+=("$rf")
    done
  fi
  if ! git -C "$ROOT" ls-files -s -z -- "${export_specs[@]}" > "$TMP_LIST"; then
    printf '[memory-index] error: cannot read the git index in %s\n' "$ROOT" >&2
    exit 2
  fi
  # Write each index blob as is: checkout-index would apply eol and smudge
  # filters, and the instruction-sync check compares bytes.
  while IFS= read -r -d '' entry; do
    meta="${entry%%$'\t'*}"; ipath="${entry#*$'\t'}"
    imode="${meta%% *}"; isha="${meta#* }"; isha="${isha%% *}"
    mkdir -p "$TMP_ROOT/$(dirname "$ipath")" || exit 2
    if [ "$imode" = 120000 ]; then
      # A symlink: write its target's index blob in its place, so the checks
      # read what the commit holds. A target outside the index is a violation.
      ilink="$(git -C "$ROOT" cat-file blob "$isha")"
      case "$ilink" in "$ROOT"/*) ilink="${ilink#"$ROOT"/}" ;; /*) ilink="" ;; *) ilink="$(dirname "$ipath")/$ilink" ;; esac
      tline=""
      [ -n "$ilink" ] && tline="$(git -C "$ROOT" ls-files -s -- "$ilink" 2>/dev/null | head -n 1)"
      case "$tline" in
        100*) tsha="${tline#* }"; tsha="${tsha%% *}"
              git -C "$ROOT" cat-file blob "$tsha" > "$TMP_ROOT/$ipath" || exit 2 ;;
        *) viol "$ipath: symlink target is not a file in the git index" ;;
      esac
    else
      git -C "$ROOT" cat-file blob "$isha" > "$TMP_ROOT/$ipath" || {
        printf '[memory-index] error: cannot export the git index\n' >&2; exit 2; }
    fi
  done < "$TMP_LIST"
  rm -f "$TMP_LIST"
  if [ ! -d "$TMP_ROOT/$hub_rel" ]; then
    printf '[memory-index] error: memory hub not found in the git index: %s\n' "$HUB" >&2
    exit 2
  fi
  SCAN_ROOT="$TMP_ROOT"
  SCAN_HUB="$(cd "$TMP_ROOT/$hub_rel" && pwd -P)"
else
  if [ ! -d "$HUB" ]; then
    printf '[memory-index] error: memory hub not found: %s\n' "$HUB" >&2
    exit 2
  fi
  SCAN_ROOT="$ROOT"
  SCAN_HUB="$HUB"
fi
INDEX="$SCAN_HUB/MEMORY.md"

if [ ! -f "$INDEX" ]; then
  viol "no MEMORY.md index in $HUB (every hub needs one; see templates/MEMORY.md.template)"
  printf '[memory-index] hub check FAILED: %d violation(s).\n' "$violations" >&2
  exit 1
fi

STRIPPED="$(mktemp "${TMPDIR:-/tmp}/memory-index.XXXXXX")"
TARGETS="$(mktemp "${TMPDIR:-/tmp}/memory-targets.XXXXXX")"

# Inline-code spans and HTML comments hold format examples, not real index
# lines (same rule as the link check in scripts/verify-framework.sh).
sed -e 's/`[^`]*`//g' "$INDEX" | sed -e '/<!--/,/-->/d' > "$STRIPPED"
grep -oE '\]\([^)]+\.md\)' "$STRIPPED" | sed -e 's/^](//' -e 's/)$//' > "$TARGETS" || true
index_lines="$(wc -l < "$TARGETS" | tr -d ' ')"

while IFS= read -r tgt; do
  [ -n "$tgt" ] || continue
  t="${tgt%%#*}"
  case "$t" in
    ""|http*|mailto:*|*'{{'*) continue ;;
  esac
  if [ ! -e "$SCAN_HUB/$t" ]; then
    # --staged exports only the hub: a target outside it counts when the
    # index holds it (git normalizes the ../ in the path).
    if [ "$USE_STAGED" -eq 1 ] &&
       git -C "$ROOT" ls-files --error-unmatch -- "$hub_rel/$t" >/dev/null 2>&1; then
      continue
    fi
    viol "MEMORY.md index target does not exist: $t"
  fi
done < "$TARGETS"

frontmatter_problems() { # $1 file — prints one problem per line
  awk '
    NR == 1 { if ($0 == "---") { infm = 1 } else { bad = 1 }; next }
    infm && /^---[[:space:]]*$/ { infm = 0; closed = 1; next }
    infm {
      if ($0 ~ /^name:[[:space:]]*[^[:space:]]/) has_name = 1
      if ($0 ~ /^description:[[:space:]]*[^[:space:]]/) has_desc = 1
      if ($0 ~ /^[[:space:]]*type:[[:space:]]*(feedback|project|reference|user)[[:space:]]*$/) has_type = 1
    }
    END {
      if (bad || !closed) { print "frontmatter missing or unterminated (a --- block at the top is required)"; exit }
      if (!has_name) print "frontmatter missing name:"
      if (!has_desc) print "frontmatter missing description:"
      if (!has_type) print "frontmatter type: must be one of feedback|project|reference|user"
    }
  ' "$1"
}

for path in "$SCAN_HUB"/*.md; do
  [ -f "$path" ] || continue
  f="$(basename "$path")"
  case "$f" in
    MEMORY.md|README.md|TEMPLATE_*.md|.*) continue ;;
  esac
  files_checked=$((files_checked+1))
  while IFS= read -r problem; do
    [ -n "$problem" ] || continue
    viol "$f: $problem"
  done <<EOF
$(frontmatter_problems "$path")
EOF
  n="$(grep -cF "]($f)" "$STRIPPED" || true)"
  [ -n "$n" ] || n=0
  if [ "$n" -eq 0 ]; then
    viol "$f: no index line in MEMORY.md (add \"- [Title]($f) — hook\")"
  elif [ "$n" -gt 1 ]; then
    viol "$f: indexed $n times in MEMORY.md (expected exactly one)"
  fi
done

INJECT="$(cfg_inject)"
if [ -z "$CONFIG" ]; then
  warn "no hooks.config found — INJECT_FILES not checked"
elif [ -z "$INJECT" ]; then
  warn "INJECT_FILES is empty — no injection set to check"
else
  # shellcheck disable=SC2086  # INJECT_FILES is a space-separated list by contract
  for f in $INJECT; do
    injected=$((injected+1))
    [ -f "$SCAN_HUB/$f" ] || viol "INJECT_FILES entry missing in hub: $f"
  done
fi

if [ "$CHECK_SYMLINK" -eq 1 ]; then
  if [ "$CI_MODE" -eq 1 ]; then
    printf 'skip: --claude-symlink is machine-local (--ci)\n'
  elif [ -z "${HOME:-}" ]; then
    warn "HOME is unset — cannot check the private memory path"
  else
    encoded="$(printf '%s' "$ROOT" | tr '/ ' '--')"
    private="$HOME/.claude/projects/$encoded/memory"
    if [ -L "$private" ]; then
      resolved="$(cd "$private" 2>/dev/null && pwd -P || true)"
      if [ -n "$resolved" ] && [ "$resolved" = "$HUB" ]; then
        symlink_state="symlink ok"
      else
        symlink_state="symlink wrong"
        viol "private memory path is a symlink to '$(readlink "$private" 2>/dev/null || printf '?')', not to the hub"
        printf '  fix: scripts/link-claude-memory.sh --hub %s\n' "$HUB" >&2
      fi
    elif [ -e "$private" ]; then
      symlink_state="real directory"
      viol "private memory path is a real directory — a private fork of the hub: $private"
      printf '  fix: scripts/link-claude-memory.sh --hub %s --migrate\n' "$HUB" >&2
    else
      symlink_state="absent"
      warn "private memory path does not exist yet (no memory written there): $private"
    fi
  fi
fi

instr_sync_state=""
if [ "$CHECK_INSTR_SYNC" -eq 1 ]; then
  sync_list=()
  sync_missing=0
  if [ "$INSTR_FILES_SET" -eq 1 ]; then
    case "$INSTR_FILES_ARG" in
      *$'\n'*)
        viol "--instruction-files must be a single-line comma-separated list (contains newline)"
        sync_missing=1 ;;
      *)
        if [ -n "$INSTR_FILES_ARG" ]; then
          IFS=',' read -r -a requested_files <<< "$INSTR_FILES_ARG"
          for rf in ${requested_files[@]+"${requested_files[@]}"}; do
            rf="$(printf '%s' "$rf" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
            [ -n "$rf" ] || continue
            if [ ! -f "$SCAN_ROOT/$rf" ]; then
              viol "$rf: missing from the checked tree (required by --instruction-files)"
              sync_missing=1
              continue
            fi
            dup=0
            for existing in ${sync_list[@]+"${sync_list[@]}"}; do
              [ "$existing" = "$rf" ] && { dup=1; break; }
            done
            [ "$dup" -eq 0 ] && sync_list+=("$rf")
          done
        fi
        if [ "$sync_missing" -eq 0 ] && [ "${#sync_list[@]}" -lt 2 ]; then
          viol "--instruction-files requires at least 2 distinct non-empty filenames (got ${#sync_list[@]})"
          sync_missing=1
        fi ;;
    esac
  else
    for rf in CLAUDE.md AGENTS.md GEMINI.md; do
      [ -f "$SCAN_ROOT/$rf" ] && sync_list+=("$rf")
    done
  fi
  if [ "$sync_missing" -eq 0 ]; then
    if [ "${#sync_list[@]}" -lt 2 ]; then
      instr_sync_state="instruction sync n/a (${#sync_list[@]} file)"
    else
      base_f="${sync_list[0]}"
      base_path="$SCAN_ROOT/$base_f"
      base_bytes="$(wc -c < "$base_path" | tr -d ' ')"
      sync_bad=0
      for other_f in "${sync_list[@]:1}"; do
        other_path="$SCAN_ROOT/$other_f"
        if ! cmp -s "$base_path" "$other_path"; then
          other_bytes="$(wc -c < "$other_path" | tr -d ' ')"
          diff_pos="$(cmp "$base_path" "$other_path" 2>&1 || true)"
          viol "$other_f differs from $base_f ($other_bytes vs $base_bytes bytes; $diff_pos) — active instruction files must be byte-identical"
          sync_bad=1
        fi
      done
      if [ "$sync_bad" -eq 0 ]; then
        instr_sync_state="instruction sync ok (${#sync_list[@]} files)"
      else
        instr_sync_state="instruction sync failed"
      fi
    fi
  else
    instr_sync_state="instruction sync failed"
  fi
fi

extra_notes=""
[ -n "$symlink_state" ] && extra_notes="$symlink_state"
if [ -n "$instr_sync_state" ]; then
  extra_notes="${extra_notes:+$extra_notes, }$instr_sync_state"
fi

if [ "$violations" -eq 0 ]; then
  printf 'OK: memory hub %s — %d files, %d index entries, %d injected%s\n' \
    "$HUB" "$files_checked" "$index_lines" "$injected" "${extra_notes:+ ($extra_notes)}"
  exit 0
fi
printf 'Memory hub check FAILED: %d violation(s) in %s.\n' "$violations" "$HUB" >&2
exit 1
