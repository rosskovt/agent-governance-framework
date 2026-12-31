#!/usr/bin/env bash
# pre-read-env-rewrite.sh — Claude Code PreToolUse hook (matcher: Read|Grep|Bash).
#
# Purpose  : Stop the agent from reading a secrets file that matches
#            ENV_BLOCK_PATTERN: by name, or by a search that would read it. The
#            deny points at ENV_SAFE_USE_HINT: commands that use a secret
#            without showing it. Best effort against a read BY ACCIDENT, not a
#            sandbox; keep real secrets out of the project folder.
# Config   : ENV_BLOCK_PATTERN, ENV_SAFE_USE_HINT, ENV_BASH_GUARD in hooks.config
#            (looked up in the order below).
# Signal   : no output = Claude Code's normal permission check decides. A block
#            prints a PreToolUse "deny"; exit 0 either way. Never print "allow":
#            that skips the user's permission prompt (a real run, ADR-0013).
# Fail-open: missing config or unset pattern => warn on stderr, no output.
# Parsing  : jq -> python3 -> grep heuristic (checks Bash on the raw payload).
# shellcheck disable=SC2053,SC2206  # unquoted on purpose: globs, and splits at "/"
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
HEURISTIC=0; command -v jq >/dev/null 2>&1 || command -v python3 >/dev/null 2>&1 || HEURISTIC=1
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
try: d = json.load(sys.stdin)
except Exception: sys.exit(0)
if k == "tool_name": print(d.get(k) or d.get("toolName") or "")
elif k == "cwd": print(d.get(k) or "")
else: print((d.get("tool_input") or d.get("toolInput") or {}).get(k) or "")' "$1" 2>/dev/null
  else
    printf '%s' "$INPUT" \
      | grep -oE "\"$1\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | head -n1 \
      | sed 's/^[^:]*:[[:space:]]*"//; s/"$//'
  fi
}

