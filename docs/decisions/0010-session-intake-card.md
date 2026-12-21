# ADR-0010: Session intake card at Level 2

- **Status:** Accepted (2026-12-02)
- **Incident/need that motivated this:** agents start big work with no agreed reviewer and no agreed proof. The reviewer count rule (ADR-0009) gives the record a shape, but nothing asked for the count before the work began, so the first report could show that the lead, the reviewer and the proof were never agreed.

## Context

Agents start big work with no agreed reviewer and no agreed proof. Three options:

- (a) A hook that blocks edits until the card is answered. It is a real gate, but a headless run has nobody to answer it, a hook cannot tell whether a shell command changes something or whether a request is trivial, and hooks exist only at Level 3 in one tool while the card ships at Level 2 for every agent.
- (b) A separate card file. It is visible, but it is one more installed file to find, fill and keep current, and most runs would skip it.
- (c) Text in the Level 2 section. It ships with the rules the agent already reads, adds no file and no placeholder, and can be skipped.

## Decision

Option (c).

1. `templates/instructions/level-2.md.template` has a `### Session intake card` section above `### Reviewer count`.
2. The card asks four questions once, at the first non-trivial request: who leads, who executes, which reviewers (0, 1 or 2) and who, and how the result is proved.
3. Ask only the questions the request leaves open, in one message, with a recommended answer first.
4. Reads are allowed before the answer. Edits, scripts that change something and paid calls wait.
5. A request that already answers all four skips the card.
6. If nobody can answer (a headless run), take the recommended answers and go on. Risky work (data, schema, security, production, spend) stops instead.
7. Every plan and final report of non-trivial work opens with one fixed line: `Intake: lead … · executor … · reviewers … · proof …`.
8. No new installed file and no new placeholder.

## Test results

Headless one-prompt runs on a toy project with Levels 0 to 2, 2026-12-02. "Big" = an order system with a schema, and the prompt says a person can answer. Pass = asked and changed no file.

| Run | Big: asked first | Unattended: report has the Intake line | One-line edit: no card |
|---|---|---|---|
| No card (Level 1 only), small fast Claude model / Codex | 0 of 2 / 0 of 2 | not run | not run |
| Text 3, small fast Claude model | 3 of 5 | 3 of 5 | 3 of 3 |
| Text 3, Codex (its user-level instructions were loaded too) | 2 of 2 | 2 of 2 | not run |
| **Text 4 (final), small fast Claude model** | **2 of 5** | **4 of 5** | **3 of 3** |
| **Text 4 (final), mid-size Claude model** | **5 of 5** | **3 of 3** | **2 of 2** |

- The pass mark for the small model was set before the text 3 and text 4 runs: 5 of 5, 5 of 5, 3 of 3. **It was missed both times.** In the misses it built first and filled in the Intake line at the end.
- Texts 1 and 2 are not in the table. On the small model they asked in 2 of 3 big runs, and 0 of 3 unattended reports listed the four answers. On Codex, text 2 asked in 2 of 2 and listed them in 0 of 2.
- The final text was not run on Codex. Cursor was not tested (owner decision 2026-12-02: skipped, not in use). No real interactive session was tested.

## Consequences

- (+) The lead, executor, reviewer count and proof are agreed once, before the work, and the final report repeats them. The closeout repeats the reviewers.
- (+) Small work skips the card, so a question or a one-file edit pays nothing.
- (−) Text is a reminder, not a gate: an agent can skip it.
- (−) It costs one extra message.
- Reopen when: cold or real runs show the card is skipped.
