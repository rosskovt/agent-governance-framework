# `/goal` loops

Claude Code and Codex have a built-in `/goal`: the agent keeps working until a condition is met. Useful from Level 2 on, when a command can prove the result. The run numbers point at the table in [ADR-0012](../docs/decisions/0012-goal-loop-rules.md).

**"Met" is a claim, not proof.** Claude Code's checker is a second small model that reads only the chat. In our Codex run 5 the working model judged itself.

## Rules

1. **Each sentence in the goal has its own check.** A sentence without a check can be false while the run ends as met (runs 1 and 8).
2. **Ask for one test per case, not one per rule.** A rule with three parts got one test (run 9).
3. **Re-check the result yourself.** Run the command again, then break the code on purpose: a test that still passes is too weak (run 8). Also look for cases the brief did not name (runs 13 and 14).
4. **Never read exit 0 or `success` as "goal met".** It came with an unmet goal in runs 4, 6 and 7. Read the last check output.
5. **Set a hard limit outside the goal text.** Claude headless: `--max-budget-usd` (run 2). Codex: `max_goal_token_budget` under `[goals]` in `config.toml`, but it is soft: 71,996 tokens with a limit of 30,000 (run 11).
6. **"Or stop after N turns" is a request, not a limit.** The agent kept it, the checker still sent it back 4 times (run 7).
7. **Work in a worktree or a throwaway copy.** A run that hits a limit leaves half-done files (run 2).
8. **Prove "only these files changed" with `git status --short`.** `git diff --stat` does not show new files (runs 3 and 5).
9. **In Codex use the interactive `/goal`.** `codex exec "/goal ..."` did one turn and stopped (run 4).
10. **Check that the goal is set before you leave the run.** In a new Codex home a start dialog took the typed goal, and no goal was set (run 14). The status line shows the goal when it is set.
11. **"Met" covers only what a command checks.** A part of the brief with no check (layout against a mock, the wiring between two parts) was wrong in a met run (run 14). Add a test for it, or check it yourself.

## Goal template

```text
<end state>. Done means all of this is shown in this chat:
(1) <command> prints <exact result>, with one named test for each case in <brief file>;
(2) <the other test commands> exit 0;
(3) git status --short lists only <files>.
Do not commit. Stop after <N> turns if it is not done, and say what is missing.
```

## Before you accept the result

- Run each check from the goal again in your own shell.
- Compare the diff with the brief, line by line. Look for a case that has no test.
- Send it to a reviewer. The `/goal` checker is not a reviewer.
