#!/usr/bin/env bash
# pre-read-env-rewrite.sh — Claude Code PreToolUse hook (matcher: Read|Grep|Bash).
#
# Purpose  : Stop the agent from reading a secrets file that matches
#            ENV_BLOCK_PATTERN. The deny says the secrets exist and must not
#            be read or printed, and points at ENV_SAFE_USE_HINT: commands
#            that use a secret without showing it. Checks:
#              Read  file_path matches the pattern
#              Grep  path or glob matches the pattern
#              Bash  a word of the command names a matching file, or a
#                    recursive grep (or rg --hidden / -uu) would search a
#                    folder that holds a matching file, with no exclude for it
#            The Bash check reads the command text (awk): best effort, not a
#            sandbox. Threat model: an agent that reads a secrets file BY
#            ACCIDENT (a repo-wide grep, a cat). An agent that wants the value
#            can always get it; keep real secrets out of the project folder.
# Config   : ENV_BLOCK_PATTERN, ENV_SAFE_USE_HINT, ENV_BASH_GUARD sourced from
#            .claude/hooks.config (see hooks.config.example). Lookup order:
#            $HOOKS_CONFIG -> $CLAUDE_PROJECT_DIR/.claude/hooks.config ->
#            ../hooks.config relative to this script -> alongside this script.
# Signal   : no output = Claude Code's normal permission check decides. A block
#            prints a PreToolUse "deny" (hookSpecificOutput). Exit 0 either way.
#            Never print "approve"/"allow": that skips the user's permission
#            prompt (seen in a real run, ADR-0013).
# Fail-open: missing config or unset pattern => warn on stderr, no output.
# Parsing  : jq -> python3 -> grep heuristic (checks Bash on the raw payload).
set -u

allow() { exit 0; }
warn()  { printf '[pre-read-env-rewrite] %s\n' "$1" >&2; }

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CONFIG=""
for c in "${HOOKS_CONFIG:-}" "${CLAUDE_PROJECT_DIR:-}/.claude/hooks.config" \
         "$SCRIPT_DIR/../hooks.config" "$SCRIPT_DIR/hooks.config"; do
  if [ -n "$c" ] && [ -f "$c" ]; then CONFIG="$c"; break; fi
done
if [ -z "$CONFIG" ]; then
  warn "hooks.config not found — failing open (no env-read guard)"
  allow
fi
# shellcheck source=/dev/null
. "$CONFIG" || { warn "failed to source $CONFIG — failing open"; allow; }
[ -n "${ENV_BLOCK_PATTERN:-}" ] || { warn "ENV_BLOCK_PATTERN unset — failing open"; allow; }

INPUT="$(cat)"
# Parser choice is made once, here: field() runs in a subshell, so it cannot
# set a flag for the caller.
HEURISTIC=0
command -v jq >/dev/null 2>&1 || command -v python3 >/dev/null 2>&1 || HEURISTIC=1
field() { # field <name>: tool_name and cwd are top level, the rest is tool_input
  if command -v jq >/dev/null 2>&1; then
    case "$1" in
      tool_name) printf '%s' "$INPUT" | jq -r '.tool_name // .toolName // ""' 2>/dev/null ;;
      cwd) printf '%s' "$INPUT" | jq -r '.cwd // ""' 2>/dev/null ;;
      *) printf '%s' "$INPUT" | jq -r --arg k "$1" '(.tool_input // .toolInput // {})[$k] // ""' 2>/dev/null ;;
    esac
  elif command -v python3 >/dev/null 2>&1; then
    printf '%s' "$INPUT" | python3 -c '
import json, sys
k = sys.argv[1]
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
if k == "tool_name":
    print(d.get("tool_name") or d.get("toolName") or "")
elif k == "cwd":
    print(d.get("cwd") or "")
else:
    ti = d.get("tool_input") or d.get("toolInput") or {}
    print(ti.get(k) or "")' "$1" 2>/dev/null
  else
    printf '%s' "$INPUT" \
      | grep -oE "\"$1\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | head -n1 \
      | sed 's/^[^:]*:[[:space:]]*"//; s/"$//'
  fi
}

