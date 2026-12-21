# 02 — Workflow: how work ships

The dispatch cycle: **PLAN → (REVIEW-ONLY) → EXECUTE → CLOSEOUT**. Each phase produces a dated artifact; each transition has a gate. The cycle is agent-agnostic — the same dispatch document has driven different executor agents interchangeably.

## PLAN

A plan ([template](../../templates/sprints/draft-plan.md.template)) is written by the lead agent, filed in `docs/sprints/YYYY-MM-DD-<slug>.md`. Mandatory sections beyond the obvious:

**State simulation.** For any plan touching data or user-facing behavior:
- What the primary user-facing surface shows BEFORE vs AFTER
- Count delta on the primary affected table/resource
- **Which entity gets worse** — name one; a "none" answer must be argued
- Recovery path, citing the actual backup file or backup step

This section exists because a destructive change once shipped as a "success" purely by the plan's own framing ([case study 01](../../curriculum/case-studies/01-mass-null-under-a-friendly-name.md)). The simulation forces the plan to look at its output the way a user will.

**Pre-mortem on every fix plan.** A fix plan starts with the cause and the fix, never with "you are right". Add three lines: after this ships, what fails next, and why? Cover the whole failure class, or name the open risk in one line. A fix that covered the three seen shapes of an invalid answer met a fourth shape the next morning and blocked the campaign ([case study 09](../../curriculum/case-studies/09-fixed-the-shapes-not-the-class.md)); the durable fix judged any invalid answer, not an allowlist of shapes. A reviewer rejects a fix plan without this section.

**Decision rules (halt-free planning).** Every open question in the plan becomes a rule with a default: "if X, do A; else B." Plans that block mid-flight on stakeholder questions stall for days — the stakeholder is not watching in real time. Stakeholder input happens at exactly two points: plan review and closeout. If a question truly cannot be defaulted (irreversible, spend), it must be resolved *before* dispatch, not parked inside the plan.

**UI mocks before build.** A UI change that visibly changes the current design — a new section or page, a layout change, a new interaction or component, a visible change to cards or navigation — needs 2–3 mocks and the stakeholder's pick before any code. Copy and typo fixes, bug fixes that restore the intended look, spacing and token tweaks, and accessibility fixes with no visual change skip it; when unsure, make mocks. Mark the agent's pick, give each version a one-line main risk, use real content, and show them where the stakeholder can see them on a phone. This is the only added human pause: the agent works on other tasks while it waits, and the chosen version goes into the PR body ([rule](../../templates/rules/ui-mocks-before-build.md.template)). In sprint plans the pick happens during plan review, before dispatch.

**Inventory-first (for recovery/rebuild/mass-fix plans).** Five answers at the top of the plan body: existing backups? ops scripts? CI workflows? prior reports? runbooks? ([case study 02](../../curriculum/case-studies/02-the-50-dollar-backup-you-already-had.md), [skill](../../skills/inventory-first/SKILL.md))

## REVIEW-ONLY (conditional, mandatory for destructive plans)

Any plan touching data, schema, environment, or deployment config goes to a **second agent** in REVIEW-ONLY mode first. The reviewer returns a concerns report to `docs/reports/` (AGREE / AMEND / REJECT per task); the lead amends or the stakeholder overrides; only then EXECUTE.

Two hard rules:
- **Modes never combine.** A dispatch is `MODE: REVIEW-ONLY` (no commits, no writes, no scripts run) or `MODE: EXECUTE`. An executor that "reviews and then just fixes it" has skipped the gate.
- **Executors refuse.** An executor receiving an EXECUTE dispatch for a destructive plan without a prior review report refuses, unless the dispatch quotes an explicit stakeholder waiver.

**Review scope: code and behavior only.** A merge review judges the change's correctness, safety, data, and spend risks. Wording, formatting, and closeout-format findings from a merge reviewer are non-blocking notes — record them, fix them in passing if trivial, and move on; they never open another review round. A project that let wording findings trigger re-reviews looped on prose and never converged: each round manufactured new phrasing to argue about. Escalate to another round only for a real correctness, safety, data, or spend finding.

## EXECUTE

The dispatch document ([template](../../templates/sprints/dispatch.md.template)) is a self-contained work order: mode, branch, per-task specs (problem grounded in `file:line`, design steps, concrete failing assertions), guardrails, Definition of Done, closeout requirements.

**Per-task commit discipline** (restated verbatim in every dispatch — executors drift on this more than anything else):
- One **RED commit** per task: test only, with the failing output pasted into the commit body.
- One **GREEN commit** per task: implementation only.
- Bundled test+fix commits are rejected at closeout ([case study 03](../../curriculum/case-studies/03-bundled-commits-fake-tdd.md)).

**Mass-mutation guardrails** apply to any script touching more than a handful of rows of non-reconstructible data: a restore-verified dump in protected private storage outside the worktree, a sanitized receipt in `docs/reports/`, refusal when that storage is missing or unwritable, refusal to overwrite, and a halt on exceeding expected-count. ([skill](../../skills/data-mutation-sentinel/SKILL.md))

**Paid or external calls fail closed.** When the outcome of a paid or otherwise side-effecting external call is unknown — timeout, crash, ambiguous error — assume the spend or the side effect happened. Block automatic retries until the attempt has been reconciled against the provider's record (usage or billing line, request status by id). A project retried a timed-out paid call blind and paid twice for one result; a retry is only safe once the first attempt is accounted for.

## CLOSEOUT

The closeout ([template](../../templates/sprints/closeout.md.template)) closes the loop with evidence, not narrative:

- **TDD Evidence table** — one row per planned task: `Task | Red commit | Fix commit | Delta | First failing output`. Missing row = sprint rejected.
- **Gate outputs** — the tail of each Definition-of-Done gate run, quoted.
- **Deployment verification** — before/after state on the target, verified against the target.
- **Review** — the author, and 0, 1 or 2 reviewers with names or a reason. `verify-closeout.sh` enforces it.
- **Deviations from plan** — even if "none". `verify-closeout.sh` enforces it: the section must exist, and each line must be `- <what changed> — <why>`, or the single word `none`. The plan itself is never rewritten after the work: it stays the record of what was agreed, and the closeout records how reality differed. (Why enforced: in the source project this section was a written rule for months, and a sample of 10 recent closeouts had 0 deviations sections — a rule with no check decays.)

Then run [`verify-closeout.sh`](../../scripts/verify-closeout.sh): every cited SHA must exist, be reachable from HEAD, and red must precede green. Format-checking is not verification ([case study 04](../../curriculum/case-studies/04-rebase-broke-the-evidence.md)); **any rebase after the table is written invalidates every SHA** — regenerate and re-run.

Finally: update the live state file (part of the merge, not a follow-up) and file the closeout under `docs/reports/`.

**Doc links resolve where the reader opens them.** Docs written in a worktree are not in the main checkout until it is fast-forwarded after merge. Before giving a relative link, fast-forward the main checkout (`git merge --ff-only origin/main`) and `ls` the exact path there. If the work is not merged yet, give the hosted file URL or send the file. Never `git add -A` or reset in a shared checkout.

## Definition of Done

Keep a project-specific DoD checklist in the instruction file. Universal core: tests pass (full suite, not scoped — scoped runs miss cross-file regressions), typecheck, lint, build. Add your project's own gates (visual regression, accessibility, dark mode, mobile viewport…) — and never weaken a gate to pass it; a failing gate is evidence, not inconvenience.

<!-- Adapting to other agents: see ADAPTING.md in the framework repo. The dispatch document IS the adaptation layer — any agent that can read markdown can execute it. -->
