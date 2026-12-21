# 01 — Core governance: where truth lives

Agent sessions are amnesiac: context compacts, sessions end, different models rotate through. Anything not written down in an agreed place effectively didn't happen. This layer fixes *where things are written down* so every session reconstructs the same picture.

## The state file pair

**`SPRINT_STATE.md`** ([template](../../templates/SPRINT_STATE.md.template)) is the single live state: current sprint, active dispatches, open gates, next planned work. Rules:

- Updated as part of every merge and deploy — not as a follow-up task.
- Sessions read it FIRST and never report project state from memory.
- Its `deployed_sha` is a cache; deployed truth is verified against the deployment target itself.

**`STATUS.md`** ([template](../../templates/STATUS.md.template)) is the rolling history — newest-first narrative of what each sprint shipped, with links to evidence. Never mix live state into it.

Why two files: a live file that also accumulates history grows until agents stop reading it; a history file that also claims current state goes stale silently. The split is load-bearing. Record it in an ADR (the [tracker-steward skill](../../skills/tracker-steward/SKILL.md) enforces the discipline).

## The instruction file(s) and the drift rule

`CLAUDE.md`, `AGENTS.md`, and `GEMINI.md` (when using Gemini-family agents; see [templates](../../templates/) and [ADAPTING.md](../../ADAPTING.md)) carry the standing rules agents load every session. If you keep two or more instruction files (mixed-agent teams), the **drift rule** applies: keep all active instruction files **byte-identical**, update them in the same commit, and enforce it with `scripts/check-memory-index.sh --instruction-sync`. `hooks/pre-commit` runs it on staged files with `--staged`, and the CI example `templates/github/governance-checks.yml.template` runs it with `--ci`. Drifted instruction files are worse than one file — each agent follows whichever copy it loaded.

Keep instruction files ROUTING-shaped: rules and pointers, not knowledge dumps. Learnings go to [memory](04-memory.md); long procedures go to runbooks; the instruction file links them.

## Architecture Decision Records

One decision per file in `docs/adr/` ([template](../../templates/adr.md.template)). The framework's addition to standard ADR practice: an **"Incident/need that motivated this"** field at the top. Agents (and new humans) relitigate decisions constantly; the incident field is what makes a decision stick without re-arguing it from scratch.

Governance decisions especially belong here: the state-file split, the destructive-mutation policy, model routing. Product decisions too, once they're settled enough that relitigating them costs more than reading a page.

## Quality gates taxonomy

`docs/process/QUALITY_GATES.md` ([template](../../templates/QUALITY_GATES.md.template)) tracks three sections:

- **A. Enforced gates** — what actually blocks today, with enforcement point (hook / script / CI / process) and **birthing incident**.
- **B. Proposed gates** — wanted but not yet built. Honest backlog beats pretending.
- **C. Gate-to-incident map** — which gate would have caught which past incident. This is the document that keeps ceremony honest: a gate with no incident and no plausible incident is a deletion candidate.

## Reports

`docs/reports/` ([README template](../../templates/reports-README.md.template)) holds dated evidence artifacts: `YYYY-MM-DD-<type>-<descriptor>.md`. Types: review, closeout, audit, assessment, backup receipt. Raw mutation backups go to protected private storage outside the worktree, with only a sanitized receipt here. Dumps and receipts are never overwritten, and a dump is restore-verified before apply.

## Shared backlog

Parallel agents need ONE backlog, and they need to read it from the same place: `BACKLOG.md` ([template](../../templates/BACKLOG.md.template)). One file per repository, read from the **remote default branch** (`git fetch` first) — never from the checkout the session happens to hold. Both rules exist because agents working from stale branches minted the same row ID on the same day and only found the collision at merge time: the local checkout is not the backlog everyone else sees.

- New IDs come only from [`next-backlog-id.sh`](../../scripts/next-backlog-id.sh), which reads the remote copy, the working copy, and every local branch tip, then prints max+1. An ID invented locally is an ID someone else has already used.
- Close a row only with **evidence** — a merge/deploy link or a commit SHA — via [`close-backlog-task.sh`](../../scripts/close-backlog-task.sh). A row moves to Done when the evidence says the work is real, not when a session remembers doing it.
- Groom on every merge and deploy: the backlog is part of the merge, like the state file.

## Placement rules (worth stating explicitly)

- Plans and sprint docs live in the repo (`docs/sprints/`), never in agent-tool home directories — other agents and future sessions can't see those.
- Durable docs get canonical folders (`docs/adr/`, `docs/reports/`, `docs/runbooks/`, `docs/sprints/`); agents told "put docs in docs/" without structure invent new folders every session.

<!-- Adapting to other agents: see ADAPTING.md in the framework repo. This layer is plain markdown + git — fully portable. -->
