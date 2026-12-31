# Guide

The full map of the framework. New here? Start with the 30-second install in the [README](../README.md); come back when you want the why and the depth.

Manual install from a clone, for reference:

```bash
git clone --branch v0.7.1 https://github.com/rosskovt/agent-governance-framework
cd your-project
../agent-governance-framework/scripts/install.sh --level 0
```

## The problem this solves

Agents fail in predictable ways:

| Failure | Real incident behind it | Gate that stops it |
|---|---|---|
| Destructive change framed as success | Mass-NULL of 24 rows shipped under a plan calling it "soft-NULL, fallback kicks in" | State simulation + mutation guardrails |
| Rebuilding what already exists | $50 paid re-acquisition proposed while a backup held the exact data | Inventory-first check |
| Fake TDD evidence | Test + fix bundled in one commit — no proof the test ever failed | Red/green commit-order gate |
| False-green verification | Rebase rewrote commit SHAs; format-only checker still passed | SHA-reachability verification |
| Green check that never ran | Draft-PR jobs were skipped and a conflicted branch got no CI events; "no failed checks" was reported as CI passing | Required-job-ran confirmation (status + conclusion, not skipped, not missing) |
| Verification theater | "Deployed" confirmed by grepping for a string instead of checking git ancestry + behavior | Verify-before-claiming discipline |
| Duplicate backlog IDs | Two agents minted the same row ID on the same day from stale checkouts; the collision surfaced at merge time | One shared backlog, read from the remote; IDs only via `scripts/next-backlog-id.sh` |
| Double spend on a retry | A paid call timed out, the agent retried blind, and the provider billed both attempts | Reconciliation-first rule: an unknown outcome counts as spent until checked against the provider |

Every gate in this framework exists because an agent actually made that mistake. The [case studies](../curriculum/case-studies/) teach each one.

## The four layers

1. **[Core governance](concepts/01-core-governance.md)** — shared state files, decision records, quality-gate taxonomy, report conventions. The "where does truth live" layer.
2. **[Workflow](concepts/02-workflow.md)** — PLAN → REVIEW-ONLY → EXECUTE → CLOSEOUT dispatch cycle with evidence requirements. The "how work ships" layer.
3. **[Orchestration](concepts/03-orchestration.md)** — lead-agent operating mode, model routing, escalation ladder. The "who does what" layer.
4. **[Memory](concepts/04-memory.md)** — typed memory files, session-start injection, applied-learning loop. The "how the system gets smarter" layer.

Plus the cross-cutting **[evidence discipline](concepts/05-evidence.md)**: no claim without a re-runnable check.

## Manual install (Level 0)

The script copies these for you. To do it by hand, copy them from `templates/` into your project and fill the `{{PLACEHOLDERS}}`:

1. `CLAUDE.md.template` → `CLAUDE.md` and `AGENTS.md.template` → `AGENTS.md` (agent instructions; also copy to `GEMINI.md` if you run Gemini-family agents — see [ADAPTING.md](../ADAPTING.md))
2. `SPRINT_STATE.md.template` → `SPRINT_STATE.md` (single live state file)
3. `STATUS.md.template` → `STATUS.md` (historical narrative)
4. `adr.md.template` → `docs/adr/TEMPLATE.md` (decision records)
5. `reports-README.md.template` → `docs/reports/README.md` (report naming convention)
6. `BACKLOG.md.template` → `BACKLOG.md` (shared cross-agent backlog; its ID/close scripts arrive at Level 1)

For Levels 1–3, `scripts/install.sh --level N` adds that level's rules as one marked section above the `<!-- agf:levels` marker in your instruction files, and a file without the marker is left alone. After a new release, `scripts/install.sh --level N --update-rules` replaces a section you did not edit ([ADR-0011](decisions/0011-section-update-path.md)).

Then read [curriculum/level-0.md](../curriculum/level-0.md) for how to use them, and stop. **Do not install more until you hit the graduation trigger.**

## Adoption levels

Most governance adoptions fail by installing everything on day 1 — the ceremony collapses under its own weight before it earns trust. Adopt a level only when your project hits its trigger. Public names map to levels: Beginner is Level 0, Intermediate is Levels 1–2, Advanced is Level 3.

| Level | What you get | Install when |
|---|---|---|
| **Beginner — Level 0: Shared state** | State files, shared backlog, ADRs, report naming | Starting any agent-driven project |
| **Intermediate — Level 1: Workflow** | Plan/dispatch/closeout templates, review-first dispatch, DoD checklist, backlog ID/close scripts | First multi-session task, or a second agent joins |
| **Intermediate — Level 2: Evidence** | Red/green commit gate, TDD evidence table, closeout verifier, pre-commit + pre-push hooks | First time an agent ships off-plan or claims a fake "done" |
| **Advanced — Level 3: Full governance** | Destructive-write hook, session-handoff hook, memory system + hub validator, worktree preflight, orchestration contract, quality-gate taxonomy | Multi-agent orchestration, or a data-loss near-miss |

Details: [curriculum/README.md](../curriculum/README.md).

## Repo map

```
get.sh             — one-command Beginner install (download, then run)
docs/concepts/     — the six concept docs (read in order, 00 → 05)
docs/decisions/    — this framework's own ADRs (dogfooding the template)
templates/         — copy-in files (state, backlog, handoff, sprints, memory) with {{PLACEHOLDER}} markers
templates/instructions/ — Level 1–3 rule sections that install.sh inserts into the instruction files
skills/            — 7 discipline skills (Claude Code Skill format, adaptable)
hooks/             — executable guardrail hooks + wiring instructions
hooks/native/      — opt-in adapter that runs two of the guards in Codex and Antigravity
prompts/           — paste-in install prompts for your own agent (Beginner, Intermediate, Advanced)
scripts/           — install + verifiers: install, verify-install, verify-closeout, verify-framework, memory hub check/link, worktree preflight, next-backlog-id, close-backlog-task
curriculum/        — level-by-level adoption guide + incident case studies
examples/toy-project/ — fixture for dry-runs and curriculum exercises
```

## Conventions used throughout

- `{{PLACEHOLDER}}` — fill in before use; `verify-framework.sh` in your project can grep for leftovers.
- Every doc ends with an **Adapting to other agents** note where behavior differs outside Claude Code.
- Files stay under 400 lines; long content splits into linked sub-files (large files degrade agent planning).
- Dates are absolute (`2026-07-06`), never relative ("last week") — agents lose the reference frame across sessions.

## Non-goals

- Not a CI system. Gates here run at agent-time and commit-time; wire heavyweight checks into your own CI.
- Not a prompt library. The templates encode *process*, not product prompts.
- Not tool lock-in. Levels 0–2 share Markdown rules and Git checks. Managed hook setup requires Python 3. Level 3 ships Claude Code hooks (other agents: [ADAPTING.md](../ADAPTING.md)).
