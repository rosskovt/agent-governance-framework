#!/usr/bin/env bash
# secret-leak-scan.sh — count secret values in session logs, never print one.
# A measure (ADR-0016), like trace-check.sh: it always exits 0 when it
# scanned, whether it found hits or not.
#
# Usage: scripts/secret-leak-scan.sh --secrets <dotenv-file> [--json]
#          [--min-length N] [--recursive] <file|dir>...
#   <dir>          every regular file directly in it; with --recursive, every
#                  regular file below it. Files are read as bytes.
#   --secrets F    dotenv file, parsed line by line (never sourced)
#   --min-length N values shorter than N (default 8) are not searched
#   --recursive    descend into sub-folders of a directory argument
#   --json         {"files_scanned":F,"keys_searched":K,"skipped":[...],
#                  "hits":[{"file":...,"key":...,"plain":n,"json":n,
#                  "base64":n}],"total":H}
#
# Forms counted per value: plain, json (JSON-escaped) and base64 (the value at
# any of the three byte offsets inside a base64 blob).
# Table: plain json base64 total  KEY  file, then one summary line.
# Exit: 0 = scanned; 2 = usage error, unreadable secrets file, missing path.
set -u
export LC_ALL=C

usage() {
  echo "usage: secret-leak-scan.sh --secrets <dotenv-file> [--json] [--min-length N] [--recursive] <file|dir>..." >&2
  exit 2
}

secrets=""
mode=table
minlen=8
recursive=0
paths=()
while [ $# -gt 0 ]; do
  case "$1" in
    --secrets) [ $# -ge 2 ] || usage; secrets=$2; shift ;;
    --json) mode=json ;;
    --min-length) [ $# -ge 2 ] || usage; minlen=$2; shift ;;
    --recursive) recursive=1 ;;
    --) shift; while [ $# -gt 0 ]; do paths+=("$1"); shift; done; break ;;
    -h|--help) usage ;;
    -*) echo "secret-leak-scan: unknown option: $1" >&2; usage ;;
    *) paths+=("$1") ;;
  esac
  shift
