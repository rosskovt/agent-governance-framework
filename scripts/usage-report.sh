#!/usr/bin/env bash
# usage-report.sh — count which skills, docs and templates agent sessions open.
# A count of opens from real session logs, so text that no agent ever reads can
# be found and reviewed: a cheap stand-in for an ablation eval. It is a
# measure like trace-check.sh (ADR-0016), not a gate: it exits 0 whenever it
# scored.
#
# Root instruction files (CLAUDE.md, AGENTS.md, GEMINI.md) are loaded
# automatically, so they are not candidates and are not counted. The first
# table line says so.
#
# Usage: scripts/usage-report.sh [--root <repo>] [--json | --unused] [--last N] <log.jsonl | dir>...
#   <dir>      every *.jsonl directly in it (not in sub-folders)
#   --root     repo whose tracked files are candidates (default: this repo)
#   --last N   only the N newest files
#   --json     {"sessions":N,"candidates":T,"files":{"<path>":{"opens":x,"sessions":y}}}
#   --unused   only the paths no call named, one per line, sorted
#
# Candidates are `git ls-files` paths matching USAGE_PATTERN (extended regex).
# A candidate is opened by an assistant tool_use when input.file_path,
# input.path, input.notebook_path or input.command contains "<root>/<path>",
# or the path starts that string or sits right after /, whitespace, a quote,
# = or (; and no file-name character follows it (a.md is not a.md.orig).
# A Skill call with name N also opens every candidate ending in
# skills/N/SKILL.md; for plugin:N, N is the part after the last ":". User
# messages, tool results and the agent's prose are never read.
#
# Reads the Claude Code log format. Needs jq (AGF_JQ to point at another one).
# Exit: 0 = scored (even with zero sessions); 2 = usage error, missing file or
#       folder, no jq, or --root is not a git work tree.
set -euo pipefail

JQ="${AGF_JQ:-jq}"
PATTERN="${USAGE_PATTERN-}"
if [ -z "$PATTERN" ]; then
  PATTERN='(^|/)SKILL\.md$|^(\.claude/(skills|rules|agents)|skills|docs|templates|memory|curriculum|prompts)/.*\.(md|template)$'
fi

usage() { echo "usage: usage-report.sh [--root <repo>] [--json | --unused] [--last N] <log.jsonl | dir>..." >&2; exit 2; }
mode=table; last=0; root_arg=""; paths=()
while [ $# -gt 0 ]; do
  case "$1" in
    --json) mode=json ;;
    --unused) mode=unused ;;
    --root) [ $# -ge 2 ] || usage; root_arg="$2"; shift ;;
    --last) [ $# -ge 2 ] || usage; last="$2"; shift ;;
    -h|--help) usage ;;
    -*) echo "usage-report: unknown option: $1" >&2; usage ;;
    *) paths+=("$1") ;;
  esac
  shift
done
[ ${#paths[@]} -gt 0 ] || usage
case "$last" in ''|*[!0-9]*) echo "usage-report: --last needs a number" >&2; exit 2 ;; esac
command -v "$JQ" >/dev/null 2>&1 || { echo "usage-report: needs jq (not found: $JQ)" >&2; exit 2; }

# An invalid USAGE_PATTERN must fail closed, not look like "no candidates".
pat_status=0
grep -E -- "$PATTERN" </dev/null >/dev/null 2>&1 || pat_status=$?
if [ "$pat_status" -gt 1 ]; then
  echo "usage-report: USAGE_PATTERN is not a valid extended regex" >&2
  exit 2
fi

if [ -n "$root_arg" ]; then
  root="$(git -C "$root_arg" rev-parse --show-toplevel 2>/dev/null)" || {
    echo "usage-report: --root is not a git work tree: $root_arg" >&2; exit 2; }
  inside="$(git -C "$root_arg" rev-parse --is-inside-work-tree 2>/dev/null)" || inside=false
else
  root="$(git rev-parse --show-toplevel 2>/dev/null)" || {
    echo "usage-report: not a git work tree (run in one, or pass --root)" >&2; exit 2; }
  inside="$(git rev-parse --is-inside-work-tree 2>/dev/null)" || inside=false
fi
if [ "$inside" != "true" ]; then
  echo "usage-report: --root is not a git work tree: ${root_arg:-$root}" >&2
  exit 2
fi

W="$(mktemp -d "${TMPDIR:-/tmp}/agf-usage.XXXXXX")"
trap 'rm -rf "$W"' EXIT

# Tracked files matching the pattern. -z keeps paths unquoted; a path with a
# newline is not supported.
if ! git -C "$root" ls-files -z | tr '\0' '\n' | grep -E -- "$PATTERN" > "$W/matched"; then
  : > "$W/matched"
fi
: > "$W/cands.txt"
while IFS= read -r p; do
  case "$p" in CLAUDE.md|AGENTS.md|GEMINI.md) continue ;; esac
  printf '%s\n' "$p" >> "$W/cands.txt"
done < "$W/matched"
"$JQ" -R -s 'split("\n") | map(select(. != ""))' "$W/cands.txt" > "$W/cands.json"