# esc: text safe inside a JSON string; a broken JSON answer would block nothing.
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
# Needs set -f, or a name in the glob turns into files of the current folder.
# names=1: as rg: "*" stays in one folder, a glob with "/" counts from the top.
glob_hits() {
  local p="$1" g="$2" pre alts rest a part i n seg at exact=0
  case "$g" in
    *\{*,*\}*)
      pre="${g%%\{*}"; rest="${g#*\{}"; alts="${rest%%\}*}"; rest="${rest#*\}}"
      local IFS=,; for a in $alts; do glob_hits "$p" "$pre$a$rest" && return 0; done
      return 1 ;;
  esac
  [[ ${names:-0} = 1 && $g == */?* ]] && exact=1
  g="${g#/}"; [ "$exact" = 1 ] || g="${g#\*\*/}" # "/x": x in the top folder
  [[ ${names:-0} = 0 && ( $p == $g || $p == */$g ) ]] && return 0
  local IFS=/; seg=($p); n=${#seg[@]}; at=(1)
  for ((i = 1; i <= n; i++)); do
    [[ $exact = 0 && ${seg[i-1]} == $g && ( $i = "$n" || ${names:-0} = 0 ) ]] && return 0
    at[i]=$((1 - exact))
  done
  # "/**/" is also no folder at all. at[i]: the glob so far can end after i parts
  # of the path. Each part of the glob is one pass, so many "**" stay cheap.
  case "$exact/$g" in */\*\*/*|1/*) ;; *) return 1 ;; esac
  case "$g" in */\*\*) g="$g/*" ;; esac
  for part in $g; do
    if [ "$part" = '**' ]; then
      for ((i = 1; i <= n; i++)); do [ "${at[i-1]}" = 1 ] && at[i]=1; done
    else
      for ((i = n; i > 0; i--)); do [[ ${at[i-1]} = 1 && ${seg[i-1]} == $part ]]; at[i]=$((! $?)); done
      at[0]=0
    fi
  done
  [ "${at[n]}" = 1 ]
}
any_glob() { # any_glob <relpath> <globs, one per line>
  local g
  while IFS= read -r g; do
    [ -n "$g" ] && glob_hits "$1" "$g" && return 0
  done <<< "$2"
  return 1
}
# excluded <relpath> <excludes>: one <kind>:<glob> per line. b: --exclude (file
# name), d: --exclude-dir (folder names), a: rg -g '!glob' (either). A glob with
# "/" never counts: its meaning differs between tools; a wrong guess leaks.
excluded() {
  local p="$1" l kind g base part dirs IFS=/
  base="${p##*/}"; dirs=""; case "$p" in */*) dirs="${p%/*}" ;; esac
  while IFS= read -r l; do
    [ -n "$l" ] || continue
    kind="${l%%:*}"; g="${l#*:}"
    case "$g" in */*|'') continue ;; esac
    [[ $kind != d && $base == $g ]] && return 0
    [ "$kind" = b ] && continue
    for part in $dirs; do
      [[ $part == $g ]] && return 0
    done
  done <<< "$2"
  return 1
}
# negated <x>: the Grep filter "!x" as lines for excluded(). "**/" and a
# one-level {a,b} list are resolved. rg reads "(" and a new line as plain text.
negated() (
  set -f; IFS=; pre=""; alts="$1"; rest=""
  case "$1" in
    *\(*|*"$NL"*|*\{,*|*,,*|*,\}*) return ;; # rg skips an empty choice
    *\{*,*\}*) IFS=,; pre="${1%%\{*}"; rest="${1#*\{}"; alts="${rest%%\}*}"; rest="${rest#*\}}" ;;
  esac
  for a in $alts; do a="$pre$a$rest"; printf 'a:%s\n' "${a#\*\*/}"; done
)
# pieces <filter>: Claude Code's Grep splits its filter at white space, and at
# commas outside a closed {} (seen in the real tool, 2.1.358). One per line.
pieces() {
  printf '%s\n' "$1" | LC_ALL=C awk -F '([ \t\r\v\f]|\302\240)+' '{ for (f = 1; f <= NF; f++) {
    split("", in_braces); d = 0; n = length($f)
    for (i = 1; i <= n; i++) { c = substr($f, i, 1); if (c == "{") o[++d] = i
      else if (c == "}" && d) for (j = o[d--]; j < i; j++) in_braces[j] = 1 }
    for (i = 1; i <= n; i++) { c = substr($f, i, 1); printf "%s", (c == "," && !(i in in_braces)) ? "\n" : c }
    print "" } }'
}
# add <one filter>: "!x" goes to X, a name to G. The last match wins, so a name
# after "!x" undoes it.
add() { case "$1" in '') ;; '!'*) X="$X$NL$(negated "${1#!}")" ;; *) G="$G$NL$1"; X="" ;; esac; }
# named <path>: rg without --hidden still reads it, for a "-g" glob names every
# hidden part of the path (rg -g 'config/**' reads config/.env).
named() {
  local part upto="" IFS=/
  for part in $1; do
    upto="$upto${upto:+/}$part"
    case "$part" in .*) any_glob "$2$upto" "$3" || return 1 ;; esac
  done
}
# git_skips <path>: the search in $r skips this git-ignored file. Rules from
# above $r count, but not if they ignore $r itself. And Claude Code (gi=2) runs
# rg 14.1.1 as "rg x ." in $r, which forgets them for files right in $r.
git_skips() {
  local pre rule
  in_r() { git -c core.fsmonitor=false -c core.hooksPath=/dev/null -C "$r" "$@" 2>/dev/null; }
  in_r check-ignore -q -- "$1" || return 1
  pre="$(in_r rev-parse --show-prefix)"; [ -n "$pre" ] || return 0
  in_r check-ignore -q . && return 1
  [ "$gi" = 2 ] || return 0
  case "$1" in */*) return 0 ;; esac
  rule="$(printf '%s\0' "$1" | in_r check-ignore -z --stdin -v | tr '\0' '\n' | head -n 1)"
  [ "$rule" = "$pre.gitignore" ]
}
# exposed <root> <visible_only> <includes> <excludes> <use_gitignore>: print the
# first secret under root that the search would read.
exposed() {
  local s r q here up names="$2" gi="$5"; [ "${nocase:-0}" = 0 ] || shopt -s nocasematch; set -f # callers run this in $( ), so it ends there
  r="$(abs "$1")"; [ -d "$r" ] || r="$(dirname "$r")"
  r="$(cd "$r" 2>/dev/null && pwd)" || return 1; here="$(cd "$CWD" 2>/dev/null && pwd)"
  # An .ignore or .rgignore file can re-include what git ignores: skip git then.
  up="$r"; while [ "$gi" != 0 ] && [ -n "$up" ]; do
    up="${up%/*}"; grep -qs '^!' "$up/.ignore" "$up/.rgignore" && gi=0; done
  if [ "$gi" != 0 ] && find "$r" -maxdepth 8 \( -name .git -o -name node_modules \) -prune -o \( -name .ignore -o -name .rgignore \) -print 2>/dev/null | grep -q .; then gi=0; fi
  while IFS= read -r s; do
    [ -n "$s" ] || continue
    q=""; case "$3|$r" in */*"|$here/"*) q="${r#"$here"/}/" ;; esac
    [ "$2" = 1 ] && [ "$s" != "." ] && hidden "$s" && ! named "$s" "$q" "$3" && continue
    [ -n "$4" ] && [ "$s" != "." ] && excluded "$s" "$4" && continue
    if [ -n "$3" ] && [ "$s" != "." ]; then
      # rg counts a glob with "/" from its own folder, not from the search path.
      if { [ "$names" = 0 ] && any_glob "$s" "$3"; } || any_glob "$q$s" "$3"; then printf '%s' "$s"; return 0; fi
      continue
    fi
    # git-ignored files are skipped, but a glob that names a file reads it (real
    # run: Grep glob ".env*" read an ignored .env). No repo hooks or fsmonitor.
    [ "$gi" != 0 ] && [ "$s" != "." ] && git_skips "$s" && continue
    printf '%s' "$s"; return 0
  done <<< "$(secrets "$1")"
  return 1
}

