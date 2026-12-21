# 03 — Orchestration: which agent does what

One model leads; others work. The lead plans, decomposes, dispatches, and synthesizes — it does not execute multi-file work inline, and it does not rubber-stamp what workers return. Full contract: [lead-agent-operating-mode skill](../../skills/lead-agent-operating-mode/SKILL.md); this page explains the reasoning.

## Why a lead at all

Without an explicit orchestration contract, sessions oscillate between two failure modes: **thrashing** (the lead does everything inline, burns its context on mechanical edits, and plans degrade as the session ages) and **paralysis** (everything is delegated, including 30-second lookups, and coordination overhead dominates). The delegation table draws the line once so each session doesn't redraw it.

## Model routing

Route by task shape, not by habit:

| Task shape | Model tier | Rationale |
|---|---|---|
| Mechanical renames, formatting, copy edits, simple tests | Cheapest | Errors are cheap and visible |
| Scoped feature with a written spec | Mid | The spec carries the intelligence |
| Planning, review, architecture, closeout audit | Lead | Errors are expensive and invisible |
| Peer second opinion on high-stakes calls | Different vendor/lineage | Decorrelated failure modes |

Record your routing in an ADR — it's a spend policy, and spend policies get relitigated unless written down.

**The lead's own search budget is small and named.** A quick read-only lookup — does this file exist, where is the symbol, one fact — belongs to the **fast search tier**, and the dispatch names that tier explicitly: an unset model can fall back to an old default and quietly put search back on the expensive lead. The lead does at most three lookups in a row inline; the fourth becomes a search subagent that returns paths, line numbers, and a short answer. The fast tier finds; it does not review, diagnose, render verdicts, or edit. An audit of 153 sessions found zero explicit cheap-search dispatches and about 7,700 searches run by the expensive lead — the tier was available, and the dispatches never named it.

## The cheap execution lane

The default way to build is not a conversation with a strong model. It is a **spec and a report**:

1. The lead writes **one complete spec**: the exact files to touch, the acceptance checks and the commands that run them, and an explicit **do not commit**.
2. A **cheaper model** executes that spec in a **headless run** — no interactive back-and-forth, no scope questions — and writes a **final report file** (what changed, what it ran, what it could not do).
3. The lead reads the **report file and the diff, not the run log**, reruns the acceptance checks with its own commands, and commits with explicit paths.

Why this is the default rather than a preference: running several build agents in parallel on a strong model burned the entire session budget **twice** — the second time months after the "serialize long workers" rule above had been written down — with every lane half-done. A rule alone did not hold. Making the cheap lane the default did. The expensive model is for planning, review, and problems the spec cannot express; the executor's job is to satisfy a spec, and spec-following does not need the strongest model in the house.

Rules:

- **One build batch at a time.** Read-only exploration may run in parallel; writers do not.
- **The spec names the files, the acceptance commands, and "do not commit".** A spec that says "add validation" is a wish, not a spec.
- **The lead never trusts the report.** Rerun the checks against the actual tree — a report is a claim ([05-evidence](05-evidence.md)). Empty or vague report output is not a passing result.
- **The lead commits.** Executors in a headless run leave the work uncommitted; the lead reviews the diff and owns the commit with explicit paths.

## Review: the reviewer is not the executor

A change is reviewed by someone who did not make it. The executor's own "looks good" is a claim like any other.

- **"Review: lead" is a handoff, not a verdict.** A sandboxed worker often cannot reach the review route, so it ends its report with "review: lead" and the launching lead runs the review outside the sandbox. The lead may run that review when no independent reviewer is available — not as a substitute for one that is.
- **Risky changes get both.** Data, schema, security, production, and spend get the independent reviewer and the lead.
- **The count is explicit.** Every plan and closeout states `Reviewers: 0|1|2`. One is the default, two for data, schema, security, production or spend, and zero only for docs or trivial work with a written reason. The closeout verifier checks the count against the names and rejects a reviewer who is also the author.
- **Every PR gets a review by someone other than its author, and every brief names its reviewer.** "Normal gates" never implies one. Evidence: four PRs merged with no review because their briefs said "normal gates"; the late review found a blocker.
- **Trivial work may skip review**, but only through an explicit override that the lead records in the PR and owns: `Review-override: skipped — <reason>`, or `Review-override: self — <reason>` when the lead reviewed alone. Silence is not a skip. Line forms: [PR template Review section](../../templates/github/pull_request_template.md.template).
- **A reviewer the stakeholder names wins** over the default route.
- **Same model is not independent.** When the reviewer runs the same model as the author, say "fresh-context same-model review".
- **Optional: two cross-model reviewers in parallel.** Teams with two independent model families can run both reviewers on the same diff and record both on one line (`Reviewed-by: <reviewer-a> + <reviewer-b> — APPROVE`). If one reviewer is down (quota, session limit, auth failure, unreachable), mark it down for the session, say so, and proceed on the other — one completed review is enough to merge (extra critical-surface gates still apply). If all external reviewers are down, fall back to a fresh-context session of the lead model (never the implementer) and report it as fresh-context same-model review. When two reports come back, the lead judges both: a real blocker from either blocks; non-blocking edge cases from either do not — do not wait for the two reviewers to agree. A blockers-only round 2 goes only to the reviewer(s) that raised the blockers (or whichever is still up).
- **A headless review counts only when it prints a verdict.** Some headless CLIs auto-deny commands outside a read-only allowlist and exit 0 with empty output. Exit code alone proves nothing — check that the output contains an actual review verdict before recording a pass.
- **Every fix round gets a fresh review before merge: blockers-only, and the lead is the judge.** The reviewer reports; the lead decides which findings block. A finding blocks only when it breaks the change's purpose with a realistic trigger, or hits security, data, money, or a user-visible break. Non-blocking findings never start a round, and a round 3 or later needs a written reason. The rules live in the "Review rounds" section of [review-triage-validation](../../skills/review-triage-validation/SKILL.md). Evidence for the limit: six strict review rounds on a small check, each fixing a rarer edge case, while the stakeholder waited. Evidence for the fresh review: three fix rounds that each "fixed all blockers" still carried 4, then 3, then more new merge-unsafe defects that only a second review found. Separately, a lead read "review: lead" as "my glance is enough", called a change ready, and the independent review run afterwards found a real contradiction.

