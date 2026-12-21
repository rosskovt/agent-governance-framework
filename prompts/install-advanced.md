# Install prompt — Advanced (Level 3)

**Claude Code only.** The hooks at this level use Claude Code's hook system. Other agents: stay at Intermediate and read [ADAPTING.md](../ADAPTING.md).

For: a Claude Code user who runs several agents, or runs agents with wide permissions on real data. Time: about 2 hours after Intermediate, most of it reading and running the hook self-tests.

It installs Beginner and Intermediate first if they are not there yet. Levels 1, 2 and 3 each add one marked section of rules to the instruction files that Beginner made (`CLAUDE.md`, `AGENTS.md`, `GEMINI.md`). The managed hook setup needs Python 3 and the static settings check needs jq. It records the integrations it adds inside the local Git directory.

What it changes on your machine, all inside the project folder:

- `.claude/settings.json`: adds one key, `hooks`, with 8 entries (it keeps your other keys and hooks; changes merge into the current settings on every run). The 8 entries: `SessionStart` (memory injection, and resume after compaction), `PreCompact` auto and manual (snapshot before compaction), `UserPromptSubmit` and `PostToolUse` (handoff nudge), `PreToolUse` on `Write` (destructive-write scan) and on `Read|Grep|Bash` (secret-file guard).
- `.claude/hooks/`: the 6 hook scripts those entries run. `.claude/hooks.config`: their settings, with a random bypass salt.
- `git config core.hooksPath .githooks` (from Intermediate), and one line in `.gitignore`.
- Rules, memory and handoff files; 3 scripts; 4 more skills.
- One marked section per level (1, 2, 3) in each instruction file that Beginner made (`CLAUDE.md`, `AGENTS.md`, `GEMINI.md`). Your own instruction file (no framework marker) gets one line only: `@.claude/rules/session-handoff.md`.
- It does **not** add `autoCompactWindow` (the earlier auto-compaction ceiling). That stays an optional toggle, off. It does not touch `~/.claude` or any file outside the project.

Details and uninstall: [prompts/README.md](README.md).

How to use: open Claude Code in your project folder, copy everything inside the box below, and paste it as one message. You can add your three answers under the box to skip the questions.

