# 05 — Evidence: claims must be verifiable

Cross-cutting discipline: an agent's statement about work ("done", "deployed", "fixed", "tested") is a *claim*, and claims require evidence that someone else — or a script — can re-run. Three of the five founding incidents were evidence failures.

## The hierarchy of evidence

From strongest to worthless:

1. **A re-runnable check, quoted.** `git merge-base --is-ancestor abc123 HEAD; echo $?` → `0`. Anyone can re-run it; it checks the system of record.
2. **A behavioral observation.** The feature exercised and the changed behavior observed (screenshot, response body, log line).
3. **An artifact that asserts the claim.** A closeout table, a checklist, a report. Only as good as what *verifies the artifact* — see false greens below.
4. **A proxy marker.** A string grep, a filename match, a file's existence. Proxies drift from what they once indicated ([case study 05](../../curriculum/case-studies/05-grep-is-not-verification.md)): renamed files match stale bundles, non-unique strings match unrelated code. Two agreeing proxies are not corroboration — they share the same failure mode.
5. **Memory.** "I remember shipping that." Sessions compact; memory of work is not evidence of work.

Rule: **claims ship with level 1 or 2 evidence, quoted in the claim.** "Deployed" without the ancestry check is not a status update; it's a guess with confidence.

## Highest reachable proof

"Done" needs proof at the highest level the environment allows, in this order:

1. **The live surface.** The changed route or admin page, opened in a browser — local first, then staging.
2. **A data query.** A read against the staging database, analytics, or another system of record, with the result shown.
3. **The deployed commit.** `git merge-base --is-ancestor <commit> <target-sha>` plus a behavior marker observed on the target.
4. **A real run.** The command executed for real, not a dry run, with its output quoted.

Tests, typecheck, and build are required gates; they are not proof when any of the above is reachable. Show the proof with the claim: a screenshot, a query and its result, a command and its output.

**Plan the proof at intake.** Decide how each task will be proven when the plan is written, and ask for what that needs then — a staging database tunnel, a signed-in browser, a test account. Access requested at the end turns finished work into waiting work. Agents never type passwords into staging or production: ask the stakeholder to sign in, or use a provided test account.

**When proof is not possible**, name what was not verified, why, and the exact steps that would verify it. The stakeholder may waive verification — the waiver changes who carries the risk, not the report: still list the steps.

## False greens: the most dangerous failure

A false green is a verifier that passes while the claim it protects is dead. The canonical incident ([case study 04](../../curriculum/case-studies/04-rebase-broke-the-evidence.md)): a closeout checker validated the TDD table's *format* — columns present, SHAs shaped like SHAs — and kept passing after a rebase turned every cited commit into an unreachable object.

The general rule: **verify the claim's truth, not the artifact's shape.** For commit evidence, that means git itself:

```bash
git cat-file -e <sha>^{commit}            # the commit exists
git merge-base --is-ancestor <sha> HEAD   # and is reachable from what you shipped
git merge-base --is-ancestor <red> <green> # and the order supports the story
```

[`verify-closeout.sh`](../../scripts/verify-closeout.sh) runs exactly these. Corollary: **any rebase invalidates all previously cited SHAs** — regenerate evidence after history rewrites; don't argue that "the work is obviously in there".

## Absence of red is not green

A green check is evidence only if the check ran ([case study 06](../../curriculum/case-studies/06-green-but-never-ran.md)). Two shapes of the same failure:

- **Skipped reads as passed.** A pull request opened as a draft, with the heavy jobs configured to skip drafts, produced a check list full of "skipped" entries and a watch command that exited 0. The test job had not executed; "CI green" was a statement about the absence of red.
- **No events, no checks.** A branch that conflicted with main received no pull-request events from the CI platform, so no checks were created at all. "No failing checks" was recorded as passing.

Rule: before claiming CI passed, confirm each required job actually **ran** — status `completed` and conclusion `success`, not `skipped`, not missing. Rebase conflicting branches first; mark the PR ready, then confirm the jobs started. A watch command's exit code proves the wait ended, nothing more.

**Classifiers fail toward running.** A change classifier that gates an expensive check must evaluate the must-run types — stylesheets, tool configs, unknown types — before any exclusion rule; an exclusion list that runs first turns a real change into a skipped check.

## Red/green: making TDD falsifiable

TDD-as-instruction produces TDD-shaped commits, not TDD ([case study 03](../../curriculum/case-studies/03-bundled-commits-fake-tdd.md)). A test and its fix in one commit is unfalsifiable — nothing shows the test ever failed. The evidence format that fixes this:

- **RED commit**: the test alone, with its failing output pasted into the commit body. The output must be a real assertion failure, not "test failed".
- **GREEN commit**: the implementation alone.
- Closeout table row per task; the auditor spot-checks `git show <red> --stat` (test files only?) and the ordering.

The point isn't ritual: red-with-output proves the test *can* fail, which is the entire information content of a test.

**Docs are not code for TDD.** The red/green pairing and the closeout table apply to scripts and product code. Instruction files, skill markdown, and runbooks are documentation: review them by reading them, and never write phrase-lock tests that assert exact wording — they turn every documentation edit into a broken test. A project that did hit exactly that: the doc was right and the test was the defect, and repairing the test cost more than the doc. A docs change is judged by whether the rule is still true, not by whether a test still matches the sentence.

## Verification-first investigation

For "is X live?", "why is Y broken?", "did Z work?" — the evidence discipline inverts the workflow: gather level 1-2 evidence *before* forming the answer ([investigation-discipline skill](../../skills/investigation-discipline/SKILL.md)). Query the systems of record in parallel (database, logs, analytics, git), cross-check two independent sources, and let the answer fall out of the evidence. An investigation that starts from a hypothesis and greps for confirmation finds it — that's case study 05 again.

## Never weaken the instrument

A failing gate is evidence about the code; editing the gate converts evidence into silence. Concretely: never loosen an assertion to pass a regression, never regenerate golden fixtures to absorb an unexplained diff, never widen a threshold because "it's flaky" without a filed investigation. Gate changes are legitimate — as their own reviewed change, with rationale, never bundled into the change they'd otherwise fail.

<!-- Adapting to other agents: see ADAPTING.md in the framework repo. Everything here is git + process — fully portable. -->
