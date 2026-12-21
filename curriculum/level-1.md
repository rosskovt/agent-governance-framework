# Level 1 (Intermediate) — Workflow (~1 hour)

**Premise:** work now needs handoff artifacts. A plan someone else can review, a dispatch someone else can execute, a closeout someone else can audit. "Someone else" includes future sessions of the same agent.

## Install

```bash
<framework>/scripts/install.sh --level 1 --target /path/to/your-project
```

| File | Becomes | Purpose |
|---|---|---|
| `sprints/draft-plan.md.template` | `docs/sprints/templates/draft-plan.md` | Plan skeleton with mandatory sections |
| `sprints/dispatch.md.template` | `docs/sprints/templates/dispatch.md` | Self-contained executor work order |
| `sprints/closeout.md.template` | `docs/sprints/templates/closeout.md` | Evidence-based sprint close |
| `QUALITY_GATES.md.template` | `docs/process/QUALITY_GATES.md` | Gate taxonomy + gate-to-incident map |
| `instructions/level-1.md.template` | a marked section in `CLAUDE.md` / `AGENTS.md` / `GEMINI.md` | The Level 1 rules, inserted above the file's marker on install |
| `scripts/next-backlog-id.sh` | `scripts/next-backlog-id.sh` | Mints the next backlog ID after scanning the remote copy, the working copy, and every local branch tip |
| `scripts/close-backlog-task.sh` | `scripts/close-backlog-task.sh` | Closes one backlog row with evidence; refuses on a missing ID, an already-done row, or empty evidence |

Read [02-workflow](../docs/concepts/02-workflow.md) — it's the manual for this level.

## The rules that carry the weight

1. **Plans simulate their outcome.** State simulation section: user-visible before/after, count delta, **which entity gets worse**, recovery path. Non-negotiable for anything touching data or user-facing behavior. Scar: [case study 01](case-studies/01-mass-null-under-a-friendly-name.md).
2. **Plans are halt-free.** Open questions become decision rules with defaults ("if X → A, else B"). Stakeholder input at plan review and closeout only.
3. **Destructive plans get a second pair of eyes.** `MODE: REVIEW-ONLY` dispatch to another agent → concerns report → amend → `MODE: EXECUTE`. Modes never combine; executors refuse un-reviewed destructive EXECUTE.
4. **Recovery-flavored plans start with inventory.** Backups? Scripts? CI? Reports? Runbooks? — answered in the plan body before proposing new work. Scar: [case study 02](case-studies/02-the-50-dollar-backup-you-already-had.md).
5. **Closeouts quote gate outputs.** "All tests pass" is a claim; the quoted tail of the test run is evidence. (Level 2 adds machine verification of the rest.)

At this level the rules are process-enforced — the review pass is your enforcement. That's deliberate: learn the cycle before automating its audit.

## Exercise

Take a real upcoming change and write the plan with a state simulation. If "which entity gets worse" honestly comes out "none", ask the question differently: whose workflow, latency, data completeness, or attention is being spent? Something always pays; a plan that can't find it hasn't looked.

## Graduate to [Level 2](level-2.md) when

- An agent ships something not in the plan, or a closeout says "done" and you can't tell if it's true. (You'll know. It stings.)
