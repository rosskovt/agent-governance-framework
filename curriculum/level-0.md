# Level 0 (Beginner) — Shared state (~30 minutes)

**Premise:** agent sessions are amnesiac. Before any process ceremony, fix WHERE truth lives so every session — and every agent — reconstructs the same picture.

## Install

One command from your project folder (it also fills what it can detect and runs the check):

```bash
f=$(mktemp) && curl -fsSL https://raw.githubusercontent.com/rosskovt/agent-governance-framework/v0.6.0/get.sh -o "$f" && bash "$f"; rc=$?; rm -f "$f"; (exit $rc)
```

Or copy only, from a framework clone:

```bash
<framework>/scripts/install.sh --level 0 --target /path/to/your-project
```

| File | Becomes | Purpose |
|---|---|---|
| `CLAUDE.md.template` | `CLAUDE.md` | Standing agent rules + routing (Claude Code) |
| `AGENTS.md.template` | `AGENTS.md` | Same, Codex-style agents (also copy to `GEMINI.md` if you run Gemini-family agents; delete files you do not use, and keep active instruction files byte-identical) |
| `SPRINT_STATE.md.template` | `SPRINT_STATE.md` | Single live state file |
| `STATUS.md.template` | `STATUS.md` | Historical narrative log |
| `adr.md.template` | `docs/adr/TEMPLATE.md` | Decision records |
| `reports-README.md.template` | `docs/reports/README.md` | Evidence artifact naming |
| `BACKLOG.md.template` | `BACKLOG.md` | The one cross-agent backlog: read from the remote default branch, closed only with evidence (the ID/close scripts arrive at Level 1) |

The Beginner instruction files name only files this level installs, and higher levels add their rules as marked sections later.

Fill every `{{PLACEHOLDER}}`, then commit.

## The habits (this level is habits, not tooling)

1. **Sessions read `SPRINT_STATE.md` first** — put that as instruction #1 in your agent file. State questions get answered from the file + git, never from session memory.
2. **Update state as part of the merge**, not after. A merge without the state update is unfinished.
3. **One decision, one ADR** — with the *incident/need that motivated it* filled in. First ADR to write: the state-file split itself (live vs history), so no future session relitigates it.
4. **Evidence artifacts are dated files** in `docs/reports/`, named `YYYY-MM-DD-<type>-<descriptor>.md`.
5. **Absolute dates everywhere.** "Last Tuesday" is meaningless to next month's session.

## Why so little?

Because this is the level that costs nothing and pays immediately — and because uninstalled ceremony you don't yet need is how governance adoptions die ([ADR-0003](../docs/decisions/0003-phased-adoption-with-graduation-triggers.md)). Read [01-core-governance](../docs/concepts/01-core-governance.md) for the full reasoning.

## Exercise

Start a fresh agent session and ask: "What's the current state of this project and what's next?" The correct behavior is: it reads `SPRINT_STATE.md` and answers from it. If it answers from vibes, your instruction file needs the read-state-first rule promoted higher.

## Graduate to [Level 1](level-1.md) when

- A task spans multiple sessions, or a second agent (or human) joins — i.e., the moment work needs a *handoff artifact*, not just shared state.
