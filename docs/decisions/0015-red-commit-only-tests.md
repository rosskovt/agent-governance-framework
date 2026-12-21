# ADR-0015: A red commit must change only test files

- **Status:** Accepted (2026-12-04)
- **Incident/need that motivated this:** `verify-closeout.sh` checked that the red and green commits exist, are reachable and are in order. A red commit that also changed the source passed, so the table could show TDD that did not happen. A live project that runs a larger copy of these rules added this check and then needed two fixes: a configurable test pattern, and a row form for work that shipped before its test.

## Decision

For each normal row, the red commit fails when it is a merge commit, changes no files, or changes a file that does not match the test pattern (up to 5 names are listed).

- Pattern order: `CLOSEOUT_TEST_PATTERN`, then `TDD_TEST_PATTERN` from the project's `.claude/hooks.config` (so the push gate and the closeout check agree), then a default that covers `test/`, `tests/`, `__tests__/`, `spec/`, `*.test.*`, `*.spec.*`, `*_test.*` and `test_*`.
- A row whose red cell is `verification-adjustment impl=<sha>` records work that shipped before its test: impl must be an ancestor of green, green must change only test files, and the output says it is not TDD evidence. Nobody has to invent a failing run.
- Paths are read with `core.quotePath=false`, so a non-ASCII test file name is still a test file.

Built by a low-cost lane in a Codex `/goal` loop (ADR-0012 run 13); the lead's re-check added the `hooks.config` pattern and the non-ASCII fix. `scripts/test-closeout-red.sh` has 17 cases, red first.

## Consequences

- Plus: the TDD table can no longer claim a test-first change that was bundled.
- Minus: a project whose tests live elsewhere must set the pattern, or its closeouts fail.
- Minus: an old closeout with a mixed red commit now fails when it is checked again.