```text
Install the Advanced level (Levels 0 to 3) of the Agent Governance Framework into this project (the current folder).
Framework: https://github.com/rosskovt/agent-governance-framework, pinned tag v0.6.0.

This level is for Claude Code only. If you are not Claude Code, stop now and tell the user to use the Intermediate prompt.

Rules for you:
- Change files only inside this project. The one exception is a temporary copy of the framework (step 2).
- Never overwrite a file that already exists. Do not commit, push, or delete the user's files.
- Do not add "autoCompactWindow" to any settings file. Do not touch ~/.claude.
- Ask the user at most 3 questions, in one message (step 1). For any other unknown, write "TBD".

Step 1. Ask. If the user already gave the three answers in this message, skip this step. Otherwise ask exactly these three questions in one message, then stop and wait for the answers:
  1. What is the project name?
  2. What is the main branch? (default: the current git branch)
  3. What command runs the tests? (say "none" if there are no tests yet)

Step 2. Get the framework at the pinned tag:
  FW=$(mktemp -d "${TMPDIR:-/tmp}/agent-governance-framework-v0.6.0.XXXXXX") && git clone --quiet --depth 1 --branch v0.6.0 https://github.com/rosskovt/agent-governance-framework "$FW" && echo "FW=$FW"
If this fails, stop and tell the user. Do not run anything else. Shell variables may not survive between your commands: note the printed FW path and use it in every later step.
A warning that the tag "is not a commit", or a "detached HEAD" note, is normal for a pinned tag.
If the folder is not a git repository yet, run "git init" first.

Step 3. Install the four levels, in this order, and show the output:
  (for l in 0 1 2 3; do "$FW/scripts/install.sh" --level $l --target . || exit 1; done)
If any level fails, stop immediately. Save the list of installed paths by level for removal. Keep the output from earlier installs too.
"skip (exists)" lines are correct: those files stay as they are.
"updated: <file> (level N rules added)" lines are correct. They mean the Level N rules were added to that instruction file.
"skip (exists): level N rules in <file>" lines are correct too. That section was already there.
A "NOTE: <file> is yours, not changed" line means the file has no framework marker (it is the user's own file, or one from v0.1.0). Do not edit that file (the only exception is the one line in step 7). The level's rules are in a section file inside the framework copy. Repeat the NOTE in your final report so the user can add the rules by hand. Repeat any other NOTE about a level section as well.

Step 4. Inspect the installed files. The scripts ship executable. Do not proceed with setup if required files are missing or symlinked. Do not chmod unrelated or pre-existing files. Inspect any custom config before activating it. If a skipped executable differs from the framework, leave it untouched and stop for manual review. Never run untrusted project code to verify an install.

Step 5. Only for a config just created by this install, edit these keys in .claude/hooks.config. If the config already existed, preserve it and report any required adjustments to its owner.
  - If BYPASS_SALT still holds a {{...}} placeholder, set it to the output of "openssl rand -hex 8".
  - INJECT_FILES='' (the memory folder is empty on day 1).
  - PRECOMMIT_SOURCE_PATTERN: a grep -E pattern for this project's source files, for example '\.py$' or '\.(ts|tsx)$'.
  - PRECOMMIT_TYPECHECK_CMD and PRECOMMIT_LINT_CMD: the project's real typecheck and lint commands. If the project has none, set them to ''.
  - Leave every other key as it is.

Step 6. After reviewing the hook commands and config, from the main checkout run:
  python3 -I "$FW/scripts/manage-hooks.py" enable --advanced
This merges into the current settings. Never restore an old backup or remove other hooks. If the tool refuses, stop and report why. Report any existing Git hook configuration as preserved and check its integration separately. Add .compact-snapshot-*.md to .gitignore only if absent and the path is a regular file or missing. Refuse symlinks. Record whether you added the line.

Step 7. Fill the placeholders.
  - Keep CLAUDE.md. Delete AGENTS.md only if step 3 just created it and the user does not also use Codex or another AGENTS.md agent.
  - Fill only AGF files. These are the files this run created and the files an earlier AGF install made: any instruction file with the "<!-- agf:levels" line (also when it was there before this run), and SPRINT_STATE.md and .claude/rules/session-handoff.md if AGF made them. Every other file that was there before this run belongs to the user: never edit it (the one line below is the only exception), even if it holds {{...}} text. That can be the user's own template syntax.
  - Live files: CLAUDE.md (and AGENTS.md if kept), SPRINT_STATE.md and .claude/rules/session-handoff.md. An AGF placeholder looks like {{PROJECT_NAME}}. When you finish, no AGF placeholder may be left in them. Text like {{customer_name}} that the user added is not an AGF placeholder: leave it.
  - {{PROJECT_NAME}} = answer 1. {{BRANCH}} = answer 2. {{TEST_COMMAND}} = answer 3.
  - {{SECRETS_PATH}} = the folder where this project keeps its secret files. If you cannot see one, write config/env/.
  - .claude/rules/session-handoff.md: {{HOOK_PATH}} = .claude/hooks/session-handoff-nudge.sh, {{HANDOFF_DIR}} = the value of HANDOFF_DIR in .claude/hooks.config, {{HANDOFF_TEMPLATE}} = the path of docs/handoffs/TEMPLATE.md relative to .claude/rules/ (../../docs/handoffs/TEMPLATE.md), {{STATE_FILE}} = SPRINT_STATE.md, {{YYYY-MM-DD}} = YYYY-MM-DD (plain text).
  - The Level 3 section already holds the line @.claude/rules/session-handoff.md. Check that CLAUDE.md (and AGENTS.md if kept) has it. Add it near the top only if an instruction file does not have it. In an instruction file without the "<!-- agf:levels" line (the user's own), this one line is the only edit you may make.
  - For the other placeholders, look at the project (language, package files, folders) and write what is true. If you cannot tell, write "TBD". For a command the project does not have, write "none".
  - SPRINT_STATE.md: {{SHORT_SHA}} = the output of: B=<main branch from answer 2>; git rev-parse --short --verify -q "refs/remotes/origin/$B" || git rev-parse --short --verify -q "refs/heads/$B" || echo "no commits yet". {{YYYY-MM-DD}} = today's date as YYYY-MM-DD. {{BRANCH}} = answer 2. Leave "none yet" where the file already says it.
  - If Beginner was installed earlier and its files still hold "TBD", replace each TBD the same way as a placeholder (only in files that have the "<!-- agf:levels" line, and in SPRINT_STATE.md if AGF made it).
  - Replace only the {{...}} markers and those TBDs. Keep every heading and every rule in the files.
  - Do not fill template files: docs/adr/TEMPLATE.md, docs/sprints/templates/*.md, docs/process/QUALITY_GATES.md, docs/handoffs/TEMPLATE.md, memory/MEMORY.md, memory/TEMPLATE_*.md, and the example rows in STATUS.md and BACKLOG.md keep their placeholders until the user first uses them.

Step 8. Verify. Run this and show the full output to the user:
  "$FW/scripts/verify-install.sh" --level advanced --target .
Report static checks separately from runtime behavior. Correct only new files from this run, then retry at most twice. Never change existing user files, replace their hooks, or edit the verifier to get a pass. Lines marked UNVERIFIED are not failures: repeat each one in your report so the user can review it.

Step 9. Stop and report. Do not install anything more. Tell the user:
  - the files that were created, every change to .claude/settings.json (the 8 hook entries), the git setting that was changed, and the last line of the verifier;
  - that runtime behavior needs a separate check in a fresh trusted Claude Code session;
  - that "autoCompactWindow" was not set. It is an optional compaction ceiling of your own, off by default; to turn it on later, read hooks/COMPACTION.md in the framework;
  - that the handoff reminder is installed but off by default. To turn it on, set HANDOFF_TOKEN_THRESHOLD in .claude/hooks.config to a positive number below the point where Claude Code compacts: 300000 on a 1M-context model, about 120000 on a 200k one;
  - that nothing was committed: review the changes ("git status", "git diff"), then commit them;
  - this text, word for word:

  Your first week:
  1. Open a new Claude Code session, then run every self-test in hooks/README.md of the framework. A hook you have not seen block something is a hook you trust on faith.
  2. Add your own risky patterns (critical tables, columns, folders) to DESTRUCTIVE_PATTERNS in .claude/hooks.config, after you read your schema.
  3. Write each correction you give an agent twice as a feedback file in memory/ (copy memory/TEMPLATE_feedback.md), add one line for it to memory/MEMORY.md, and run scripts/check-memory-index.sh. Put the most-broken rule in INJECT_FILES (5 files at most).
  4. Write down, as a decision record, which actions need a human first (cannot undo, costs money, changes scope). Let agents do the rest alone.
  5. Every change an agent makes gets a reviewer that is not the same agent. Every fix round gets a new review before merge: blockers only, and you decide which findings block.
  6. Before you start an agent in a new git worktree, run: scripts/worktree-preflight.sh install <worktree-dir>. The hooks do not follow you there on their own.

  This is the last level. Keep it small: once a year, delete each gate that no real incident needs.
```

Next: read [curriculum/level-3.md](../curriculum/level-3.md) and [hooks/README.md](../hooks/README.md).
