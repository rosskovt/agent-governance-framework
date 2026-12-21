# Level 2 (Intermediate) — Evidence (~1 hour)

**Premise:** you've seen a "done" you couldn't verify. This level makes claims falsifiable and adds the first machine enforcement — with local hooks that you can test.

## Install

From the main project checkout, set `FW` to the absolute path of the reviewed framework checkout. Install preceding levels first. Review the shell config and scripts before enabling them.

```bash
"$FW/scripts/install.sh" --level 2 --target .
# Stop on error. Set project commands and patterns in .claude/hooks.config before enabling.
python3 -I "$FW/scripts/manage-hooks.py" enable
```

| Piece | Purpose |
|---|---|
| `scripts/verify-closeout.sh` | Verifies TDD evidence against git reality (exists / reachable / ordered / the red commit changes only test files) |
| `.githooks/pre-commit` | Secret scan of every commit (gitleaks, if installed), then a typecheck + lint gate on staged source files (configure commands in hooks.config, or edit inline at this level) |
| `.githooks/pre-push` | Push-time TDD commit-order gate: rejects bundled test+fix commits and source commits whose failing test never landed (the early catch; the closeout verifier stays the final proof) |
| `instructions/level-2.md.template` | The Level 2 rules, added as a marked section in your instruction files (RED/GREEN commits, closeout verifier, 3-skill table) |
| skills: [closeout-evidence-auditor](../skills/closeout-evidence-auditor/SKILL.md), [investigation-discipline](../skills/investigation-discipline/SKILL.md), [inventory-first](../skills/inventory-first/SKILL.md) | Judgment-side of the evidence discipline |

Read [05-evidence](../docs/concepts/05-evidence.md) — the manual for this level.

## The rules

1. **Red/green commits per task.** RED = test only, failing output in the commit body; GREEN = implementation only. Bundled = rejected. The `pre-push` hook catches this at push time; the closeout verifier remains the final proof. Scar: [case study 03](case-studies/03-bundled-commits-fake-tdd.md).
2. **Closeouts carry a TDD Evidence table** — one row per planned task — and `verify-closeout.sh <closeout.md>` must exit 0. It checks git, not formatting. Scar: [case study 04](case-studies/04-rebase-broke-the-evidence.md).
3. **Rebase = regenerate evidence.** History rewrites kill every cited SHA; the verifier will catch it, but the habit saves the round-trip.
4. **Claims quote their check.** "Deployed" ships with `git merge-base --is-ancestor <sha> <deployed>` output + a behavioral probe. Grep is not verification. Scar: [case study 05](case-studies/05-grep-is-not-verification.md).
5. **Never weaken the instrument.** Failing gate = evidence. Gate changes are their own reviewed commit with rationale, never bundled with the change they'd otherwise block.
6. **A fix names the failure class, not the sample.** Adding the next known bad case closes that case and leaves the class open. Every fix plan carries a 3-line pre-mortem — "after this ships, what fails next and why?" — and either covers the whole class or names the risk left open. Scar: [case study 09](case-studies/09-fixed-the-shapes-not-the-class.md).
7. **Review is sized and recorded.** Every plan and closeout says `Reviewers: 0|1|2` — 1 by default, 2 for data, schema, security, production or spend, and 0 only for docs or trivial work with a written reason. A reviewer is never the author, and `verify-closeout.sh` checks the count against the names.
8. **Session intake is one card.** At the first non-trivial request, ask four questions once — who leads, who executes, which reviewers (0, 1 or 2) and who, and how the result is proved. Every plan and every final report opens with the `Intake:` line.

## Exercise

In a scratch repo: make a red commit, a green commit, a closeout table; run the verifier (exit 0). Now `git commit --amend` the green commit and re-run. Watch it fail — that failure is the entire point of this level. A format checker would still be smiling.

## Graduate to [Level 3](level-3.md) when

- You're orchestrating multiple agents, or you've had a data-loss near-miss (a destructive change that shipped, or almost did). Mass mutation on the docket *today*? Jump ahead now: [data-mutation-sentinel](../skills/data-mutation-sentinel/SKILL.md) + [destructive-scan hook](../hooks/pre-write-destructive-scan.sh).
