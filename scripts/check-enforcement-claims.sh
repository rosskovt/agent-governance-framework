#!/usr/bin/env bash
# check-enforcement-claims.sh — a doc line that says a rule is "enforced by
# <file>" must name a file that exists AND that a shipped hook or CI example
# actually runs. A rule enforced by a person at closeout is not a hook claim.
#
# A claim is a line matching (case-insensitive)
#   enforc(ed|es|ing|e( it)?)( mechanically| automatically)? (by|with)
# Scanned: every tracked *.md and *.template file except CHANGELOG.md (a
# release history, not a claim). "enforced in <file>" is not a claim: it names
# a location, not a checker.
#
# The first file token after the match is resolved relative to the claiming
# file's folder, then the root, then scripts/, then hooks/. It passes when it
# is itself a shipped hook (hooks/pre-commit, hooks/pre-push, hooks/*.sh listed
# in hooks/settings.snippet.json) or when its basename appears on an invoking
# line of a shipped hook or of a CI example (templates/github/*.yml.template,
# .github/workflows/*.yml). Comments and lines whose first word is a message
# command (echo, warn, ...) do not count as invoking.
#
# Usage: scripts/check-enforcement-claims.sh [<root>]
#        <root> defaults to `git rev-parse --show-toplevel`.
# Exit:  0 no failure · 1 any claim failed · 2 usage / not a git repo.
set -u

CLAIM_RE='enforc(ed|es|ing|e( it)?)( mechanically| automatically)? (by|with) '
GIT_HOOKS=' pre-commit pre-push commit-msg pre-merge-commit '
MSG_WORDS=' echo printf warn info die bad ok note '
BT='`'

usage() { echo "usage: $0 [<root>]" >&2; exit 2; }

[ $# -le 1 ] || usage
if [ $# -eq 1 ]; then
  root=$1
else
  root=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "not a git repo" >&2; exit 2; }
fi
[ -n "$root" ] && [ -d "$root" ] || { echo "not a directory: $root" >&2; exit 2; }
git -C "$root" rev-parse --git-dir >/dev/null 2>&1 || { echo "not a git repo: $root" >&2; exit 2; }
root=$(CDPATH='' cd -- "$root" && pwd) || exit 2

RUNNERS=$(mktemp "${TMPDIR:-/tmp}/enforcement-claims.XXXXXX") || { echo "cannot create a temp file" >&2; exit 2; }
trap 'rm -f "$RUNNERS"' EXIT

# name_re <file name>: an extended regex that matches the name only as a whole
# file name, not inside a longer one (od.sh must not match good.sh).
name_re() {
  printf '(^|[^A-Za-z0-9_.-])%s($|[^A-Za-z0-9_.-])' "$(printf '%s' "$1" | sed 's/[][\.*^$+?(){}|/]/\\&/g')"
}

is_shipped_hook() { # $1 = resolved path
  local p=$1 base
  case "$p" in "$root"/hooks/*) ;; *) return 1 ;; esac
  [ "$(dirname "$p")" = "$root/hooks" ] || return 1
  base=$(basename "$p")
  case "$GIT_HOOKS" in *" $base "*) return 0 ;; esac
  if [ -f "$root/hooks/settings.snippet.json" ] &&
     grep -qE -- "$(name_re "$base")" "$root/hooks/settings.snippet.json"; then
    return 0
  fi
  return 1
}

collect_runners() { # $1 = hook or CI example file
  local f=$1 line first
  [ -f "$f" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line=${line%% #*}
    line=${line#"${line%%[![:space:]]*}"}
    [ -n "$line" ] || continue
    case "$line" in \#*) continue ;; esac
    first=${line%%[[:space:]]*}
    case "$MSG_WORDS" in *" $first "*) continue ;; esac
    printf '%s\n' "$line" >>"$RUNNERS"
  done <"$f"
}

collect_runners "$root/hooks/pre-commit"
collect_runners "$root/hooks/pre-push"
# A hooks/*.sh file runs only when settings.snippet.json wires it.
for runner_src in "$root"/hooks/*.sh; do
  is_shipped_hook "$runner_src" && collect_runners "$runner_src"
done
for runner_src in "$root"/templates/github/*.yml.template "$root"/.github/workflows/*.yml; do
  collect_runners "$runner_src"
done

is_invoked() { # $1 = basename
  [ -s "$RUNNERS" ] || return 1
  grep -qE -- "$(name_re "$1")" "$RUNNERS"
}

resolve_token() { # $1 = token, $2 = claiming file (root-relative); prints path
  local tok=$1 dir cand
  dir=$(dirname "$2")
  for cand in "$root/$dir/$tok" "$root/$tok" "$root/scripts/$tok" "$root/hooks/$tok"; do
    if [ -f "$cand" ]; then
      # Normalize ./ and ../ so the hook checks see a plain $root/... path.
      printf '%s/%s' "$(CDPATH='' cd -- "$(dirname "$cand")" && pwd)" "$(basename "$cand")"
      return 0
    fi
  done
  return 1
}

is_file_token() {
  [ -n "$1" ] || return 1
  case "$1" in
    */*|*.sh|*.mjs|*.js|*.ts|*.py|*.yml|*.yaml|*.json|*.template) return 0 ;;
    pre-commit|pre-push|commit-msg|pre-merge-commit) return 0 ;;
  esac
  return 1
}