: > "$W/files"
for p in "${paths[@]}"; do
  if [ -d "$p" ]; then find -H "$p" -maxdepth 1 -type f -name '*.jsonl' >> "$W/files"
  elif [ -f "$p" ]; then printf '%s\n' "$p" >> "$W/files"
  else echo "usage-report: no such file or folder: $p" >&2; exit 2; fi
done
if [ "$last" -gt 0 ]; then
  # Newest first by mtime; GNU stat -c first because BSD stat rejects -c with
  # no output, while GNU stat -f prints file-system lines.
  while IFS= read -r f; do printf '%s\t%s\n' "$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f")" "$f"; done < "$W/files" \
    | sort -rn > "$W/sorted"
  # head on a file, not a pipe: head closing a pipe early kills sort (SIGPIPE).
  head -n "$last" "$W/sorted" | cut -f2- > "$W/sel"
  mv "$W/sel" "$W/files"
fi

# One JSON event per opened candidate per tool call, plus {"bad":true} for a
# raw line that is not JSON. Only assistant tool_use items are read.
cat > "$W/events.jq" <<'JQ'
def allowed:
  . == "/" or . == " " or . == "\t" or . == "\n" or . == "\r"
  or . == "\"" or . == "'" or . == "=" or . == "(";
def pathchar: test("^[A-Za-z0-9_.~-]$");
# The path must start at a boundary and must not go on as a longer name
# (docs/a.md does not match docs/a.md.orig). <root>/<path> starts after "/".
def has_path($s; $p; $root):
  ($p | length) as $n
  | [ $s | indices($p)[] as $i
      | select(($i == 0 or ($s[$i-1:$i] | allowed))
          and ($i + $n >= ($s | length) or ($s[$i+$n:$i+$n+1] | pathchar | not))) ]
  | length > 0;
def strings:
  [ .file_path, .path, .notebook_path, .command ]
  | map(select(type == "string" and . != ""));
def skill_names:
  [ .skill, .name, .command ]
  | map(select(type == "string" and . != ""))
  | map(sub("^.*:"; "") | gsub("^\\s+|\\s+$"; ""))
  | map(select(. != ""));
(try (fromjson) catch "__AGF_BAD_JSON__") as $ev
| if $ev == "__AGF_BAD_JSON__" then {"bad": true}
  elif ($ev | type) != "object" then empty
  elif $ev.type != "assistant" then empty
  else
    ($ev.message? // {}) as $msg
    | (if ($msg | type) == "object" then ($msg.content? // []) else [] end) as $content
    | if ($content | type) == "array" then
        $content[]
        | select(type == "object" and .type == "tool_use")
        | . as $use
        | (if ($use.input | type) == "object" then $use.input else {} end) as $in
        | ($in | strings) as $strs
        | (if $use.name == "Skill" then ($in | skill_names) else [] end) as $skills
        | [ $cands[0][] as $p
            | select(
                any($strs[]; has_path(.; $p; $root))
                or ([ $skills[] | . as $n | select($p | endswith("skills/" + $n + "/SKILL.md")) ] | length) > 0
              )
            | $p ]
        | .[]
        | {"file": $sid, "path": .}
      else empty
      end
  end
JQ

: > "$W/events"
sid=0; sessions=0
while IFS= read -r f; do
  sid=$((sid + 1)); sessions=$((sessions + 1))
  "$JQ" -R -c --arg root "$root" --arg sid "$sid" --slurpfile cands "$W/cands.json" \
    -f "$W/events.jq" "$f" >> "$W/events"
done < "$W/files"

bad=0
if [ -s "$W/events" ]; then
  bad="$("$JQ" -s 'map(select(.bad == true)) | length' "$W/events")"
fi
if [ "$bad" -gt 0 ]; then
  echo "skipped $bad bad lines" >&2
fi

cat > "$W/report.jq" <<'JQ'
($cands[0] // []) as $cs
| ($events | map(select(.bad != true))) as $opens
| ($cs | map({key: ., value: {opens: 0, files: {}}}) | from_entries) as $base
| (reduce $opens[] as $e ($base;
     .[$e.path].opens += 1
     | .[$e.path].files[($e.file | tostring)] = true)
   | with_entries(.value = {opens: .value.opens, sessions: (.value.files | length)})) as $files
| ($files | to_entries | map(select(.value.opens == 0) | .key) | sort) as $unused
| if $mode == "json" then
    {sessions: $sessions, candidates: ($cs | length), files: $files}
  elif $mode == "unused" then
    $unused[]
  else
    "\($sessions) sessions; root instruction files are auto-loaded and not counted",
    ($files | to_entries | map(select(.value.opens > 0)) | sort_by([-.value.opens, .key])[]
      | "\(.value.opens) \(.value.sessions) \(.key)"),
    "never opened (\($unused | length) of \($cs | length)):",
    $unused[]
  end
JQ

"$JQ" -c -r -n --arg mode "$mode" --argjson sessions "$sessions" \
  --slurpfile cands "$W/cands.json" --slurpfile events "$W/events" \
  -f "$W/report.jq"
