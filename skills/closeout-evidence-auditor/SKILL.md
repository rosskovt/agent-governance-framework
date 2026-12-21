---
name: closeout-evidence-auditor
description: Use when a sprint or task is claimed "done" and a closeout is being written or reviewed — verifies TDD evidence against git reality (SHAs exist, are reachable, red precedes green), not against the report's format.
---

# Closeout Evidence Auditor

A closeout is a claim about work. This skill verifies the claim against git, because two real incidents proved that reports lie in both directions: executors bundled test+fix into single commits (unfalsifiable "TDD"), and a rebase turned every SHA in a passing closeout into a dead object while the format checker stayed green. Case studies: [03](../../curriculum/case-studies/03-bundled-commits-fake-tdd.md), [04](../../curriculum/case-studies/04-rebase-broke-the-evidence.md).

## Non-negotiable rules

1. **One row per planned task** in the TDD Evidence table: `Task | Red commit | Fix commit | Delta | First failing output`. A missing row rejects the closeout — no exceptions, no "trivial task" carve-outs.
2. **Red before green, red ≠ green.** The red commit contains only the test, with the failing output pasted in the commit body. The green commit contains only the implementation. Bundled commits are rejected: they prove nothing about whether the test ever failed.
3. **SHA truth, not SHA format.** For every cited commit, verify against the repo, not the table:
   - exists: `git cat-file -e <sha>`
   - reachable from the delivered branch: `git merge-base --is-ancestor <sha> HEAD`
   - ordering: `git merge-base --is-ancestor <red> <green>`
4. **Rebase kills evidence.** Any rebase after the table was written invalidates every SHA. Regenerate the table and re-run verification. A closeout citing unreachable commits is a false claim even if every row is formatted perfectly.
5. **First-failing-output must be meaningful.** A real assertion failure from the test run — not "test failed", not a placeholder. If you can't paste it, the red step didn't happen.
6. **Gate outputs, not gate claims.** The closeout quotes the tail of each Definition-of-Done gate run (tests, typecheck, lint, build). "All gates pass" without output is a claim, not evidence.
7. **Docs are not code for TDD.** Instruction files, skill markdown, and runbooks are documentation: no red/green pairing, and no phrase-lock tests that assert exact wording — they turn every docs edit into a broken test (in one case the doc was right and the test was the defect). TDD applies to scripts and product code; audit a docs change by whether its rule is still true, not by commit shape.

## Checklist (auditor pass)

- [ ] Every planned task has a table row (diff the plan's task list against the table)
- [ ] `verify-closeout.sh` run and passing ([script](../../scripts/verify-closeout.sh))
- [ ] Spot-check one red commit: `git show <sha> --stat` — test files only, failing output in body
- [ ] Spot-check one green commit: implementation only
- [ ] Review section present: `Author:` and `Reviewers: 0|1|2 — <names or reason>`, the same count as the plan, and no reviewer is the author
- [ ] Deviations-from-plan section present and real: `- <what changed> — <why>` per line, or `none` (`verify-closeout.sh` fails otherwise). Never "fix" a deviation by editing the plan after the fact
- [ ] Post-merge state file updated (see [tracker-steward](../tracker-steward/SKILL.md))
- [ ] Required CI jobs actually ran — status `completed` and conclusion `success`, not `skipped` and not missing from the check list ([case study 06](../../curriculum/case-studies/06-green-but-never-ran.md))

## Red flags

- "The table is complete and well-formatted." (Format is the thing that false-greens. Check git.)
- "The executor is reliable, skip the spot-check." (The bundled-commit incident came from a trusted executor.)
- "We rebased but the work is obviously in there." (Then regenerating the table is cheap. Do it.)
- Verifying by re-reading the closeout instead of running commands.

## References

- Enforcement counterpart: [verify-closeout.sh](../../scripts/verify-closeout.sh) — run it; don't re-implement it by eye.
- Templates: [closeout](../../templates/sprints/closeout.md.template), [dispatch](../../templates/sprints/dispatch.md.template)
- Concept doc: [evidence discipline](../../docs/concepts/05-evidence.md)

<!-- Adapting to other agents: see ADAPTING.md in the framework repo. The script is plain bash+git and works everywhere. -->
