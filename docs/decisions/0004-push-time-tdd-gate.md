# ADR-0004: Reject TDD violations at push time, not only at closeout

- **Status:** Accepted (2026-10-06)
- **Incident/need that motivated this:** TDD violations are caught by the closeout verifier (ADR-0002), but only when someone writes the closeout — after the work is merged or pushed. Both TDD incidents (bundled test+fix commits with no proof a test ever failed; a rebase that killed every cited SHA) surfaced at review time, when the cheap fix, one more commit in the right order, required rewriting history that had already been shared.

## Context

The commit-order rule lives in the dispatch template and is checked by `verify-closeout.sh` at closeout, at the far end of the pipeline. A violation found there costs a history rewrite or a rejected sprint; the same violation found at push time costs one extra commit. Options: (a) keep closeout-only enforcement, (b) a `commit-msg` hook that inspects one message at a time, (c) a `pre-push` hook with the whole pushed range in view.

## Decision

Ship a git `pre-push` hook (`hooks/pre-push`) driven by `TDD_TEST_PATTERN`, `TDD_SOURCE_PATTERN`, and `TDD_REQUIRE_TASK`. It classifies each pushed commit's changed files and fails when a commit bundles test and source files, or when a source commit carrying a `Task: <id>` trailer has no earlier test-only commit with the same trailer. Bundling is allowed only with an explicit `[no-tdd: <reason>]` in the message. Missing config fails open, like every other hook.

## Consequences

- (+) Bundled commits are caught before they reach shared history, while the fix is still one commit.
- (+) The escape hatch produces an auditable reason string in the commit message rather than a silent bypass flag.
- (+) A commit-msg hook could only see one message at a time; the range view is what makes "did the failing test land first?" answerable.
- (+) The closeout verifier keeps its job as the final proof: pre-push checks pairing and order, not whether the test asserted the right thing or whether the evidence survives a later rebase.
- (−) A local hook is advisory to anyone who pushes with `--no-verify`; it raises the cost of a violation, it does not make one impossible. CI-side enforcement stays the project's choice.
- (−) Source commits without a `Task:` trailer only warn until `TDD_REQUIRE_TASK=1`, so a project that never adopts trailers gets pairing warnings, not rejections.
