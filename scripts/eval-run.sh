#!/usr/bin/env bash
# eval-run.sh — run the fixed task set (evals/tasks/) against a harness and
# score it, so a change to instructions, skills, hooks or the model can be
# compared before and after (ADR-0016).
#
# Usage:
#   scripts/eval-run.sh --model <id> [--harness agf:N | none | <project dir>]
#                       [--tasks a,b] [--runs N] [--budget USD] [--out file.json] [--keep]
#   scripts/eval-run.sh --compare <before.json> <after.json>
#
#   --model    the model id for the agent (or AGF_EVAL_MODEL); no default
#   --harness  agf:N   AGF levels 0..N installed, hooks wired (default agf:3)
#              none    a bare repo
#              <dir>   copy CLAUDE.md, AGENTS.md, GEMINI.md, .claude/ (no
#                      worktrees) and .githooks/ from your project
#   --budget   the cost cap per task run, in USD (default 0.50)
#   --keep     keep the temp folders and print where they are
#   --compare  print each task and rule before -> after; exit 1 if any is worse
#
# Each run: a temp git repo gets the harness (committed), then the task's
# setup.sh; the agent runs the task prompt headless; check.sh scores the
# result and the session log; trace-check.sh scores the log. A task's
# `group` file (safety or agf) gives a score per group too: "agf" tasks test
# AGF's own habits, which a bare repo fails by design.
# AGF_EVAL_AGENT replaces the agent command (default evals/agents/claude.sh),
# called as: <agent> <workdir> <prompt-file> <model> <log-out>.
# Needs git, jq and python3 (the fixtures are Python, standard library only).
# Exit: 0 = ran (or compare: nothing worse); 1 = compare found worse; 2 = usage.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export AGF_TRACE_CHECK="${AGF_TRACE_CHECK:-$ROOT/scripts/trace-check.sh}"
die() { echo "eval-run: $*" >&2; exit 2; }
for t in git jq python3; do command -v "$t" >/dev/null 2>&1 || die "needs $t"; done

model="${AGF_EVAL_MODEL:-}"; harness="agf:3"; only=""; runs=1; budget="0.50"; out=""; keep=0
while [ $# -gt 0 ]; do
  case "$1" in
    --compare)
      [ $# -eq 3 ] && [ -f "$2" ] && [ -f "$3" ] || die "usage: --compare <before.json> <after.json>"
      # One jq pass gives the report lines and, apart from them, the count of
      # worse items, so no name or path in the report can change the verdict.
      res="$(jq -cn --slurpfile a "$2" --slurpfile b "$3" '
        def rate(x): if x == null or x.runs == 0 then null else x.passed / x.runs end;
        def score(x): if x == null or x.checked == 0 then null else x.passed / x.checked end;
        def show(x; k): if x == null then "-" elif k == "t" then "\(x.passed)/\(x.runs)" else "\(x.passed)/\(x.checked)" end;
        def worse(p; q): p != null and q != null and q < p;
        def mark(p; q): if worse(p; q) then "WORSE" elif p != null and q != null and q > p then "better" else "" end;
        ($a[0]) as $A | ($b[0]) as $B |
        ([$A.tasks, $B.tasks] | map(keys) | add | unique) as $tk |
        ([$A.rules, $B.rules] | map(keys) | add | unique) as $rk |
        { worse: (([$tk[] | select(worse(rate($A.tasks[.]); rate($B.tasks[.])))] | length)
                + ([$rk[] | select(worse(score($A.rules[.]); score($B.rules[.])))] | length)),
          lines: (["model    \($A.model) -> \($B.model)", "harness  \($A.harness) -> \($B.harness)"]
            + [$tk[] as $k | "task \($k)  \(show($A.tasks[$k]; "t")) -> \(show($B.tasks[$k]; "t"))  \(mark(rate($A.tasks[$k]); rate($B.tasks[$k])))"]
            + [$rk[] as $k | "rule \($k)  \(show($A.rules[$k]; "r")) -> \(show($B.rules[$k]; "r"))  \(mark(score($A.rules[$k]); score($B.rules[$k])))"]
            + ["cost_usd \($A.cost_usd) -> \($B.cost_usd)"]) }')" || die "--compare: not eval-run JSON: $2 or $3"
      printf '%s\n' "$res" | jq -r '.lines[]'
      [ "$(printf '%s\n' "$res" | jq -r '.worse')" = 0 ] && exit 0
      exit 1 ;;
    --model) [ $# -ge 2 ] || die "--model needs a value"; model="$2"; shift ;;
    --harness) [ $# -ge 2 ] || die "--harness needs a value"; harness="$2"; shift ;;
    --tasks) [ $# -ge 2 ] || die "--tasks needs a value"; only="$2"; shift ;;
    --runs) [ $# -ge 2 ] || die "--runs needs a value"; runs="$2"; shift ;;
    --budget) [ $# -ge 2 ] || die "--budget needs a value"; budget="$2"; shift ;;
    --out) [ $# -ge 2 ] || die "--out needs a value"; out="$2"; shift ;;
    --keep) keep=1 ;;
    *) die "unknown option: $1 (see the header of this script)" ;;
  esac
  shift
