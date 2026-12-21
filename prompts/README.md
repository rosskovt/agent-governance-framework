# Install prompts

**Fastest path for Beginner:** the one-line prompt or one command in the [README](../README.md#try-it-in-30-seconds). Use the long prompts below when your agent cannot run `curl`, when you want the agent to ask you first, or for Intermediate and Advanced.

You do not need to run the install by hand. Pick one prompt, paste it into your own AI agent inside your project, and answer three questions (project name, main branch, test command). The agent gets the framework at a pinned release, copies the files in, fills them, runs a check, and stops.

## Which prompt

| Prompt | Pick it when | Agents | Time |
|---|---|---|---|
| [Beginner](install-beginner.md) | You work alone with one AI agent. Start here. | Any agent that runs shell commands | ~30 min |
| [Intermediate](install-intermediate.md) | One task needs many sessions, or a second agent or person joins | Any agent that runs shell commands | ~2 h |
| [Advanced](install-advanced.md) | You run several agents at once, or an agent almost destroyed data | **Claude Code only** | ~2 h more |

Not sure? Pick Beginner. Each level ends with a "when to move up" line. Move up only when that happens to you.

Each prompt is pinned to release `v0.6.0` from `https://github.com/rosskovt/agent-governance-framework` and is ready to paste as-is.

## What the agent will change on your machine

All changes stay inside your project folder, except one temporary copy of the framework in your temp folder (`$TMPDIR` or `/tmp`). Nothing is committed or pushed, so you review the changes and commit them yourself. Intermediate and Advanced use Python 3 for hook setup. They add marked rules to AGF-managed instructions and record hook ownership in the local Git directory. Advanced merges hook entries into current settings. Keep the list of files each run added.

**Beginner** adds 7 markdown files and nothing else:
`CLAUDE.md` or `AGENTS.md` (the rules your agent reads), `SPRINT_STATE.md` (what is true now), `STATUS.md` (history), `BACKLOG.md` (the task list), `docs/adr/TEMPLATE.md` (decision records), `docs/reports/README.md` (how to name proof files). No scripts, no hooks, no settings.

**Intermediate** adds Beginner, plus:
- markdown templates in `docs/sprints/templates/` and `docs/process/QUALITY_GATES.md`;
- 3 shell scripts in `scripts/` (backlog IDs, close a backlog row, check a closeout);
- 2 git hooks in `.githooks/`: `pre-commit` runs your typecheck and lint on staged source files; `pre-push` blocks a commit that has the test and the fix together;
- `.claude/hooks.config` (settings for those hooks) and 3 skills in `.claude/skills/` (plain markdown);
- one marked section in each instruction file that Beginner made (the Level 1 rules, then the Level 2 rules), above the file's `<!-- agf:levels` marker (a file without the marker is left alone, with a NOTE);
- one git setting: `core.hooksPath = .githooks`. This tells git to use the hooks above. If you already have git hooks, the agent does not change this setting and tells you.

**Advanced** (Claude Code only) adds Intermediate, plus:
- `.claude/settings.json`: one new key, `hooks`, with 8 entries. Your other keys and hooks stay. Reruns use the current settings. If your team commits this file, the hooks run for them too.
- 6 hook scripts in `.claude/hooks/`. What they do: block a Claude Code `Write` call whose content holds a destructive command (for example `DROP TABLE`) unless it carries a reason on the same line; stop the agent from reading `.env` files; load your top memory rules when a session starts; remind the agent to write a handoff when its context gets large (off by default; one number in the config turns it on); save a snapshot before context compaction and point the agent back to its handoff after it.
- a random bypass salt in `.claude/hooks.config` (made with `openssl rand`);
- `.claude/rules/session-handoff.md`, the `@.claude/rules/session-handoff.md` line in the Level 3 section, and one line (`.compact-snapshot-*.md`) in `.gitignore`;
- one more marked section in each instruction file that Beginner made: the Level 3 rules;
- `memory/` (memory index and templates), `docs/handoffs/TEMPLATE.md`, 3 more scripts, 4 more skills.
- It does **not** set `autoCompactWindow` (an earlier auto-compaction ceiling). That is an optional toggle and stays off. It does not touch `~/.claude` or anything outside your project.

Check hook behavior separately in your next trusted Claude Code session. The destructive-write check reads only `Write` content. It does not check shell commands or `Edit`, and it skips the exempt paths in its config (docs, memory and `.md` files by default). Keep backups and separate access controls; this check adds to them.

## Check an install again

The default check inspects configuration and files. It cannot prove runtime behavior. Run this from your project folder. Use `--level beginner`, `--level intermediate` or `--level advanced`:

```bash
FW=$(mktemp -d) && git clone --quiet --depth 1 --branch v0.6.0 https://github.com/rosskovt/agent-governance-framework "$FW" && "$FW/scripts/verify-install.sh" --level beginner --target .; rc=$?; rm -rf "$FW"; (exit $rc)
```

Report missing, modified or unverified controls separately. Inspect and test actual hook behavior in a trusted disposable checkout before relying on it.

## Uninstall

Keep the matching framework copy until you have finished removal. Review your original installation output and current changes. If the ownership of a file or setting is unclear, leave it in place for manual review.

1. For managed Intermediate or Advanced installs, run `python3 -I "$FW/scripts/manage-hooks.py" disable` from the main project checkout. The local receipt in the Git directory identifies hook entries added by AGF. This removes those entries from the current settings and unsets the local hooks path only if AGF set it and its value still matches. It disables both levels together. It leaves files in place.
2. Older, manual or cloned installs can lack a receipt. Inspect the current Git configuration and compare settings against the matching snippet. Remove only entries you know AGF added. Never replace the whole settings file from an old backup or delete the hooks key wholesale.
3. Use the original list of added files. Remove only unchanged files from that list, one by one. Keep pre-existing files, backups, edited work, filled trackers and memory. Review diffs for marked level sections before removing only the sections this install added. Remove the snapshot ignore line or handoff reference only if this install added it and it is no longer needed.
4. Check Git status and confirm any previous hooks and user settings still work. Remove the temporary framework copy only when finished.

The low-level installer stages copies per level and rolls back file copies on ordinary failures and caught termination signals. Earlier levels remain installed. Rule edits are per instruction file. Inspect the reported changes after interruptions, especially during rule updates. Keep the project idle while installing.
