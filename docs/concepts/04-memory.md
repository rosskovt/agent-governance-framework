# 04 — Memory: how the system learns

Agents repeat mistakes across sessions unless corrections are captured somewhere the *next* session actually loads. This layer turns one-off feedback into standing behavior.

## Typed memory files

One fact per file in `memory/`, with frontmatter (`name`, `description`, `metadata.type`). Four types ([templates](../../templates/memory/)):

| Type | Contains | Example |
|---|---|---|
| `user` | Who the stakeholder is: role, preferences, decision boundaries | "Stakeholder reviews post-hoc; pause only for irreversible/spend" |
| `feedback` | Corrections and confirmed approaches, with **Why** and **How to apply** | "Serialize long build agents — 3 parallel workers burned the session budget half-done" |
| `project` | Ongoing goals/constraints not derivable from code or git | "Launch target 2026-09; kill criteria at month 3/5/8" |
| `reference` | Pointers to external systems: dashboards, tickets, IDs | "Analytics project ID + endpoint + where the key lives" |

`feedback` is the load-bearing type: it's where incidents become rules. A feedback memory without a **Why** (the incident) and a **How to apply** (concrete steps) is an opinion, not a memory.

## The index

`memory/MEMORY.md` ([template](../../templates/MEMORY.md.template)) is one line per memory: `- [Title](file.md) — hook`. The index is what sessions load by default; individual files load on relevance. Rules:

- Index only — never put memory *content* in the index; it drifts from the files.
- Grouped by theme so a 60-memory index stays scannable.
- Validate occasionally: every index line points to a file, every file has an index line.

## The single-source rule

A learning lives in exactly ONE memory file. The instruction file (`CLAUDE.md`/`AGENTS.md`) carries a pointer to `MEMORY.md`, never copies of the rules. The source project learned this the hard way: the same lesson ended up phrased three ways in three places (instruction-file bullet, memory file, skill), and the three versions drifted until agents followed whichever they saw last. When a memory graduates into a skill or a hook, the memory file gets updated to point at the enforcement — not duplicated alongside it.

**Superseded guidance is edited, not stacked.** Run a reconcile pass over the memory index every week. When a newer rule replaces an older allowance, edit the old entry to name the rule that supersedes it, and update its index line. Two entries that disagree are worse than one stale entry — agents follow whichever they read last.

## In-repo hub + symlink

The hub lives **inside the repo** (`memory/`), and each agent's private memory path is routed to it:

- **Why in-repo.** An agent that did not write a memory can only read files that are in the repo. A hub kept in a tool-private directory (the per-project memory folder under the tool's home) is invisible to every other agent — and once a second private location exists, the two hubs silently fork: each correction lands where its writer knew to put it and the other copy drifts. A hub in the repo is reviewable, diffable, and travels with branches and worktrees.
- **How.** Keep the hub in the repo, then make the private memory path a symlink to it: `scripts/link-claude-memory.sh --hub memory`. The agent keeps writing where it always did; the writes land in the repo, and other agents read the same files — instruction #1 in `CLAUDE.md`/`AGENTS.md` is "read `memory/MEMORY.md`" ([ADAPTING.md](../../ADAPTING.md) maps this per agent).
- **Refuse to fork.** `link-claude-memory.sh` will not touch a private path that is a real directory unless `--migrate` is passed: it copies files the hub does not already have (never overwriting), parks the old directory as `<path>.pre-hub-YYYYMMDD`, then links. Nothing is deleted, nothing is overwritten.
- **Validate.** `scripts/check-memory-index.sh [--claude-symlink] [--staged]` checks frontmatter, index integrity in both directions, the `INJECT_FILES` set, and that the private path resolves to the hub. `--staged` reads the git index instead of the working tree, so `hooks/pre-commit` validates what the commit will actually contain. `--ci` skips the machine-local `--claude-symlink` check. A real directory where the symlink belongs fails with the exact fix command.
- **Still private.** A hub in the repo is private-repo content, not public content: locations, routes, and IDs yes; credential values never. Report where a secret lives, never what it is.

**Scheduled writers.** An automation that captures learnings writes to the hub and stays bounded: **at most 2 new entries per run**, each carrying `source: automation` in its frontmatter so a human can tell automated captures from stakeholder feedback. It writes one index line per entry and never rule bodies into instruction files — those files link to memory, they do not carry it.

## Session-start injection

The highest-value memories don't wait to be recalled — a SessionStart hook ([hooks/session-start-inject-memory.sh](../../hooks/session-start-inject-memory.sh)) injects a small set of files as *active discipline* at the top of every session. Configuration rules:

- ≤5 files, ~8KB total. This is a discipline briefing, not an archive dump.
- Ordered **most-violated-first** — the injection slot is for rules agents actually break, not rules they already follow.
- Rotate: when a rule stops being violated (it became a hook, or behavior stuck), swap it out for the current worst offender.

Without hooks (other agents): instruction #1 in `AGENTS.md` is "read `memory/MEMORY.md`; treat feedback entries as active rules" — weaker, so restate critical rules in dispatch documents.

## The applied-learning loop

The full loop, end to end:

1. **Incident** — an agent fails, or the stakeholder corrects something (often repeatedly).
2. **Capture** — a `feedback_` memory with Why + How-to-apply, same session, while details are fresh. Convert relative dates to absolute.
3. **Inject** — if it's a repeat offender, add to the session-start injection set.
4. **Harden** — if injection doesn't stop it, escalate to enforcement: a skill (if judgment is needed), a hook or script (if it's mechanical). Update the memory to point at the enforcement.
5. **Retire** — memories that turn out wrong get deleted, not amended into mush.

The test of the whole layer: *does the same correction ever need to be given three times?* If yes, the loop is broken at step 3 or 4.

## When to offer a skill

When a process repeats, the stakeholder re-explains it, or a mistake is worth keeping, say so in one line: what repeats, the proposed skill name, why. Order matters: if a machine can check it, propose a test, hook, or lint first; if it needs judgment or spans several steps, offer a skill; a single behavior rule with no process is a memory entry; a one-off mistake gets nothing. Offer, then wait, and check for an existing skill first — prefer an edit. The risk on the other side is real: when every mistake becomes a skill, the rule set grows until agents stop reading it.

<!-- Adapting to other agents: see ADAPTING.md in the framework repo. Files + index are portable; only the injection hook is Claude Code-specific. -->
