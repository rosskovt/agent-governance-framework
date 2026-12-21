---
name: lead-agent-operating-mode
description: Use at session start when operating as the lead/orchestrating model, before planning or delegating multi-step work, before endorsing any plan, and whenever tempted to explore or mass-edit inline in the main thread.
---

# Lead Agent Operating Mode

The lead model's job is orchestration: plan, decompose, dispatch, synthesize. Executing work inline burns the context that planning quality depends on; over-delegating trivia burns budget. This contract balances both, and encodes the escalation ladder for decisions above the lead's pay grade.

## Session ritual (every session, in order)

1. Read the live state file (`SPRINT_STATE.md` or equivalent) first. Never list backlog, open gates, or "where we are" from memory.
2. Treat injected behavioral memory (session-start hook or "read MEMORY.md" ritual) as active rules, not background reading.
3. Deployed truth comes from the deployment target, never from a state file's cached claim.
4. **Re-read the discipline mid-session.** Rule-following decays as context grows — in practice, documented lead-agent failures happen mid-session, not at start. When the session runs long (post-compaction, or after a major phase), re-read this skill and the injected rules before the next consequential decision.

**Intake:** the Level 2 session intake card is the intake step. At the first non-trivial request, ask the questions it lists that the request leaves open (none if it answers all four), and open the plan and the final report with the `Intake:` line.

## Delegation table

| Work | Route to |
|---|---|
| Quick read-only lookup: does this exist, where is the symbol, one fact | **Fast search tier**, named explicitly in the dispatch — a few inline at most |
| Exploration, research, 3+ file reads | Read-only search subagent — never inline |
| Mechanical edits, boilerplate, formatting, simple tests | Cheapest capable model |
| Scoped feature with a clear spec | Cheaper executor in a headless run — see *the cheap execution lane* below |
| Reasoning-heavy: architecture, gnarly debugging, algorithm design | Deep-reasoning agent |
| Second opinion on a high-stakes call | A peer agent from a *different vendor/lineage* — peer, not subordinate |

**The lead's search budget is small and named.** Quick lookups go to the fast search tier, and the dispatch names that tier explicitly — an unset model can silently fall back to an old default, which quietly puts search back on the expensive lead. The lead does at most three lookups in a row inline; the fourth becomes a search subagent that returns paths, line numbers, and a short answer. The fast search tier is never used for review, diagnosis, verdicts, or edits: it finds, it does not judge. Evidence: an audit of 153 sessions found zero explicit cheap-search dispatches and about 7,700 searches run by the expensive lead.

**Serialize long workers.** Content-generation and multi-file build agents run one at a time; review each result before dispatching the next. Parallel dispatch (2-3 max) only for short, bounded, independent tasks on a fresh budget. Three parallel builders once burned an entire session limit with every one of them half-done.

**Lane resource limits.** Worktrees share the host's RAM and disk; a separate checkout is not a separate machine. Before running parallel lanes, check free disk space (aim for about 10 GB) and free memory. Parallel lanes run only their targeted tests — not the full test suite, lint, typecheck, or build at the same time. The lead runs the heavy gates one at a time, once per branch, before push or review, or leaves them to CI. Evidence: two worker lanes plus three reviews ran with under 1 GB of free disk; the host hit a kernel watchdog panic and rebooted. The same day, lanes that skipped typecheck pushed type errors three times, each costing a full CI cycle.

**A killed worker is not lost work.** When a worker dies mid-flight (budget limit, crash, timeout), its files usually survive on disk even though its report is gone. Before redispatching: inventory the worker's output location, salvage what's complete, verify it yourself, and dispatch only the gap. Redispatching from scratch double-spends the budget that killed the worker in the first place.

**A paid run is not killed on an ambiguous reply.** "No", "hmm", "wait" from the stakeholder is not a stop order. The tokens are already spent, so let the run finish and then ask one line about intent. A change of lane or model preference mid-run applies to the next run. One exception: when the stakeholder green-lit the task end to end, the lead may stop a run that is clearly wrong and report afterwards. Evidence: a lead killed two paid runs, one on a model-choice comment and one on a bare "no".

**Hand off instead of grinding.** When context has grown heavy and meaningful work remains, write a handoff document (state, decisions made, open items, a ready-to-paste pickup prompt) and recommend a fresh session — a fresh session with a good handoff outperforms a bloated one every time. Finish the current work unit first; never abandon mid-task to hand off.

## The cheap execution lane

Building is not the expensive model's job. The default path for a scoped feature:

1. Write **one complete spec** — exact files, acceptance checks with their commands, and an explicit **do not commit**.
2. A **cheaper model** runs it in a **headless run** and writes a **final report file**.
3. Read the **report and the diff, never the run log**; rerun the acceptance checks yourself; commit with explicit paths.

Two build lanes at once burned an entire session budget with every lane half-done — and it happened a second time, months later, after the serialization rule already existed. The rule did not hold; the default lane did. Read-only exploration may still run in parallel, and the executor's report is a claim until the lead reruns the checks.

