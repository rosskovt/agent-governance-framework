# Install prompt — Beginner (Level 0)

For: a solo builder who uses one AI agent. Works with any agent that can run shell commands (Claude Code, Codex, Cursor and others). Time: about 30 minutes, most of it reading.

What it changes: it adds 7 small markdown files to your project. No hooks, no scripts, no settings. Details and uninstall: [prompts/README.md](README.md).

How to use: open your agent in your project folder, copy everything inside the box below, and paste it as one message. You can add your three answers under the box to skip the questions.

```text
Install the Beginner level of the Agent Governance Framework into this project (the current folder).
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
If you cannot run shell commands: tell the user to download the repository at tag v0.6.0, then copy the files in the table of curriculum/level-0.md by hand, and do the checks of step 6 by reading the files.

Step 3. Install:
  "$FW/scripts/install.sh" --level 0 --target .
Show its output. "skip (exists)" lines are correct: those files stay as they are.

Step 4. Keep one agent instruction file. If you are Claude Code, keep CLAUDE.md. If you are Codex or another agent that reads AGENTS.md, keep AGENTS.md. Delete the other one only if step 3 just created it. If the user uses both kinds of agents, keep both (then every later rule change goes into both files).

Step 5. Fill the placeholders. Fill only AGF files. These are the files this run created and the files an earlier AGF install made: any instruction file with the "<!-- agf:levels" line (also when it was there before this run), and SPRINT_STATE.md if AGF made it. Every other file that was there before this run belongs to the user: never edit it, even if it holds {{...}} text. That can be the user's own template syntax.
  - Live files: the instruction file(s) you kept, and SPRINT_STATE.md. An AGF placeholder looks like {{PROJECT_NAME}}. When you finish, no AGF placeholder may be left in them. Text like {{customer_name}} that the user added is not an AGF placeholder: leave it.
  - {{PROJECT_NAME}} = answer 1. {{BRANCH}} = answer 2. {{TEST_COMMAND}} = answer 3.
  - For the other placeholders, look at the project (language, package files, folders) and write what is true. If you cannot tell, write "TBD". For a command the project does not have, write "none".
  - SPRINT_STATE.md: {{SHORT_SHA}} = the output of: B=<main branch from answer 2>; git rev-parse --short --verify -q "refs/remotes/origin/$B" || git rev-parse --short --verify -q "refs/heads/$B" || echo "no commits yet". {{YYYY-MM-DD}} = today's date as YYYY-MM-DD. {{BRANCH}} = answer 2. Leave "none yet" where the file already says it.
  - Replace only the {{...}} markers. Keep every heading and every rule in the files, including the last line of each instruction file you keep (the marker later levels use).
  - Do not fill template files: docs/adr/TEMPLATE.md and the example rows in STATUS.md and BACKLOG.md keep their placeholders until the user first uses them.

Step 6. Verify. Run this and show the full output to the user:
  "$FW/scripts/verify-install.sh" --level beginner --target .
If the last line starts with "INSTALL VERIFICATION FAILED", fix each FAIL line that names an AGF file and run it again (at most 3 runs). If a FAIL line names a file the user had before, do not edit that file: show the line to the user. Never edit the verifier.
If the last line starts with "INSTALL VERIFICATION HAS UNVERIFIED ITEMS", nothing failed. Do not change the user's own files to get a pass. Repeat each UNVERIFIED line in your report so the user can review it.

Step 7. Stop and report. Do not install anything more. Tell the user:
  - the files that were created, and the last line of the verifier;
  - that nothing was committed: review the changes ("git status", "git diff"), then commit them;
  - this text, word for word:

  Your first week:
  1. Start every agent session with: "Read SPRINT_STATE.md first."
  2. When you merge work, update SPRINT_STATE.md in the same commit.
  3. Write one decision record per decision: copy docs/adr/TEMPLATE.md to docs/adr/0001-<short-name>.md. Your first one: why you keep live state (SPRINT_STATE.md) apart from history (STATUS.md).
  4. Save proof of work as dated files in docs/reports/, named YYYY-MM-DD-<type>-<what>.md.
  5. Use real dates (2026-11-17), never "last week".
  6. Test it: open a fresh session and ask "What is the state of this project and what is next?" A good answer comes from SPRINT_STATE.md, not from guessing.

  When to move up: when one task needs more than one session, or a second agent or person joins the project. Then use the Intermediate prompt. Until then, stay at this level.
```

Next: read [curriculum/level-0.md](../curriculum/level-0.md) for the reasons behind each habit.
