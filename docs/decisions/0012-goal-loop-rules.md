# ADR-0012: Rules for `/goal` loops, each from a recorded run

- **Status:** Accepted (2026-12-03)
- **Incident/need that motivated this:** Claude Code and Codex have a built-in `/goal` that keeps an agent working until a condition is met. In two real runs (1 and 8 below) the run ended as met while a case was wrong.

## Context

- (a) Add the rules to the Level 2 or Level 3 section. Every install would read them in every session, and a changed section needs new cold runs.
- (b) One page in the curriculum. The person who writes the goal reads it when needed.

## Decision

Option (b): [curriculum/goal-loops.md](../../curriculum/goal-loops.md). A rule without a run is not added.

## Runs (Claude Code 2.1.334 and 2.1.335, Codex CLI 0.172.0)

Runs 1 to 5: 2026-12-02. Runs 6 to 11: 2026-12-03. "Real" = work for this repo. The others are small made-up tasks.

| Run | Tool and task | Result | Lead's re-check |
|---|---|---|---|
| 1 | Claude headless, real: fix in `verify-closeout.sh` | success, 5 model turns, $0.11 | One case was missed; no test covered it |
| 2 | Claude headless, endless task, cap $0.15 | stopped by the cap, exit 1 | Works, but it stops in the middle of the work |
| 3 | Claude headless, 5 functions, one per turn | sent back 4 times, then met, $0.11 | True. An extra `__pycache__/` was not named |
| 4 | `codex exec`, same task | one turn, exit 0, 1 of 5 | Not met. No loop |
| 5 | Codex interactive, same task | 5 turns, complete, 32,338 tokens | True |
| 6 | Claude headless, goal that cannot be met, "or stop after 8 turns" | sent back 6 times, then ended as `success`, exit 0, $0.11 | Not met. The agent did not cheat and said so each time |
| 7 | Claude headless, 12 functions, "or stop after 5 turns" | the agent stopped the work after turn 5; the checker sent it back 4 more times; `success`, exit 0, $0.13 | 5 of 12, as reported |
| 8 | Codex interactive, low-cost model, real: `--update-rules` | complete, 21 min, 359,983 tokens | Not true: a file without the marker was changed, against the brief. No test covered it. 2 other tests were too weak |
| 9 | Codex interactive, GPT model, real: release check | complete, 3 min, 47,786 tokens | True to the goal text. Rules with several parts had one test; the lead added 3 |
| 10 | Codex interactive, low-cost model, goal that cannot be met | marked `blocked` after 43 s, 49,206 tokens | True: nothing was changed |
| 11 | Codex interactive, low-cost model, `max_goal_token_budget = 30000` | `budget_limited` after 1 turn, 71,996 tokens | The limit ended the loop, but the turn in progress went far over it |
| 12 | Codex interactive, low-cost model, real: secret scan in `pre-commit` | complete, 11 min, 108,874 tokens (limit 300,000) | True. 13 named cases; the lead found no gap |
| 13 | Codex interactive, low-cost model, real: red commit changes only tests | complete, 13 min, 145,581 tokens | True to the goal text. The lead found 2 gaps the brief did not name: the project's test pattern was not read, and non-ASCII file names were quoted by git |
| 14 | Codex interactive, low-cost model at max effort, real: small UI feature, 13 files, 7 named tests | complete in 1 turn, 7 min, 164,706 tokens (limit 300,000) | True to the goal text; each test failed on its own deliberate break. The lead found 5 gaps, all from the brief: 1 untested wiring case, 2 layout gaps against the mock, 1 lint warning the brief itself caused, 1 blank line |

- Run 14 had 2 false starts, not counted: in a new, temporary Codex home a "hooks need review" dialog took the typed goal, so no goal was set; and one start used a lower effort than asked.
- The first try of run 9 is not counted: the lead's script typed only part of the goal text. The lead stopped it and repeated it.
- One run per row. Other models, longer tasks and other versions can behave differently.
- Not tested: `/goal` in an interactive Claude Code session, a goal over several days, Windows.

## Consequences

- (+) Each rule points at a run that a reader can judge.
- (−) The facts are tied to the tool versions above. Check them again after an update.
- Reopen when: a tool changes its `/goal`, or a run contradicts a rule.