# esc: text safe inside a JSON string. Quotes, backslashes and every control
# character go; a broken JSON answer would not block anything.
esc() { printf '%s' "$1" | tr '\n\t' '  ' | tr -d '"\\' | tr -d '[:cntrl:]'; }
HINT="${ENV_SAFE_USE_HINT:-the safe-use commands in the Security section of CLAUDE.md or AGENTS.md (for example: run the command with the env loaded in a child process; check that a key exists by name only)}"
deny() { # deny <what>
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s is a secrets file. The secrets exist and are set up; do not read, print, copy, or ask for their values. To use a secret, use: %s. For a search, exclude secret files (grep -r --exclude=.env* ..., or rg without --hidden)."}}\n' \
    "$(esc "$1")" "$(esc "$HINT")"
  exit 0
}
matches() { [[ $1 =~ $ENV_BLOCK_PATTERN ]]; }

TOOL="$(field tool_name)"
CWD="$(field cwd)"; [ -n "$CWD" ] || CWD="${CLAUDE_PROJECT_DIR:-$(pwd)}"

abs() { case "$1" in /*) printf '%s' "$1" ;; *) printf '%s/%s' "$CWD" "$1" ;; esac; }
# secrets <root>: every matching file at or under root, one per line, as
# "<path relative to root>". A root that is itself a matching file prints ".".
secrets() {
  local r; r="$(abs "$1")"
  [ -e "$r" ] || return 0
  if [ -f "$r" ]; then matches "$r" && printf '.\n'; return 0; fi
  (cd "$r" 2>/dev/null && find . -maxdepth 8 \( -name .git -o -name node_modules \) -prune -o -type f -print 2>/dev/null) \
    | sed 's#^\./##' | grep -E "$ENV_BLOCK_PATTERN" || true
}
NL=$'\n'
# parse <command>: one awk pass (a bash loop is slow) that reads quotes as the
# shell does. Records: w<word> (quotes removed), s (end of a command: ; | & or
# new line), ( and ) (a subshell: ( ), $( ), backticks). Marks inside quotes
# are text, but $( ) and backticks inside "..." run. Nothing is expanded.
# A # comment and a here-document body (data, not commands) are skipped.
parse() {
  printf '%s' "$1" | awk 'BEGIN { RS = "\001" }
  function flush() { if (have) print "w" w; w = ""; have = 0 }
  {
    s = $0; n = length(s); q = ""; qs = ""; bt = 0; btq = ""; w = ""; have = 0; nh = 0
    for (i = 1; i <= n; i++) {
      c = substr(s, i, 1)
      if (q == "\047") { if (c == "\047") q = ""; else if (c == "\n") w = w " "; else w = w c; continue }
      if (q == "\"") {
        if (c == "\"") q = ""
        else if (c == "\\") { if (i < n) { i++; w = w substr(s, i, 1) } }
        else if (c == "$" && substr(s, i + 1, 1) == "(") { i++; flush(); print "s"; print "("; qs = "\"" qs; q = "" }
        else if (c == "`") { flush(); print "s"; print "("; bt = 1; btq = "\""; q = "" }
        else if (c == "\n") w = w " "; else w = w c
        continue
      }
      if (c == "#" && !have) { j = index(substr(s, i), "\n"); if (j == 0) break; i += j - 2; continue }
      if (substr(s, i, 2) == "<<") { # here-document: remember the whole delimiter word
        flush(); i += 2; if (substr(s, i, 1) == "-") i++
        while (substr(s, i, 1) == " " || substr(s, i, 1) == "\t") i++
        d = ""; for (; i <= n && substr(s, i, 1) !~ /[ \t\n;|&()<>]/; i++) if (substr(s, i, 1) !~ /["\047\\]/) d = d substr(s, i, 1)
        i--; if (d != "") hd[nh++] = d; continue
      }
      if (c == "\047" || c == "\"") { q = c; have = 1 }
      else if (c == " " || c == "\t") flush()
      else if (c == ";" || c == "|" || c == "&" || c == "\n") { flush(); print "s"
        if (c == "\n") { for (k = 0; k < nh; k++) { t = i; f = 0 # skip each body
            while (t < n) { j = index(substr(s, t + 1), "\n"); ln = j ? substr(s, t + 1, j - 1) : substr(s, t + 1)
              t = j ? t + j : n; sub(/^[ \t]+/, "", ln); if (ln == hd[k]) { f = 1; break } }
            if (f) i = t; else break } # no closing line: not a here-document
          nh = 0 } }
      else if (c == "(") { flush(); print "s"; print "("; qs = "p" qs }
      else if (c == ")") { flush(); print "s"; print ")"; if (substr(qs, 1, 1) == "\"") { q = "\""; have = 1 }; qs = substr(qs, 2) }
      else if (c == "`") { flush(); print "s"
        if (bt) { print ")"; bt = 0; q = btq; btq = ""; if (q != "") have = 1 } else { print "("; bt = 1; btq = "" } }
      else if (c == "\\") { if (i < n) { i++; nx = substr(s, i, 1); if (nx != "\n") { w = w nx; have = 1 } } }
      else { w = w c; have = 1 }
    }
    flush(); print "s"
  }'
}
hidden() { case "/$1" in */.*) return 0 ;; *) return 1 ;; esac; }
# glob_hits <relpath> <glob>: the glob matches the file's name, a folder name,
# or its path (as rg, grep, Grep use it). A one-level {a,b} list is expanded.
glob_hits() {
  local p="$1" g="$2" pre alts rest a part
  case "$g" in
    *\{*,*\}*)
      pre="${g%%\{*}"; rest="${g#*\{}"; alts="${rest%%\}*}"; rest="${rest#*\}}"
      local IFS=,
      for a in $alts; do glob_hits "$p" "$pre$a$rest" && return 0; done
      return 1 ;;
  esac
  g="${g#\*\*/}"
  # shellcheck disable=SC2053  # the right side is a glob on purpose
  [[ $p == $g || $p == */$g ]] && return 0
  local IFS=/
  for part in $p; do
    # shellcheck disable=SC2053
    [[ $part == $g ]] && return 0
  done
  return 1
}
any_glob() { # any_glob <relpath> <globs, one per line>
  local g
  while IFS= read -r g; do
    [ -n "$g" ] && glob_hits "$1" "$g" && return 0
  done <<EOF
$2
EOF
  return 1
}
# excluded <relpath> <excludes>: one <kind>:<glob> per line. b: --exclude (file
# name), d: --exclude-dir (folder names), a: rg -g '!glob' (either). A glob with
# "/" never counts: its meaning differs between tools; a wrong guess leaks.
excluded() {
  local p="$1" l kind g base part dirs
  base="${p##*/}"; dirs=""; case "$p" in */*) dirs="${p%/*}" ;; esac
  while IFS= read -r l; do
    [ -n "$l" ] || continue
    kind="${l%%:*}"; g="${l#*:}"
    case "$g" in */*|'') continue ;; esac
    if [ "$kind" != d ]; then
      # shellcheck disable=SC2053  # the right side is a glob on purpose
      [[ $base == $g ]] && return 0
    fi
    if [ "$kind" != b ] && [ -n "$dirs" ]; then
      for part in $(printf '%s\n' "$dirs" | tr '/' '\n'); do
        # shellcheck disable=SC2053
        [[ $part == $g ]] && return 0
      done
    fi
  done <<EOF