case "$TOOL" in
  Read) F="$(field file_path)"; matches "$F" && deny "$F"; allow ;;
  Grep)
    # Real runs (2.1.336): Grep reads hidden files, git-ignored ones if named.
    # literal=1 (from an adapter): that agent passes the text on as one filter.
    F="$(field path)"; ASKED="$(field glob)"; G=""; X=""; GI=2
    if [ "$(field literal)" = 1 ]; then # rg drops white space at the end
      add "${ASKED%"${ASKED##*[![:space:]]}"}"; GI=1; else
      while IFS= read -r g; do add "$g"; done <<< "$(pieces "$ASKED")"
    fi
    [ -n "$F" ] && matches "$F" && deny "$F"
    hit="$(exposed "${F:-.}" 0 "$G" "$X" "$GI")"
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

export LC_ALL=C # byte-wise reading: much faster, and file names are bytes anyway
HOOK_PWD="$PWD"
# rg_glob <glob> [i]: late = the excludes after the last include. rg reads each
# --iglob (i) after all -g, in any letter case: then only its excludes count.
rg_glob() {
  [ "${2:-}" = i ] && [ "$nocase" = 0 ] && { nocase=1; excl=""; late=""; }
  case "$1" in '!'*) [ "$nocase" = 1 ] && [ "${2:-}" != i ] && return; excl="$excl${NL}a:${1#!}"; late="$late${NL}a:${1#!}" ;; *) incl="$incl${NL}$1"; late="" ;; esac
}
RE_REDIR='^[0-9]*[<>]+(.*)$'
RECORDS="$(parse "$CMD")"
# The folder each command runs in: cd/pushd move it; ")", "cd -", popd undo it.
OLDCWD=""; SUBSTACK=""; DIRSTACK_S=""; W=()
while IFS= read -r rec; do
  case "$rec" in
    w*) W[${#W[@]}]="${rec#w}"; continue ;;
    '(') SUBSTACK="$CWD${NL}$SUBSTACK"; continue ;;
    ')') if [ -n "$SUBSTACK" ]; then CWD="${SUBSTACK%%"$NL"*}"; SUBSTACK="${SUBSTACK#*"$NL"}"; fi; continue ;;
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
          cd "$HOOK_PWD" 2>/dev/null || true; fi ;;
    esac
  done
  # 2. A recursive search. Skip VAR=value words and sudo/command/exec first.
  while [ $# -gt 0 ]; do
    case "$1" in *=*|sudo|command|exec|time|nice) shift ;; *) break ;; esac
  done
  [ $# -gt 0 ] || continue; prog="${1##*/}"; shift
  # cd/pushd/popd: later segments run in the new folder (cd sub && grep -r x .).
  case "$prog" in
    cd|pushd)
      while [ $# -gt 0 ]; do case "$1" in -[LPe@]*) shift ;; *) break ;; esac; done
      nd="${1:-${HOME:-}}"
      if [ "$nd" = - ]; then
        if [ "$prog" = cd ] && [ -n "$OLDCWD" ]; then nd="$CWD"; CWD="$OLDCWD"; OLDCWD="$nd"; fi; continue
      fi
      # shellcheck disable=SC2088  # a literal ~ in the command text, on purpose
      case "$nd" in '~') nd="${HOME:-}" ;; '~/'*) nd="${HOME:-}/${nd#\~/}" ;; '') continue ;; esac
      nd="$(abs "$nd")"
      if [ -d "$nd" ]; then
        [ "$prog" = pushd ] && DIRSTACK_S="$CWD${NL}$DIRSTACK_S"
        OLDCWD="$CWD"; CWD="$(cd "$nd" && pwd)"
      fi
      continue ;;
    popd)
      [ -n "$DIRSTACK_S" ] && { OLDCWD="$CWD"; CWD="${DIRSTACK_S%%"$NL"*}"; DIRSTACK_S="${DIRSTACK_S#*"$NL"}"; }; continue ;;
  esac
  case "$prog" in grep|egrep|fgrep|rg) ;; *) continue ;; esac
  # rg reads hidden files only with -u -u, -uu, -. or --hidden; one -u does not.
  if [ "$prog" = rg ]; then risky=1; visible=1; else risky=0; visible=0; fi
  ucount=0; incl=""; excl=""; late=""; nocase=0; pattern_seen=0; skip_next=""; targets=""
  for w in "$@"; do
    if [ -n "$skip_next" ]; then
      case "$skip_next" in
        glob|iglob) rg_glob "$w" "${skip_next%glob}" ;;
        excl) excl="$excl${NL}b:$w" ;; excldir) excl="$excl${NL}d:$w" ;;
        incl) incl="$incl${NL}$w" ;;
        dir) [ "$w" = recurse ] && risky=1 ;; pat) pattern_seen=1 ;;
      esac
      skip_next=""; continue
    fi
    case "$w" in
      --recursive|--dereference-recursive|--directories=recurse) [ "$prog" = rg ] || risky=1 ;;
      --hidden) [ "$prog" = rg ] && visible=0 ;; --unrestricted) ucount=$((ucount+1)) ;;
      --exclude=*) excl="$excl${NL}b:${w#*=}" ;; --exclude-dir=*) excl="$excl${NL}d:${w#*=}" ;;
      --include=*) incl="$incl${NL}${w#*=}" ;;
      --glob=*|-g?*) v="${w#--glob=}"; v="${v#-g}"; rg_glob "${v#=}" ;; --iglob=*) rg_glob "${w#*=}" i ;;
      -g|--glob) skip_next=glob ;; --iglob) skip_next=iglob ;; --include) skip_next=incl ;;
      --exclude) skip_next=excl ;; --exclude-dir) skip_next=excldir ;;
      -d|--directories) skip_next=dir ;; -e|-f|--regexp|--file) skip_next=pat ;;
      --*) ;;
      -*) if [ "$prog" = rg ]; then
            case "$w" in *.*) visible=0 ;; esac; [[ $w =~ ^-[.0acFhHiIlLnNopPqsSuUvwxz]+g$ ]] && skip_next=glob
            u="$(printf '%s' "$w" | tr -cd 'u')"; ucount=$((ucount+${#u}))
          else
            case "$w" in *[rR]*) risky=1 ;; esac
          fi ;;
      *) if [ "$pattern_seen" -eq 0 ]; then pattern_seen=1; else targets="$targets${NL}$w"; fi ;;
    esac
  done
  [ "$risky" -eq 1 ] || continue
  [ "$ucount" -ge 2 ] && visible=0
  # A word taken as a target that does not exist is most likely the value of
  # an option we do not know (-A 3): search "." in its place, to be safe.
  t2=""
  while IFS= read -r t; do
    [ -n "$t" ] || continue
    if [ -e "$(abs "$t")" ]; then t2="$t2${NL}$t"; else t2="$t2${NL}."; fi
  done <<< "$targets"
  targets="${t2:-.}"
  # Include and exclude together: grep and rg differ on which wins; deny. A rg
  # without --hidden reads a hidden file only if the last match names it.
  if [ -n "$incl" ]; then excl=""; [ "$visible" = 1 ] && excl="$late"; fi
  while IFS= read -r t; do
    [ -n "$t" ] || continue
    hit="$(exposed "$t" "$visible" "$incl" "$excl" 0)"
    [ -n "$hit" ] && deny "$t/$hit (a recursive search would read it)"
  done <<< "$targets"
done <<< "$RECORDS"
allow
