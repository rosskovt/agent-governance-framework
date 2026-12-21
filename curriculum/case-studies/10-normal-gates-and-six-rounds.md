# Case study 10: Normal gates, then six rounds

**Incident class:** A review rule with no owner in the brief, then a review rule with no judge — and a CI fix that broke a shared runner. · **Gate it birthed:** every PR names its reviewer and records a review line; the lead judges which findings block; no sparse checkout on a self-hosted runner — [review-triage-validation skill](../../skills/review-triage-validation/SKILL.md), [lead-agent-operating-mode skill](../../skills/lead-agent-operating-mode/SKILL.md), [PR review-line templates](../../templates/github/README.md)

## Timeline

Three events in two days. Each one came from the fix for the one before it.

- **First, no review** — Four pull requests of a redesign merged with no review. Their follow-up briefs said "normal gates". No brief named a reviewer, and the rule "every PR gets a review" lived only in the session context.
- **Then, the late review** — A review run afterwards found a blocker in one of the four: a notes filter dropped every sentence that held a power unit (kW, kWp, kWh). A later pull request fixed it. A review of another pull request found that the site accepted leads from cities that were meant to be hidden.
- **The ruling** — The project owner ruled that every pull request gets a review before merge, recorded in its body and checked by CI. The owner did not want trivial pull requests blocked, so an explicit override line, owned by the lead, became the way to skip.
- **Next, six rounds** — The fix pull request added a small check of the pull request body. The strict pinned reviewer read it six times. One finding was a real blocker: the workflow ran the pull request's own script on the self-hosted runner. The other findings were smaller, most of them in Markdown parsing (unclosed comments and fences, longer fences, fences inside quotes or lists, indented code), and the lead fixed each one. The written rule said "after a fix, get a fresh review" and never said who decides which findings block. Meanwhile the owner waited for a staging delivery.
- **Round 6** — Two Markdown edge cases were left. The lead judged them non-blocking for a good-faith check that catches a forgotten line. Round 7 was blockers-only, with the change's purpose and its out-of-scope in the prompt: APPROVE, no blockers, no notes.
- **Meanwhile, the runner** — The first version of the check used a non-cone sparse `actions/checkout` on the shared self-hosted runner. The sparse setting stayed in the runner's one checkout folder: 6340 of its 6341 files were marked skip-worktree. From 14:11 UTC every later job on that runner failed, the main branch included. The fix fetched the verifier from the base commit into `RUNNER_TEMP` with no checkout, added a guard test, and repaired the runner folder by hand. The CI history shows every check green again at 14:54 UTC, about 45 minutes after the first failure. A blockers-only review of the CI fix, with a security bar (no pull request code, no token leak, no change to the shared folder), returned APPROVE.

## What the plan said vs what reality did

**The briefs said:** "normal gates". No line named a reviewer, so no review ran, and four pull requests merged.

**The rule said:** "after a fix, get a fresh review". The lead read it as "fix every finding, then ask again". A strict reviewer always finds one more rare case, so the loop had no exit.

**The first check said:** a sparse checkout of one script, to keep the job small. That is safe on a fresh GitHub-hosted machine. On a self-hosted runner it changed the folder that every later job uses.

## Why the process missed it

1. **A brief that names no reviewer gets none.** "Normal gates" is a summary, not an owner. The rule lived in context, so nothing in the pull request showed that the review was missing.
2. **The rule had no judge.** It said when to ask for a review, not who decides which findings block. The reviewer reported, and the lead treated every report as a list of blockers.
3. **The bar was set by the reviewer, not by the change.** The reviewer prompt gave no purpose and no out-of-scope, so a check that catches a forgotten line was judged like an anti-fraud control.
4. **A self-hosted runner shares state between jobs.** The job that made the change passed. The break showed only in the later jobs on that runner, the main branch included.

## The gate that now exists

- **Every PR gets a review by someone other than its author, and every brief names its reviewer.** "Normal gates" never implies one.
- **The review is on the record.** The pull request body holds one line: `Reviewed-by: <reviewer> — APPROVE`, `Reviewed-by: <reviewer> — NON-BLOCKING — <reason>`, `Review-override: skipped — <reason>`, or `Review-override: self — <reason>`. An optional CI check fails a pull request with no line. A skip or a lead self-review is an explicit override that the lead owns.
- **The reviewer reports; the lead decides.** The reviewer prompt states the change's purpose and what is out of scope. A finding blocks only when it breaks the purpose with a realistic trigger, or hits security, data, money, or a user-visible break. Everything else is one line in the pull request.
- **Rounds are counted.** Round 1 is the review; round 2 is one blockers-only re-review. A round 3 or later needs a written reason. Non-blocking findings never start a round. When a round returns only edge cases, stop and record NON-BLOCKING.
- **No sparse checkout on a self-hosted runner.** Fetch the one file into `RUNNER_TEMP`, and add a guard test that fails on a sparse checkout in any job that is not on a GitHub-hosted runner.

The rules live in the "Review rounds" section of [review-triage-validation](../../skills/review-triage-validation/SKILL.md) and in disciplines 7 and 8 of [lead-agent-operating-mode](../../skills/lead-agent-operating-mode/SKILL.md). The line forms and the CI pattern are in [templates/github](../../templates/github/README.md).

## Exercise

Your lead sends a follow-up brief that ends with "normal gates", and your reviewer is strict by design.

1. Rewrite the last line of the brief so that it names the reviewer and the record the pull request must hold.
2. A round returns three findings: a crash on empty input, a rare Markdown case, and a wording note. Label each one blocking or non-blocking, and write the one line each non-blocking finding gets.
3. Round 2 approves the crash fix and lists one more rare case. Write the review line that closes the pull request.
4. Your CI has one job on a self-hosted runner that uses `sparse-checkout`. Name what breaks, when it breaks, and what replaces it.

Bonus: write the reviewer prompt's purpose and out-of-scope lines for a check that only catches a forgotten review line.