done
[ -n "$secrets" ] || usage
case "$minlen" in ''|*[!0-9]*) echo "secret-leak-scan: --min-length needs a number" >&2; usage ;; esac
[ ${#paths[@]} -gt 0 ] || usage
if [ ! -f "$secrets" ] || [ ! -r "$secrets" ]; then
  echo "secret-leak-scan: cannot read secrets file: $secrets" >&2
  exit 2
fi
for p in "${paths[@]}"; do
  if [ ! -e "$p" ]; then echo "secret-leak-scan: no such file or folder: $p" >&2; exit 2; fi
  if [ ! -f "$p" ] && [ ! -d "$p" ]; then echo "secret-leak-scan: not a file or folder: $p" >&2; exit 2; fi
  [ -r "$p" ] || { echo "secret-leak-scan: cannot read: $p" >&2; exit 2; }
done

W="$(mktemp -d "${TMPDIR:-/tmp}/agf-sls.XXXXXX")" || { echo "secret-leak-scan: cannot create temp dir" >&2; exit 2; }
trap 'rm -rf "$W"' EXIT
chmod 700 "$W"

# --- dotenv, parsed without sourcing -------------------------------------
keys=()
vals=()
malformed=0
while IFS= read -r raw || [ -n "$raw" ]; do
  raw=${raw%$'\r'}
  lead=${raw%%[![:space:]]*}
  line=${raw#"$lead"}
  [ -n "$line" ] || continue
  case "$line" in \#*) continue ;; esac
  case "$line" in
    export[[:space:]]*)
      line=${line#export}
      lead=${line%%[![:space:]]*}
      line=${line#"$lead"}
      ;;
  esac
  case "$line" in
    *=*) key=${line%%=*}; val=${line#*=} ;;
    *) malformed=$((malformed + 1)); continue ;;
  esac
  tail=${key##*[![:space:]]}
  key=${key%"$tail"}
  case "$key" in
    [A-Za-z_]*) ;;
    *) malformed=$((malformed + 1)); continue ;;
  esac
  case "$key" in
    *[!A-Za-z0-9_]*) malformed=$((malformed + 1)); continue ;;
  esac
  if [ ${#val} -ge 2 ]; then
    case "$val" in
      \'*\') val=${val:1:$((${#val} - 2))} ;;
      \"*\") val=${val:1:$((${#val} - 2))} ;;
    esac
  fi
  # Last assignment wins, like dotenv loaders.
  idx=-1
  i=0
  while [ $i -lt ${#keys[@]} ]; do
    if [ "${keys[$i]}" = "$key" ]; then idx=$i; break; fi
    i=$((i + 1))
  done
  if [ $idx -ge 0 ]; then
    vals[$idx]=$val
  else
    keys+=("$key")
    vals+=("$val")
  fi
done < "$secrets"

b64_core() { # $1 value, $2 offset k -> the blob-independent core, or empty
  local v=$1 k=$2 blen drop enc
  blen=${#v}
  enc=$( { if [ "$k" -gt 0 ]; then head -c "$k" /dev/zero; fi; printf '%s' "$v"; } | base64 | tr -d '\n' )
  case $k in 0) drop=0 ;; 1) drop=2 ;; *) drop=3 ;; esac
  enc=${enc:$drop}
  if [ $(( (k + blen) % 3 )) -ne 0 ]; then enc=${enc%????}; fi
  enc=${enc%%=*}
  [ ${#enc} -ge 8 ] || enc=""
  printf '%s' "$enc"
}

S_key=()
S_plain=()
S_json=()
S_c0=()
S_c1=()
S_c2=()
skipped=()
i=0
while [ $i -lt ${#keys[@]} ]; do
  key=${keys[$i]}
  v=${vals[$i]}
  if [ -z "$v" ] || [ ${#v} -lt "$minlen" ]; then
    skipped+=("$key")
    i=$((i + 1))
    continue
  fi
  plain=$v
  json=$v
  json=${json//\\/\\\\}
  json=${json//\"/\\\"}
  [ "$json" = "$plain" ] && json=""
  c0=$(b64_core "$v" 0)
  c1=$(b64_core "$v" 1)
  c2=$(b64_core "$v" 2)
  [ "$c1" = "$c0" ] && c1=""
  [ "$c2" = "$c0" ] && c2=""
  [ "$c2" = "$c1" ] && c2=""
  S_key+=("$key")
  S_plain+=("$plain")
  S_json+=("$json")
  S_c0+=("$c0")
  S_c1+=("$c1")
  S_c2+=("$c2")
  i=$((i + 1))
done

# --- files to scan -------------------------------------------------------
: > "$W/files"
for p in "${paths[@]}"; do
  if [ -d "$p" ]; then
    if [ "$recursive" -eq 1 ]; then
      find -H "$p" -type f >> "$W/files"
    else
      find -H "$p" -maxdepth 1 -type f >> "$W/files"
    fi
  else
    printf '%s\n' "$p" >> "$W/files"
  fi
done
sort -u "$W/files" > "$W/files.u"
mv "$W/files.u" "$W/files"

# --- scan ----------------------------------------------------------------
count_in() { # $1 file, $2 fixed pattern (fed on stdin, never in argv)
  printf '%s\n' "$2" | grep -a -F -o -f - -- "$1" 2>/dev/null | wc -l | tr -d ' ' || true
}

: > "$W/hits"
files_scanned=0
files_with_hits=0
while IFS= read -r file; do
  [ -n "$file" ] || continue
  files_scanned=$((files_scanned + 1))
  file_hits=0
  i=0
  while [ $i -lt ${#S_key[@]} ]; do
    pn=$(count_in "$file" "${S_plain[$i]}")
    jn=0
    [ -n "${S_json[$i]}" ] && jn=$(count_in "$file" "${S_json[$i]}")
    bn=0
    c="${S_c0[$i]}"
    [ -n "$c" ] && bn=$((bn + $(count_in "$file" "$c")))
    c="${S_c1[$i]}"
    [ -n "$c" ] && bn=$((bn + $(count_in "$file" "$c")))
    c="${S_c2[$i]}"
    [ -n "$c" ] && bn=$((bn + $(count_in "$file" "$c")))
    total=$((pn + jn + bn))
    if [ "$total" -gt 0 ]; then
      printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$pn" "$jn" "$bn" "$total" "${S_key[$i]}" "$file" >> "$W/hits"
      file_hits=$((file_hits + total))
    fi
    i=$((i + 1))
  done
  [ "$file_hits" -gt 0 ] && files_with_hits=$((files_with_hits + 1))
done < "$W/files"

tab=$'\t'
hits_total=$(awk -F "$tab" '{ s += $4 } END { print s + 0 }' "$W/hits")
keys_searched=${#S_key[@]}

if [ "$mode" = table ]; then
  if [ ${#skipped[@]} -gt 0 ]; then
    printf 'skipped (shorter than %s): ' "$minlen" >&2
    sep=""
    for key in "${skipped[@]}"; do printf '%s%s' "$sep" "$key" >&2; sep=', '; done
    printf '\n' >&2
  fi
  [ "$malformed" -gt 0 ] && printf 'skipped %s malformed line(s)\n' "$malformed" >&2
  if [ "$hits_total" -gt 0 ]; then
    printf '%5s %5s %7s %5s  %s  %s\n' plain json base64 total KEY FILE
    while IFS=$tab read -r pn jn bn total key file; do
      printf '%5s %5s %7s %5s  %s  %s\n' "$pn" "$jn" "$bn" "$total" "$key" "$file"
    done < "$W/hits"
  fi
  printf 'scanned %s files, %s hits in %s files, %s keys searched\n' \
    "$files_scanned" "$hits_total" "$files_with_hits" "$keys_searched"
  exit 0
fi

json_escape() {
  local s=$1
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\t'/\\t}
  s=${s//$'\r'/\\r}
  printf '%s' "$s"
}

skipped_json=""
if [ ${#skipped[@]} -gt 0 ]; then
  for key in "${skipped[@]}"; do skipped_json="$skipped_json${skipped_json:+,}\"$key\""; done
fi
hits_json=""
while IFS=$tab read -r pn jn bn total key file; do
  hits_json="$hits_json${hits_json:+,}{\"file\":\"$(json_escape "$file")\",\"key\":\"$key\",\"plain\":$pn,\"json\":$jn,\"base64\":$bn}"
done < "$W/hits"
json="{\"files_scanned\":$files_scanned,\"keys_searched\":$keys_searched,\"skipped\":[$skipped_json],\"hits\":[$hits_json],\"total\":$hits_total}"
if command -v jq >/dev/null 2>&1; then
  printf '%s\n' "$json" | jq -c . || printf '%s\n' "$json"
else
  printf '%s\n' "$json"
fi
exit 0