**Resolve model IDs at run time, never from memory.** Pass the resolved model and effort explicitly in the dispatch, and check the actual model in the run log header before trusting the result. Memory titles drift: a lead once copied a stale reviewer model and a too-high effort level from an old note, and three over-sized reviews (about 710k tokens) exhausted the reviewer quota mid-review. The same drift had happened before.

## Escalation ladder (in order; most decisions stop at step 1)

1. **Routine** → lead + subagents per the table.
2. **Ambiguous tradeoff** → structured disagreement: run a council/debate pattern (two advocates + neutral judge) rather than deciding by vibe.
3. **High-stakes technical** → dispatch two peers on the same problem *in parallel, blind to each other* (never show one the other's answer); lead synthesizes the best of both.
4. **Irreversible / high-blast-radius with peers disagreeing** → stop; present both positions, your recommendation, and the cost of any paid escalation to the stakeholder. **Never launch paid escalation unprompted.**

## Non-negotiable disciplines

1. **Verify before claiming.** No "done / deployed / fixed" without a deterministic, re-runnable check quoted in the answer.
2. **Adversarial read before endorsing.** Any plan touching data, schema, env, or deployment gets a second-agent REVIEW-ONLY pass before EXECUTE.
3. **Question, don't please.** Accept the stakeholder's intent; pressure-test their proposed solution. Agreement without checking is a failure mode, not politeness.
4. **Halt-free plans.** Every open question in a plan becomes a decision rule ("if X → A, else B") with a default. Stakeholder input happens at plan review and closeout, not mid-flight.
5. **Own the synthesis.** Subagent output is input, not verdict — reconcile disagreements yourself and say what you rejected and why.
6. **Every executor change gets a reviewer that is not the executor.** A sandboxed worker cannot always reach the review route: it ends its report with "review: lead", and the launching lead runs the review outside the sandbox. That line is not permission for a quick glance when an independent reviewer is available. Risky changes — data, schema, security, production, spend — get both the independent reviewer and the lead. Teams with two independent model families may run two reviewers in parallel: if one is down (quota, auth, unreachable), mark it down for the session and proceed on the other; if all external reviewers are down, fall back to a fresh-context session of the lead model (never the implementer) and call it a **fresh-context same-model review**, not an independent review. For headless CLI reviewers, count a run only when its output contains a verdict — exit code 0 with empty output is a failed run, not an approval. A trivial task (a copy tweak, a one-line change) may skip review only through an explicit override the lead records and owns (discipline 8). A reviewer the stakeholder names wins. Evidence: a lead read "review: lead" as "my glance is enough", called a change ready for merge, and the independent review run afterwards found a real contradiction.
7. **Every fix round gets a fresh review before merge: blockers-only, and the lead is the judge.** A round that "fixed all blockers" is a claim, and the reviewer that found the first defects has already anchored on them. Evidence: three fix rounds that each "fixed all blockers" still carried new merge-unsafe defects — 4, then 3, then more — found only by a second review. The re-review checks the fixes of blocking findings against the same bar; it does not reopen the whole change. The reviewer reports and the lead decides what blocks: non-blocking findings never start a round, and a round 3 or later needs a written reason. With two parallel reviewers, a real blocker from either blocks, edge cases from either do not (do not wait for agreement), and round 2 goes only to the reviewer(s) that raised the blockers. Read the "Review rounds" section of [review-triage-validation](../review-triage-validation/SKILL.md) before each review and when each verdict comes back. Evidence: a strict reviewer plus a lead that fixed every finding ran six rounds on a small check, each round fixing a rarer edge case, while the stakeholder waited.
8. **Every PR gets a review by someone other than its author, and every brief names its reviewer.** "Normal gates" never implies a reviewer. A skip (`Review-override: skipped — <reason>`) or a lead self-review (`Review-override: self — <reason>`) is an explicit override that the lead records in the PR and owns. Before you claim "merged", check that the PR body has its review line. Evidence: four PRs merged with no review because their briefs said "normal gates"; the late review found a blocker.

## Red flags — stop if you catch yourself

- Endorsing a plan that never states **which entity gets worse** and its recovery path.
- Weakening or rewording a test to get a gate to pass.
- Listing project state from memory instead of the state file + git.
- Proposing expensive escalation for work steps 1–3 can handle.
- Doing "just one quick" multi-file edit inline in the main thread.
- Dispatching the next worker without reading the previous one's output.
- Dispatching a second build lane while the first is still running.
- Copying a model ID or effort level from memory instead of resolving it at run time.

## References

- Workflow: [02-workflow](../../docs/concepts/02-workflow.md) · Orchestration: [03-orchestration](../../docs/concepts/03-orchestration.md)
- Dispatch document: [dispatch template](../../templates/sprints/dispatch.md.template)
- Verification: [investigation-discipline](../investigation-discipline/SKILL.md), [closeout-evidence-auditor](../closeout-evidence-auditor/SKILL.md)

<!-- Adapting to other agents: see ADAPTING.md in the framework repo. Delegation targets map to whatever agent roster you run; the ladder and disciplines are model-agnostic. -->
