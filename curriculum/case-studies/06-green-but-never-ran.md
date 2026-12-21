# Case study 06: The green check that never ran

**Incident class:** A pass read off a check list where nothing ran — skipped and missing checks both reported as success. · **Gate it birthed:** required-job-ran confirmation before any "CI green" claim — [closeout-evidence-auditor skill](../../skills/closeout-evidence-auditor/SKILL.md), [evidence concept doc](../../docs/concepts/05-evidence.md)

## Timeline

Two separate traps, found weeks apart. Both come from reading an empty or skipped check list as a pass.

- **Trap one: a conflicting pull request** — A pull request conflicts with the main branch. The CI system creates zero workflow runs for it, so its check list is **empty**. An empty list can be misread as "nothing failed".
- **Weeks later, trap two: a draft pull request** — The project's heavy CI jobs are configured to skip draft pull requests, by design. On a draft, the CI watch command has nothing to wait on and exits 0, so a skipped run looks like a pass.
- **A variant** — Pushing and marking a pull request ready in one step can leave the heavy jobs skipped on a pull request that is no longer a draft.

## What the plan said vs what reality did

**The risk:** push, watch CI, treat exit 0 as a pass.

**Reality did:** In both traps a clean-looking check list said nothing about the work. On the draft, the heavy jobs were skipped and never executed; on the conflicting pull request, no checks existed to be green or red. The watch command's exit code answers one question — "did the wait end?" — and the empty result of that wait can be read as the result of a test run. Nothing distinguished "the tests passed" from "the tests were not configured to run here" or "no event ever woke them up".

## Why the process missed it

1. **Absence of red can be read as presence of green.** The check list is a set of claims *about jobs*. When the jobs are skipped or absent, the set makes no claim about the code at all — and an empty set is the emptiest claim of all. Silence can be read as consent.
2. **"Skipped" and "passed" render almost identically.** Both are non-failures on the same list, in the same neutral styling. A human scanning for red finds none and moves on; the list's appearance is a property of the entries, not a verdict about the change. Anyone who has not personally watched a required job flip to skipped will not know the two are different states.
3. **The trigger model is easy to miss.** Skipping drafts and delivering no events for a conflicted branch are both *trigger* problems: the job did not fail, it never started. A workflow that asks "did the check list show red?" asks — a question that cannot detect a trigger problem, because a job that never started can never be red.
4. **A watch command that exits 0 can feel like a passing gate.** Exit 0 is the shape of success the whole session is trained on. A claim whose evidence is a process exit code was never evidence about the code.

## The gate that now exists

Before any "CI green" claim, confirm the jobs themselves, not the list's color:

- **Per required job: status `completed` and conclusion `success`.** `skipped` is not a pass. A required job missing from the list is not a pass either — it never ran.
- **Rebase conflicting branches first.** A branch that cannot merge may receive no CI events at all; an empty check list means "nothing ran", never "nothing failed".
- **Mark ready, then confirm the jobs started.** Do not bundle the readiness change with a push and assume the events fired.
- **A watch command's exit code proves the wait ended.** Quote the job conclusion in the claim ([05-evidence](../../docs/concepts/05-evidence.md)); an exit code alone is a proxy, and proxies drift.

## Exercise

Your pipeline runs a smoke test only on pushes to the main branch, and artifact promotion is triggered by a tag. The promotion gate requires "smoke test passed for this artifact".

1. Describe two sequences in which every status a human can see is green while the smoke test never ran against the artifact that gets promoted.
2. For each, name the query that proves the job ran *for this build* (not merely that some run exists somewhere).
3. Your platform renders "skipped" as a neutral gray check. What is the smallest change to the required-checks configuration that turns it into a hard failure?