trim_word() { # strip punctuation around a bare word, keep path characters
  local w=$1
  while [ -n "$w" ]; do
    case "$w" in
      [A-Za-z0-9_./-]*) break ;;
      *) w=${w#?} ;;
    esac
  done
  while [ -n "$w" ]; do
    case "$w" in
      *','|*';'|*':'|*'!'|*'?'|*')'|*']'|*'}'|*'"'|*"'"|*'>') w=${w%?} ;;
      *.) w=${w%.} ;;
      *) break ;;
    esac
  done
  printf '%s' "$w"
}

first_file_token() { # $1 = text after the claim; prints the first file token
  local s=$1 n i=0 c buf='' rest span tok
  n=${#s}
  while [ "$i" -lt "$n" ]; do
    c=${s:i:1}
    case "$c" in
      '`')
        if [ -n "$buf" ]; then
          tok=$(trim_word "$buf")
          if is_file_token "$tok"; then printf '%s' "$tok"; return 0; fi
          buf=''
        fi
        rest=${s:i+1}
        span=${rest%%$BT*}
        [ "$span" = "$rest" ] && return 0
        tok=$(trim_word "$span")
        tok=${tok%%[[:space:]]*}
        if is_file_token "$tok"; then printf '%s' "$tok"; return 0; fi
        i=$((i + 2 + ${#span}))
        ;;
      ']')
        if [ -n "$buf" ]; then
          tok=$(trim_word "$buf")
          buf=''
          if is_file_token "$tok"; then printf '%s' "$tok"; return 0; fi
        fi
        if [ "${s:i+1:1}" = '(' ]; then
          rest=${s:i+2}
          span=${rest%%)*}
          if [ "$span" != "$rest" ]; then
            tok=${span%%#*}
            if is_file_token "$tok"; then printf '%s' "$tok"; return 0; fi
            i=$((i + 3 + ${#span}))
            continue
          fi
        fi
        i=$((i + 1))
        ;;
      [[:space:]])
        if [ -n "$buf" ]; then
          tok=$(trim_word "$buf")
          buf=''
          if is_file_token "$tok"; then printf '%s' "$tok"; return 0; fi
        fi
        i=$((i + 1))
        ;;
      *)
        buf=$buf$c
        i=$((i + 1))
        ;;
    esac
  done
  if [ -n "$buf" ]; then
    tok=$(trim_word "$buf")
    if is_file_token "$tok"; then printf '%s' "$tok"; fi
  fi
}

claims=0
failed=0

check_file() { # $1 = root-relative path of a tracked doc
  local f=$1 num rest line token resolved reason display
  while IFS=$'\t' read -r num rest; do
    claims=$((claims + 1))
    line=$(sed -n "${num}p" "$root/$f")
    reason=''
    token=$(first_file_token "$rest")
    if [ -z "$token" ]; then
      reason='names no file'
    elif resolved=$(resolve_token "$token" "$f"); then
      if ! is_shipped_hook "$resolved" && ! is_invoked "$(basename "$resolved")"; then
        reason="$token is not run by any shipped hook or CI example"
      fi
    else
      reason="names a file that does not exist: $token"
    fi
    if [ -n "$reason" ]; then
      display=$line
      display=${display#"${display%%[![:space:]]*}"}
      display=${display%"${display##*[![:space:]]}"}
      if [ "${#display}" -gt 160 ]; then display=${display:0:160}; fi
      printf 'FAIL %s:%s: %s: %s\n' "$f" "$num" "$reason" "$display"
      failed=$((failed + 1))
    fi
  done < <(LC_ALL=C awk -v re="$CLAIM_RE" '{ if (match(tolower($0), re)) print NR "\t" substr($0, RSTART + RLENGTH) }' "$root/$f")
}

while IFS= read -r f; do
  case "$f" in
    CHANGELOG.md|*/CHANGELOG.md) continue ;;
  esac
  case "$f" in
    *.md|*.template) ;;
    *) continue ;;
  esac
  [ -f "$root/$f" ] && check_file "$f"
done < <(git -C "$root" ls-files)

printf '%s claim(s) checked, %s failed\n' "$claims" "$failed"
[ "$failed" -eq 0 ] || exit 1
exit 0
