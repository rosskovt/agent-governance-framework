# Optional: PR review and governance checks

Every PR gets a review by someone other than its author. The review-line files put that review on the record and let CI check that the record is there. The governance-check workflow runs the memory hub and instruction-file check. All of these are optional, and no install level copies them. Copy them by hand when you want the checks.

| File | Copy to | What it does |
|------|---------|--------------|
| [pull_request_template.md.template](pull_request_template.md.template) | a `## Review` section in `.github/pull_request_template.md` | Shows the four line forms inside a comment, so the examples never count. |
| [pr-review-line.yml.template](pr-review-line.yml.template) | `.github/workflows/pr-review-line.yml` | Runs on every PR body edit or push and fetches the verifier from the base commit. |
| [check-pr-review-line.sh.template](check-pr-review-line.sh.template) | `scripts/check-pr-review-line.sh` | Fails the PR when the body holds no valid review line. |
| [governance-checks.yml.template](governance-checks.yml.template) | `.github/workflows/governance-checks.yml` | Runs on PRs and pushes to main: `scripts/check-memory-index.sh --ci --instruction-sync`, or a skip notice when the script is not installed. |

## The four line forms

- `Reviewed-by: <reviewer> — APPROVE`: the latest review round approved. With two parallel reviewers, record both on one line: `Reviewed-by: <reviewer-a> + <reviewer-b> — APPROVE` (name only the one that ran if the other was down).
- `Reviewed-by: <reviewer> — NON-BLOCKING — <reason>`: the reviewer ran, and the lead judged every open finding non-blocking. This is the normal way to stop review rounds.
- `Review-override: skipped — <reason>`: the lead (or the stakeholder) skips review on a trivial PR. The lead owns that decision.
- `Review-override: self — <reason>`: the lead reviewed alone; no other reviewer ran. The lead owns that decision.

`<reviewer>` names who reviewed: the resolved reviewer model and its effort, or a person. Which findings block and when rounds stop is in the "Review rounds" section of [review-triage-validation](../../skills/review-triage-validation/SKILL.md).

## Limits

- The check catches a forgotten review. It is not an anti-fraud control: anyone who can edit the PR body can write the line. Do not ask a reviewer to make it one.
- The workflow keeps the verifier out of the PR's reach, but the workflow file itself still runs from the PR's merge commit. Review changes to it like any other code change.
- The first PR that adds the verifier skips with a notice: the base branch does not have the file yet.

## Self-hosted runners

Never use `actions/checkout` with `sparse-checkout` in a job on a self-hosted runner. The runner keeps one checkout folder for every job. A sparse checkout writes its setting into that folder's `.git/config`, a later `actions/checkout` does not undo it, and every later job on the runner sees an almost empty tree. Fetch the one file you need into `RUNNER_TEMP` instead, as the workflow template does. To catch a regression, add a test that fails when a job whose `runs-on` is not a GitHub-hosted label has a checkout step with `sparse-checkout`. Scar: [case study 10](../../curriculum/case-studies/10-normal-gates-and-six-rounds.md).