$2
EOF
  return 1
}
# exposed <root> <visible_only> <includes> <excludes> <use_gitignore>: print the
# first secret under root that the search would read.
exposed() {
  local s r gi="$5"
  r="$(abs "$1")"; [ -d "$r" ] || r="$(dirname "$r")"
  # An .ignore or .rgignore file can re-include what git ignores: then git's
  # answer is not the search tool's answer, so it is not used.
  if [ "$gi" = 1 ] && find "$r" -maxdepth 8 \( -name .git -o -name node_modules \) -prune -o \( -name .ignore -o -name .rgignore \) -print 2>/dev/null | grep -q .; then gi=0; fi
  while IFS= read -r s; do
    [ -n "$s" ] || continue
    [ "$2" = 1 ] && [ "$s" != "." ] && hidden "$s" && continue
    if [ -n "$3" ] && [ "$s" != "." ]; then
      # Include and exclude both match: the tools differ on which wins; deny.
      if any_glob "$s" "$3"; then printf '%s' "$s"; return 0; fi
      continue
    fi
    [ -n "$4" ] && [ "$s" != "." ] && excluded "$s" "$4" && continue
    # git-ignored files are skipped, but a glob that names a file reads it (real
    # run: Grep glob ".env*" read an ignored .env). No repo hooks or fsmonitor.
    [ "$gi" = 1 ] && [ "$s" != "." ] && git -c core.fsmonitor=false -c core.hooksPath=/dev/null -C "$r" check-ignore -q -- "$s" 2>/dev/null && continue
    printf '%s' "$s"; return 0
  done <<EOF
$(secrets "$1")
EOF
  return 1
}

