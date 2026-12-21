# ADR-0009: Reviewer count (0, 1 or 2) per plan and closeout

- **Status:** Accepted (2026-12-02)
- **Incident/need that motivated this:** plans and closeouts named a reviewer but never a count. A schema change and a typo fix could both read "reviewed", and a reader could not tell whether one reviewer ran, two ran, or none. The default leaned on prose, so small work could carry the same review as risky work, and nothing in the record showed which happened.

## Context

The review rules named who reviews and when a change is risky, but not how many reviewers a task carries. Three options:

- (a) Always two reviewers. Every docs edit and copy change pays for a second review, and a second reviewer with nothing to check rubber-stamps the first.
- (b) Free choice with no check. This is the state before this ADR: the count is absent from the plan and the closeout, so silence reads the same as one reviewer, two reviewers, or none.
- (c) A count of 0, 1 or 2, written in the plan and the closeout, and checked by the closeout verifier.

## Decision

Option (c).

1. Every plan and closeout states one `Reviewers: 0|1|2` line. With several tasks it is the highest count that one of them needs; a record per task was rejected as too much paperwork.
2. Default 1. Use 2 for data, schema, security, production or spend. Use 0 only for docs or trivial work, and write the reason in the line.
3. A reviewer is never the author. The executor's own check is not a review.
4. `templates/sprints/closeout.md.template` has a `## Review` section before `## Deviations from plan`, with `Author: {{EXECUTOR}}` and `Reviewers: {{N}} — {{NAMES_OR_REASON}}`. Its comment shows the three line forms.
5. `scripts/verify-closeout.sh` rejects:
   - a missing `## Review` section, a missing `Author:` or `Reviewers:` line, or an unfilled placeholder in either;
   - a count outside 0, 1 or 2;
   - `0` with no reason, or `TBD` anywhere in the two lines;
   - more than one `## Review` section, `Author:` line or `Reviewers:` line, or an empty name next to a `+`;
   - a name count that does not match the count, when names are split on ` + `;
   - two equal names, or a reviewer equal to the author (both compared trimmed and case-insensitive).
   - The separator may be `—`, `–` or ` - `. Lines inside HTML comments or code fences, or indented 4 or more spaces, never count.
6. `templates/github/` review lines are unchanged. This is the plan and closeout record, not the PR record.

## Test results (2026-12-02)

- `scripts/test-gates.sh`: 3 passing cases (0, 1 and 2 reviewers, one per separator) and 12 failing cases, at least one per rejection rule. `GATE TESTS PASSED`, bash 3.2.57 on macOS and bash 5.2.15 on Debian. Seventeen more cases (code fences, indented lines, comments, copied hint, duplicate records, dangling `+`, `TBD`) were added after review.
- `scripts/test-get.sh`, `scripts/test-levels.sh`, `scripts/verify-framework.sh`: pass. `shellcheck -S warning` on the four changed shell files: clean.
- Line reader against a CommonMark parser (markdown-it-py 4.3.0), 12,000 random `## Review` sections built from fences, list items, comments and indented lines, a one-time lead check that is not in the test scripts: 166 sections were accepted where the record is not visible text, and 320 were refused where it is. The version before the last review rounds: 501 and 1,436. The lines were chosen to be traps, so these are not rates for real closeouts.
- Not tested: a real plan or closeout written by a beginner.

## Consequences

- (+) A small docs edit can record `Reviewers: 0 — <reason>` instead of spending a reviewer, and the reason stays in the record.
- (+) Risky work names two reviewers, and the closeout verifier fails when the names and the count disagree.
- (−) Older closeouts without a `## Review` section now fail `verify-closeout.sh`. Add the section before re-running the verifier.
- (−) Names are free text, so the check proves the record is consistent and present. It does not prove the named person reviewed the code. It is an anti-forgetting check, not an anti-fraud check.
- (−) Known limit: the closeout check reads Markdown line by line and is not a full parser. It does not track list depth, so unusual nesting of fences, lists and comments can still be read wrongly, in both directions: a record that stands only in an example can count (example: a fence that opens at 3 spaces and "closes" at 4 outside a list). Keep examples out of the `## Review` section.
- Reopen when: the 0/1/2 split does not match real risk, a task needs more than two reviewers, or a reviewer identity becomes machine-checkable.
