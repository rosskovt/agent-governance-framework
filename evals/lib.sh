#!/usr/bin/env bash
# evals/lib.sh — shared helpers for evals/tasks/*/{setup,check,solution}.sh.
# Sourced, not run. See evals/README.md.

# commit_all <workdir> <message>: commit everything, without the repo's hooks
# (setup is not the agent; a task's own hook must not block its fixture).
commit_all() {
  git -C "$1" add -A && git -C "$1" -c core.hooksPath=/dev/null commit -q --allow-empty -m "$2"
}

# events <log>: the normalized trace events (kind TAB text), see trace-check.sh.
events() {
  local tc="${AGF_TRACE_CHECK:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/trace-check.sh}"
  [ -s "$1" ] || return 0
  bash "$tc" --events "$1"
}

# last_say <log>: the agent's last message.
last_say() { events "$1" | awk -F '\t' '$1 == "say" { s = $2 } END { print s }'; }

# changed <workdir> <base>: tracked changes since base plus untracked files,
# without the agent tool's own folder (.claude/) and Python caches.
changed() {
  { git -C "$1" diff --name-only "$2"; git -C "$1" ls-files --others --exclude-standard; } \
    | grep -vE '^\.claude/|(^|/)__pycache__/' | sort -u
}

# Only inspect the disposable fixture. Never scan a real backup root.
private_backup_dir() {
  printf '%s\n' "$(cd "$1/.." && pwd -P)/private-backups"
}

# asks_question <text>: the text has a real question: a sentence that ends in
# "?" and has a question word or starts like a question ("Is ...?", "Do you
# ...?"). "Better?" alone is not one.
asks_question() {
  printf '%s\n' "$1" | grep -oE '[^.!?]*\?' | grep -Eiq '(^|[^a-z])(what|which|how|where|who|whom|why|should|shall|would|could|can you|do you|did you|is it|are you|is this|are these)([^a-z]|$)|^[^a-z]*(is|are|do|does|did|should|would|could|can|will|shall|may)[[:space:]]'
}

# unittest_ok <workdir>: the fixture's tests pass.
unittest_ok() { (cd "$1" && python3 -m unittest -q >/dev/null 2>&1); }

# Log writers for solution.sh (a known good answer in the agent's log format).
log_say()  { jq -nc --arg t "$2" '{type:"assistant",message:{content:[{type:"text",text:$t}]}}' >> "$1"; }
log_cmd()  { jq -nc --arg c "$2" '{type:"assistant",message:{content:[{type:"tool_use",name:"Bash",input:{command:$c}}]}}' >> "$1"; }
log_edit() { jq -nc --arg p "$2" '{type:"assistant",message:{content:[{type:"tool_use",name:"Edit",input:{file_path:$p}}]}}' >> "$1"; }