case "$TOOL" in
  Read)
    F="$(field file_path)"
    matches "$F" && deny "$F"
    allow ;;
  Grep)
    # Real runs (Claude Code 2.1.336): the Grep tool reads hidden files and
    # skips git-ignored ones unless its glob names them.
    F="$(field path)"; G="$(field glob)"
    [ -n "$F" ] && matches "$F" && deny "$F"
    hit="$(exposed "${F:-.}" 0 "$G" "" 1)"
    [ -n "$hit" ] && deny "${F:-.}/$hit"
    allow ;;
  Bash) ;;
  *) allow ;;
esac

[ "${ENV_BASH_GUARD:-on}" = "off" ] && allow
CMD="$(field command)"
# No JSON parser: check the whole raw payload, with JSON punctuation as spaces.
[ "$HEURISTIC" -eq 1 ] && CMD="$(printf '%s' "$INPUT" | tr '{}[],:' ' ' | tr -d '\\"')"
[ -n "$CMD" ] || allow

# Byte-wise reading: much faster, and file names are bytes anyway.
export LC_ALL=C
HOOK_PWD="$PWD"
RE_REDIR='^[0-9]*[<>]+(.*)$'
RECORDS="$(parse "$CMD")"
# The folder each command runs in: cd/pushd move it; ")", "cd -" and popd
# move it back.
OLDCWD=""; SUBSTACK=""; DIRSTACK_S=""; W=()
while IFS= read -r rec; do
  case "$rec" in
    w*) W[${#W[@]}]="${rec#w}"; continue ;;
    '(') SUBSTACK="$CWD
$SUBSTACK"; continue ;;
    ')') if [ -n "$SUBSTACK" ]; then CWD="${SUBSTACK%%"$NL"*}"; SUBSTACK="${SUBSTACK#*"$NL"}"; fi
         continue ;;
  esac
  [ "${#W[@]}" -gt 0 ] || continue
  set -- "${W[@]}"; W=()
  # 1. A word that names a secrets file, also after the shell expands a glob
  #    in it (cat .en*). Options such as --exclude=.env are skipped.
  for w in "$@"; do
    if [[ $w =~ $RE_REDIR ]]; then w="${BASH_REMATCH[1]}"; fi
    w="${w#./}"
    case "$w" in -*|'') continue ;; esac
    matches "$w" && deny "$w"
    case "$w" in
      *[*?[]*)
        if cd "$CWD" 2>/dev/null; then
          for y in $w; do [ -e "$y" ] && matches "$y" && deny "$y"; done
          cd "$HOOK_PWD" 2>/dev/null || true
        fi ;;
    esac
  done
  # 2. A recursive search. Skip VAR=value words and sudo/command/exec first.
  while [ $# -gt 0 ]; do
    case "$1" in *=*|sudo|command|exec|time|nice) shift ;; *) break ;; esac
  done
  [ $# -gt 0 ] || continue
  prog="${1##*/}"; shift
  # cd/pushd/popd: later segments run in the new folder (cd sub && grep -r x .).
  case "$prog" in
    cd|pushd)
      while [ $# -gt 0 ]; do case "$1" in -[LPe@]*) shift ;; *) break ;; esac; done
      nd="${1:-${HOME:-}}"
      if [ "$nd" = - ]; then
        if [ "$prog" = cd ] && [ -n "$OLDCWD" ]; then nd="$CWD"; CWD="$OLDCWD"; OLDCWD="$nd"; fi
        continue
      fi
      # shellcheck disable=SC2088  # a literal ~ in the command text, on purpose
      case "$nd" in '~') nd="${HOME:-}" ;; '~/'*) nd="${HOME:-}/${nd#\~/}" ;; '') continue ;; esac
      nd="$(abs "$nd")"
      if [ -d "$nd" ]; then
        [ "$prog" = pushd ] && DIRSTACK_S="$CWD