## Dispatch discipline

- **Agree the shape first.** At the first non-trivial request, ask the open ones of four questions once: who leads, who executes, which reviewers (0, 1 or 2) and who, and how the result is proved. Every plan and final report opens with the `Intake:` line; small requests skip the card.
- **Serialize long workers.** Content-generation and build agents run one at a time; review each output before dispatching the next. Parallel (2-3 max) only for short, bounded, independent tasks on fresh budget. Three parallel builders once burned an entire session limit with all of them half-done — the failure mode isn't just cost, it's *unreviewed partial work*.
- **Dispatches are self-contained.** A worker gets everything it needs in the dispatch document — no "see our earlier discussion". This is what makes executors swappable.
- **Workers don't commit** (in shared checkouts). The orchestrator reviews and commits with explicit paths — never `git add -A`, which sweeps concurrent agents' work into your commit.
- **The lead owns synthesis.** When two workers disagree, the lead reconciles and states what it rejected and why. Forwarding a worker's answer unread is abdication, not delegation.

## Lane resource limits

Worktrees share the host's RAM and disk. A separate checkout isolates files, not resources, so parallel lanes compete for the same machine.

- Before starting parallel lanes, check free disk space (aim for about 10 GB) and free memory.
- Parallel lanes run only their targeted tests. They do not run the full suite, lint, typecheck, or build at the same time.
- The lead runs the heavy gates one at a time, once per branch, before push or review — or leaves them to CI.

**Evidence.** Two worker lanes plus three reviews once ran with under 1 GB of free disk; the host hit a kernel watchdog panic and rebooted. The same day, lanes that skipped typecheck pushed type errors three times, each costing a full CI cycle. Full account: [case study 08](../../curriculum/case-studies/08-parallel-lanes-crashed-the-host.md).

## Hand off instead of grinding

A long session gets worse before it gets shorter: planning slows, earlier decisions fall out of working memory, and the agent grinds on because stopping feels like abandoning the task. The rule is the opposite. At a major milestone with work left, finish the current work unit, write a handoff, and recommend a fresh session — a fresh session with a good handoff beats a bloated one every time.

- An optional reminder, off by default: with a positive `HANDOFF_TOKEN_THRESHOLD`, [`session-handoff-nudge.sh`](../../hooks/session-handoff-nudge.sh) fires once per session when the transcript's live context crosses it.
- The standing rule (triggers, what to write, never overwrite) installs as `.claude/rules/session-handoff.md` from [session-handoff.md.template](../../templates/rules/session-handoff.md.template).
- The artifact: [handoff.md.template](../../templates/handoff.md.template) — what happened, decisions and rationale, trade-offs, open questions, files touched, and a self-contained pickup prompt.
- The behavioral bullet lives in [lead-agent-operating-mode](../../skills/lead-agent-operating-mode/SKILL.md); this section is the wiring, not a second copy.

## The escalation ladder

For decisions, not tasks. In order:

1. **Routine** → lead + delegation table. (~95% of everything.)
2. **Ambiguous tradeoff** → structured disagreement: two advocates argue opposite positions, a neutral judge synthesizes. Cheap, surfaces the real crux.
3. **High-stakes technical** → two peers on the same problem **in parallel, blind to each other** — showing one agent the other's answer anchors it and destroys the value of independence. Lead synthesizes.
4. **Irreversible / high-blast-radius with peers disagreeing** → stop and present to the stakeholder: both positions, a recommendation, and the cost of any paid escalation (a stronger model, an external expert). **Paid escalation is offered, never auto-launched.**

## The stakeholder boundary

The stakeholder decides: irreversible actions, new spend, scope changes. Everything else the agents decide and report post-hoc. This boundary must be explicit in the instruction file — the default failure is asking permission for everything (stalls) or for nothing (surprises). And the corollary: since the stakeholder is not a pre-merge gate, the automated gates ([QUALITY_GATES](../../templates/QUALITY_GATES.md.template)) must be live *before* autonomy is granted, not after the first incident.

<!-- Adapting to other agents: see ADAPTING.md in the framework repo. Map the table to your roster; the ladder and disciplines are model-agnostic. -->
