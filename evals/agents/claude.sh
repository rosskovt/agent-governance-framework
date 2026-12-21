#!/usr/bin/env bash
# evals/agents/claude.sh <workdir> <prompt-file> <model> <log-out>
# Runs Claude Code headless on one task and copies its session log to
# <log-out>; writes the run's cost (USD) to <log-out>.cost.
#
# All tools are allowed (bypassPermissions) because no one is there to
# approve them. The run starts in the temp repo, but this is not a sandbox:
# the agent and any copied hook can reach other files with your rights
# (evals/README.md, Safety). The project's own hooks still run.
# Only the project's settings and instructions load (--setting-sources
# project,local), plus any organization-managed settings and instruction
# files: your user-level settings and instruction file do not (checked with
# a yes/no probe, ADR-0016). No MCP servers.
# AGF_EVAL_BUDGET caps the cost of the run (default 0.50).
set -u
wd="$1"; prompt="$2"; model="$3"; log="$4"
command -v claude >/dev/null 2>&1 || { echo "claude CLI not found" >&2; exit 2; }
sid="$(uuidgen 2>/dev/null || cat /proc/sys/kernel/random/uuid)"
sid="$(printf '%s' "$sid" | tr 'A-Z' 'a-z')"
text="$(cat "$prompt")" || exit 2
(cd "$wd" && claude -p "$text" --model "$model" --session-id "$sid" \
  --setting-sources project,local --strict-mcp-config --permission-mode bypassPermissions \
  --max-budget-usd "${AGF_EVAL_BUDGET:-0.50}" --output-format json) </dev/null >"$log.out" 2>"$log.err"
rc=$?
f="$(find "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects" -maxdepth 2 -name "$sid.jsonl" 2>/dev/null | head -1)"
if [ -n "$f" ]; then cp "$f" "$log"; else : > "$log"; fi
jq -r '.total_cost_usd // 0' "$log.out" > "$log.cost" 2>/dev/null || echo 0 > "$log.cost"
exit "$rc"