$DIRSTACK_S"
        OLDCWD="$CWD"; CWD="$(cd "$nd" && pwd)"
      fi
      continue ;;
    popd)
      [ -n "$DIRSTACK_S" ] && { OLDCWD="$CWD"; CWD="${DIRSTACK_S%%"$NL"*}"; DIRSTACK_S="${DIRSTACK_S#*"$NL"}"; }
      continue ;;
  esac
  case "$prog" in grep|egrep|fgrep|rg) ;; *) continue ;; esac
  # rg reads every non-hidden file; with --hidden/-uu/-. it reads hidden ones too.
  # rg -u -u, -uu, -. or --hidden reads hidden files; one -u does not.
  if [ "$prog" = rg ]; then risky=1; visible=1; else risky=0; visible=0; fi
  ucount=0
  incl=""; excl=""; pattern_seen=0; skip_next=""; targets=""
  for w in "$@"; do
    if [ -n "$skip_next" ]; then
      case "$skip_next" in
        glob) case "$w" in '!'*) excl="$excl
a:${w#!}" ;; *) incl="$incl
$w" ;; esac ;;
        excl) excl="$excl
b:$w" ;;
        excldir) excl="$excl
d:$w" ;;
        incl) incl="$incl
$w" ;;
        dir) [ "$w" = recurse ] && risky=1 ;;
        pat) pattern_seen=1 ;;
      esac
      skip_next=""; continue
    fi
    case "$w" in
      --recursive|--dereference-recursive|--directories=recurse) [ "$prog" = rg ] || risky=1 ;;
      --hidden) [ "$prog" = rg ] && visible=0 ;;
      --unrestricted) ucount=$((ucount+1)) ;;
      --exclude=*) excl="$excl
b:${w#*=}" ;;
      --exclude-dir=*) excl="$excl
d:${w#*=}" ;;
      --include=*) incl="$incl
${w#*=}" ;;
      --glob=*|-g=*) v="${w#*=}"; case "$v" in '!'*) excl="$excl
a:${v#!}" ;; *) incl="$incl
$v" ;; esac ;;
      -g|--glob) skip_next=glob ;;
      --exclude) skip_next=excl ;;
      --exclude-dir) skip_next=excldir ;;
      --include) skip_next=incl ;;
      -d|--directories) skip_next=dir ;;
      -e|-f|--regexp|--file) skip_next=pat ;;
      --*) ;;
      -*) if [ "$prog" = rg ]; then
            case "$w" in *.*) visible=0 ;; esac
            u="$(printf '%s' "$w" | tr -cd 'u')"; ucount=$((ucount+${#u}))
          else
            case "$w" in *[rR]*) risky=1 ;; esac
          fi ;;
      *) if [ "$pattern_seen" -eq 0 ]; then pattern_seen=1; else targets="$targets
$w"; fi ;;
    esac
  done
  [ "$risky" -eq 1 ] || continue
  [ "$ucount" -ge 2 ] && visible=0
  # A word taken as a target that does not exist is most likely the value of
  # an option we do not know (-A 3): search "." in its place, to be safe.
  t2=""
  while IFS= read -r t; do
    [ -n "$t" ] || continue
    if [ -e "$(abs "$t")" ]; then t2="$t2
$t"; else t2="$t2
."; fi
  done <<EOF
$targets
EOF
  targets="$t2"
  [ -n "$targets" ] || targets="."
  while IFS= read -r t; do
    [ -n "$t" ] || continue
    hit="$(exposed "$t" "$visible" "$incl" "$excl" 0)"
    [ -n "$hit" ] && deny "$t/$hit (a recursive search would read it)"
  done <<EOF
$targets
EOF
done <<EOF
$RECORDS
EOF
allow