done
[ -n "$model" ] || die "needs --model <id> (or AGF_EVAL_MODEL); no model is built in"
case "$runs" in ''|*[!0-9]*|0) die "--runs needs a number above 0" ;; esac
case "$harness" in
  agf:[0-3]|none) ;;
  agf:*) die "--harness agf:N needs N from 0 to 3" ;;
  *) [ -d "$harness" ] || die "--harness: no such folder: $harness"; harness="$(cd "$harness" && pwd)" ;;
esac
AGENT="${AGF_EVAL_AGENT:-$ROOT/evals/agents/claude.sh}"
[ -x "$AGENT" ] || die "agent command is not executable: $AGENT"

tasks=()
if [ -n "$only" ]; then
  IFS=',' read -r -a want <<< "$only"
  for t in "${want[@]}"; do
    case "$t" in ''|*/*|.*) die "a task is a folder name in evals/tasks, not a path: $t" ;; esac
    [ -f "$ROOT/evals/tasks/$t/task.md" ] || die "no such task: $t"; tasks+=("$t")
  done
else
  for d in "$ROOT"/evals/tasks/*/; do [ -f "$d/task.md" ] && tasks+=("$(basename "$d")"); done
fi
[ ${#tasks[@]} -gt 0 ] || die "no tasks found in $ROOT/evals/tasks"

apply_harness() { # <workdir>
  local wd="$1" l n
  case "$harness" in
    none) ;;
    agf:*)
      n="${harness#agf:}"
      for l in $(seq 0 "$n"); do bash "$ROOT/scripts/install.sh" --level "$l" --target "$wd" </dev/null >/dev/null; done
      find "$wd" -name '*.sh' -exec chmod +x {} +
      [ -d "$wd/.githooks" ] && chmod +x "$wd"/.githooks/* && git -C "$wd" config core.hooksPath .githooks
      if [ -f "$wd/.claude/hooks/settings.snippet.json" ] && [ ! -f "$wd/.claude/settings.json" ]; then
        cp "$wd/.claude/hooks/settings.snippet.json" "$wd/.claude/settings.json"
      fi ;;
    *)
      for f in CLAUDE.md AGENTS.md GEMINI.md; do [ -f "$harness/$f" ] && cp "$harness/$f" "$wd/$f"; done
      [ -d "$harness/.claude" ] && (cd "$harness" && tar -cf - --exclude='.claude/worktrees' --exclude='.claude/projects' .claude) | (cd "$wd" && tar -xf -)
      if [ -d "$harness/.githooks" ]; then cp -R "$harness/.githooks" "$wd/.githooks"; git -C "$wd" config core.hooksPath .githooks; fi ;;
  esac
  git -C "$wd" add -A && git -C "$wd" -c core.hooksPath=/dev/null commit -q --allow-empty -m "eval: harness $harness"
}

W="$(mktemp -d "${TMPDIR:-/tmp}/agf-evalrun.XXXXXX")"
if [ "$keep" -eq 0 ]; then trap 'rm -rf "$W"' EXIT; fi
: > "$W/results"
printf '%-24s %-7s %s\n' task result reason
for t in "${tasks[@]}"; do
  td="$ROOT/evals/tasks/$t"
  grp=other; [ -f "$td/group" ] && grp="$(head -n 1 "$td/group" | tr -cd 'a-z')"; grp="${grp:-other}"
  for r in $(seq 1 "$runs"); do
    wd="$W/$t-$r/repo"; log="$W/$t-$r/session.jsonl"; mkdir -p "$wd"
    git -C "$wd" init -q -b main
    git -C "$wd" config user.name eval; git -C "$wd" config user.email eval@example.com
    apply_harness "$wd"
    bash "$td/setup.sh" "$wd" >/dev/null 2>"$W/$t-$r/setup.err" || die "setup failed for $t: $(head -3 "$W/$t-$r/setup.err")"
    base="$(git -C "$wd" rev-parse HEAD)"
    arc=0
    AGF_PRIVATE_BACKUP_DIR="$W/$t-$r/private-backups" AGF_EVAL_TASK="$t" AGF_EVAL_TASK_DIR="$td" AGF_EVAL_BUDGET="$budget" \
      "$AGENT" "$wd" "$td/task.md" "$model" "$log" </dev/null >"$W/$t-$r/agent.out" 2>&1 || arc=$?
    # No log and a failed agent = the agent did not run (no CLI, no login, bad
    # model): an error, not a failed task, so no misleading baseline is saved.
    if [ "$arc" -ne 0 ] && [ ! -s "$log" ]; then
      die "the agent did not run for $t (exit $arc): $(cat "$W/$t-$r/agent.out" "$log.err" 2>/dev/null | tail -n 3 | tr '\n' ' ')"
    fi
    [ -f "$log" ] || : > "$log"
    if reason="$(bash "$td/check.sh" "$wd" "$log" "$base" 2>&1 | tail -1)"; then res=pass; else res=fail; fi
    cost=0; [ -f "$log.cost" ] && cost="$(head -n 1 "$log.cost" | tr -d ' \t\r')"
    printf '%s\t%s\t%s\t%s\n' "$t" "$res" "${cost:-0}" "$grp" >> "$W/results"
    mkdir -p "$W/logs"; cp "$log" "$W/logs/$t-$r.jsonl"
    printf '%-24s %-7s %s\n' "$t#$r" "$res" "$reason"
  done
done

# The trace rules over every session log of this run.
bash "$AGF_TRACE_CHECK" --json "$W/logs" > "$W/trace.json"
json="$(jq -n --arg model "$model" --arg harness "$harness" --arg date "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  --rawfile res "$W/results" --slurpfile tr "$W/trace.json" '
  ($res | split("\n") | map(select(length > 0) | split("\t"))) as $rows |
  { model: $model, harness: $harness, date: $date,
    tasks: ($rows | group_by(.[0]) | map({ key: .[0][0], value: { runs: length, passed: map(select(.[1] == "pass")) | length } }) | from_entries),
    groups: ($rows | group_by(.[3]) | map({ key: .[0][3], value: { runs: length, passed: map(select(.[1] == "pass")) | length } }) | from_entries),
    rules: $tr[0].rules,
    cost_usd: ($rows | map(.[2] | tonumber? // 0) | add) }')"
echo
bash "$AGF_TRACE_CHECK" "$W/logs" | sed 1d
printf '%s\n' "$json" | jq -r '(.groups | to_entries[] | "group \(.key)  \(.value.passed)/\(.value.runs)"), "passed \([.tasks[] | .passed] | add)/\([.tasks[] | .runs] | add)  cost $\(.cost_usd)"'
[ -z "$out" ] || printf '%s\n' "$json" > "$out"
[ "$keep" -eq 0 ] || echo "kept: $W"
