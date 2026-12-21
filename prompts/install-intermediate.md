# Install prompt — Intermediate (Levels 1-2)

For: a builder with several agents, or with tasks that run over many sessions. Works with any agent that can run shell commands (Claude Code, Codex, Cursor and others). Time: about 2 hours in total, most of it reading the two level pages.

It installs Beginner first if it is not there yet. Levels 1 and 2 each add one marked section of rules to the instruction files that Beginner made (`CLAUDE.md`, `AGENTS.md`, `GEMINI.md`). The managed hook setup needs Python 3. It records the integrations it adds inside the local Git directory.

What it changes: markdown templates, 3 shell scripts, 2 git hooks (pre-commit, pre-push), 3 agent skills, one config file, one git setting (`core.hooksPath`), and the Level 1 and Level 2 rule sections in the instruction files. Details and uninstall: [prompts/README.md](README.md).

How to use: open your agent in your project folder, copy everything inside the box below, and paste it as one message. You can add your three answers under the box to skip the questions.

```text
Install the Intermediate level (Levels 0, 1 and 2) of the Agent Governance Framework into this project (the current folder).
Framework: https://github.com/rosskovt/agent-governance-framework, pinned tag v0.6.0.

Rules for you:
- Change files only inside this project. The one exception is a temporary copy of the framework (step 2).
- Never overwrite a file that already exists. Do not commit, push, or delete the user's files.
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
If you cannot run shell commands: tell the user to download the repository at tag v0.6.0, then copy the files in the tables of curriculum/level-0.md, level-1.md and level-2.md by hand, review the configuration and run the managed hook command from step 5 in a terminal, and do the checks of step 7 by reading the files.

Step 3. Install the three levels, in this order, and show the output:
  (for l in 0 1 2; do "$FW/scripts/install.sh" --level $l --target . || exit 1; done)
If any level fails, stop immediately. Save the list of installed paths by level for removal. Keep the output from earlier installs too.
"skip (exists)" lines are correct: those files stay as they are.
"updated: <file> (level N rules added)" lines are correct. They mean the Level N rules were added to that instruction file.
"skip (exists): level N rules in <file>" lines are correct too. That section was already there.
A "NOTE: <file> is yours, not changed" line means the file has no framework marker (it is the user's own file, or one from v0.1.0). Do not edit that file. The level's rules are in a section file inside the framework copy. Repeat the NOTE in your final report so the user can add the rules by hand. Repeat any other NOTE about a level section as well.

Step 4. Inspect the installed files. The scripts ship executable. Do not proceed with setup if required files are missing or symlinked. Do not chmod unrelated or pre-existing files. Inspect any custom config before activating it. If a skipped executable differs from the framework, leave it untouched and stop for manual review. Never run untrusted project code to verify an install.

Step 5. Only for a config just created by this install, edit these keys in .claude/hooks.config. Preserve existing config and report any needed adjustments:
  - PRECOMMIT_SOURCE_PATTERN: a grep -E pattern for this project's source files, for example '\.py$' or '\.(ts|tsx)$'.
  - PRECOMMIT_TYPECHECK_CMD and PRECOMMIT_LINT_CMD: the project's real typecheck and lint commands. If the project has none, set them to ''.
  - Keep TDD_TEST_PATTERN and TDD_SOURCE_PATTERN as they are unless they cannot match this project's files.
  - Leave every other key as it is. Only the Advanced level uses BYPASS_SALT.
After reviewing the hook commands and config, run from the main checkout:
  python3 -I "$FW/scripts/manage-hooks.py" enable
If it refuses, stop and explain. If existing Git hooks were preserved, report that status.

Step 6. Keep one agent instruction file, then fill the placeholders.
  - If you are Claude Code, keep CLAUDE.md. If you are Codex or another agent that reads AGENTS.md, keep AGENTS.md. Delete the other one only if step 3 just created it. If the user uses both kinds of agents, keep both (then every later rule change goes into both files).
  - Fill only AGF files. These are the files this run created and the files an earlier AGF install made: any instruction file with the "<!-- agf:levels" line (also when it was there before this run), and SPRINT_STATE.md if AGF made it. Every other file that was there before this run belongs to the user: never edit it, even if it holds {{...}} text. That can be the user's own template syntax.
  - Live files: the instruction file(s) you kept, and SPRINT_STATE.md. An AGF placeholder looks like {{PROJECT_NAME}}. When you finish, no AGF placeholder may be left in them. Text like {{customer_name}} that the user added is not an AGF placeholder: leave it.
  - {{PROJECT_NAME}} = answer 1. {{BRANCH}} = answer 2. {{TEST_COMMAND}} = answer 3.
  - For the other placeholders, look at the project (language, package files, folders) and write what is true. If you cannot tell, write "TBD". For a command the project does not have, write "none".
  - SPRINT_STATE.md: {{SHORT_SHA}} = the output of: B=<main branch from answer 2>; git rev-parse --short --verify -q "refs/remotes/origin/$B" || git rev-parse --short --verify -q "refs/heads/$B" || echo "no commits yet". {{YYYY-MM-DD}} = today's date as YYYY-MM-DD. {{BRANCH}} = answer 2. Leave "none yet" where the file already says it.
  - If Beginner was installed earlier and its files still hold "TBD", replace each TBD the same way as a placeholder (only in files that have the "<!-- agf:levels" line, and in SPRINT_STATE.md if AGF made it).
  - Replace only the {{...}} markers and those TBDs. Keep every heading and every rule in the files, including the last line of each instruction file you keep (the marker later levels use).
  - Do not fill template files: docs/adr/TEMPLATE.md, docs/sprints/templates/*.md, docs/process/QUALITY_GATES.md, and the example rows in STATUS.md and BACKLOG.md keep their placeholders until the user first uses them.

Step 7. Verify. Run this and show the full output to the user:
  "$FW/scripts/verify-install.sh" --level intermediate --target .
Report static checks separately from runtime behavior. Correct only new files from this run, then retry at most twice. Never change existing user files, replace their hooks, or edit the verifier to get a pass. Lines marked UNVERIFIED are not failures: repeat each one in your report so the user can review it.

Step 8. Stop and report. Do not install anything more. Tell the user:
  - the files that were created, the git setting that was changed, and the last line of the verifier;
  - that nothing was committed: review the changes ("git status", "git diff"), then commit them;
  - if you are not Claude Code: the 3 skills in .claude/skills/ are plain markdown; paste the one you need into the task, or copy its rules into AGENTS.md;
  - this text, word for word:

  Your first week:
  1. Before a task that needs more than one session, write a plan from docs/sprints/templates/draft-plan.md. Fill the "state simulation": what the user sees before and after, and which thing gets worse.
  2. If a plan deletes or changes data, send it first to a second agent with "MODE: REVIEW-ONLY". Only then run it with "MODE: EXECUTE". Never both in one message.
  3. Get new backlog IDs only from scripts/next-backlog-id.sh. Close rows only with scripts/close-backlog-task.sh and real evidence.
  4. Commit each task in two steps: first the failing test alone (RED), then the fix alone (GREEN). The pre-push hook rejects a commit that has both.
  5. Close the work with docs/sprints/templates/closeout.md and its TDD Evidence table, then run: scripts/verify-closeout.sh <your-closeout.md>. It must exit 0.
  6. Quote the output of a check, never just "tests pass".

  When to move up: when you run several agents at the same time, or a destructive change ships (or almost ships). Then use the Advanced prompt if you use Claude Code. Until then, stay at this level.
```

Next: read [curriculum/level-1.md](../curriculum/level-1.md) and [curriculum/level-2.md](../curriculum/level-2.md).
