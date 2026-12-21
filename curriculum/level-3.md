# Level 3 (Advanced) — Full governance (~2 hours)

**Premise:** multiple agents, real data, real blast radius. This level adds Claude Code hooks for selected tool events, the memory system that stops repeated corrections, and the orchestration contract.

## Install

From the main project checkout, set `FW` to the absolute path of the reviewed framework checkout. Install preceding levels first. Review the shell config and scripts before enabling them.

```bash
"$FW/scripts/install.sh" --level 3 --target .
# Stop on error. Set project commands and patterns in .claude/hooks.config before enabling.
python3 -I "$FW/scripts/manage-hooks.py" enable --advanced
```

| Piece | Purpose |
|---|---|
| `.claude/hooks.config` | Per-project hook configuration (install generates your BYPASS_SALT) |
| [pre-write-destructive-scan.sh](../hooks/pre-write-destructive-scan.sh) | Blocks destructive `Write` content without a one-line justification (not shell commands or `Edit`) |
| [session-start-inject-memory.sh](../hooks/session-start-inject-memory.sh) | Injects worst-violated rules as active discipline each session |
| [pre-read-env-rewrite.sh](../hooks/pre-read-env-rewrite.sh) | Blocks secret-file reads (Read, Grep, and shell commands such as `cat .env`) and points to the project's safe-use commands |
| [session-handoff-nudge.sh](../hooks/session-handoff-nudge.sh) | Off by default. With a positive `HANDOFF_TOKEN_THRESHOLD` (300000 on a 1M-context model, about 120000 on a 200k one, below the size at which Claude Code compacts), injects "finish the work unit, write a complete handoff" once per session when live context crosses it |
| [pre-compact-snapshot.sh](../hooks/pre-compact-snapshot.sh) | Before auto-compaction: writes a state snapshot and tells the summary to keep the handoff path, open task and user decisions. Always exits 0 |
| [post-compact-resume.sh](../hooks/post-compact-resume.sh) | After compaction: points the agent at the newest handoff and the snapshot, and tells it to continue alone |
| `autoCompactWindow` (optional, not in the snippet) | Your own auto-compaction ceiling, e.g. 600000 to compact later than Claude Code's 400k default on most 1M-context models. If you turn on the handoff nudge, keep `HANDOFF_TOKEN_THRESHOLD` well below it. Off by default: the two compaction hooks are passive and only act when a compaction happens (Claude Code's default, manual, idle or at the model limit). The key is read at session start only; compaction fires at the window minus a harness reserve; the agent cannot trigger it ([details](../hooks/COMPACTION.md)) |
| `docs/handoffs/TEMPLATE.md` | Handoff skeleton: what happened, decisions, trade-offs, open questions, files touched, pickup prompt |
| `.claude/rules/session-handoff.md` | The standing handoff rule; the Level 3 section adds its `@` line to your instruction file (add it by hand only to a file without the framework marker) |
| `memory/` + `MEMORY.md` | Typed memory system ([04-memory](../docs/concepts/04-memory.md)) |
| [check-memory-index.sh](../scripts/check-memory-index.sh) | Validates the hub: frontmatter, index lines both ways, the injection set, and (`--claude-symlink`) the private-path symlink. `--staged` reads the git index for pre-commit, and `--ci` skips the machine-local symlink check |
| [link-claude-memory.sh](../scripts/link-claude-memory.sh) | Points the private agent memory path at the in-repo hub; refuses a real directory without `--migrate` |
| [worktree-preflight.sh](../scripts/worktree-preflight.sh) | Copies the guardrails into a fresh git worktree, and fails when one is missing them |
| `instructions/level-3.md.template` | The Level 3 rules, added as a marked section in your instruction files (handoff line, project memory, instruction sync, worktree preflight, 4-skill table) |
| skills: [data-mutation-sentinel](../skills/data-mutation-sentinel/SKILL.md), [tracker-steward](../skills/tracker-steward/SKILL.md), [review-triage-validation](../skills/review-triage-validation/SKILL.md), [lead-agent-operating-mode](../skills/lead-agent-operating-mode/SKILL.md) | Judgment-side disciplines |

Then run every self-test in [hooks/README.md](../hooks/README.md) — a hook you haven't watched block something is a hook you're trusting on faith.

## Setup decisions to make now (write each as an ADR)

1. **Destructive patterns** — extend `DESTRUCTIVE_PATTERNS` with your critical tables/columns after reading your schema. Generic defaults catch generic disasters; yours are domain-shaped.
2. **Injection set** — pick ≤5 memory files for session-start injection, most-violated first. Empty at day 1; populate as feedback accumulates.
3. **Delegation + routing table** — fill the model-routing table in your instruction file per [03-orchestration](../docs/concepts/03-orchestration.md); record spend policy as an ADR.
4. **Stakeholder boundary** — write down what requires a human pause (irreversible, spend, scope) and grant autonomy for the rest. Gates before autonomy, in that order.
5. **Worktree guardrails** — list the gitignored paths an agent lane needs (hooks, hooks.config, settings) in `WORKTREE_COPY_PATHS`, and run `scripts/worktree-preflight.sh install <worktree-dir>` as a step of every worktree setup. A guard that is silently absent is worse than no guard.

## The rules that carry the weight

1. **Every executor change gets a reviewer that is not the executor.** "Review: lead" in an executor's report routes the review to the launching lead; it is not permission for a quick diff read. Risky changes — data, schema, security, deployment, spend — get both the independent reviewer and the lead. Teams with two independent model families may run two reviewers in parallel (one down → proceed on the other; all down → fresh-context same-model review, reported honestly as that; a headless CLI run counts only when its output holds a verdict). Every PR gets a review by someone other than its author, and every brief names its reviewer: "normal gates" never implies one. A skip or a lead self-review is an explicit override that the lead records in the PR and owns. Scars: [case study 07](case-studies/07-the-fix-round-nobody-reviewed.md), [case study 10](case-studies/10-normal-gates-and-six-rounds.md).
2. **Every fix round gets a fresh review before merge: blockers-only, and the lead is the judge.** "Fixed all blockers" describes the previous list, not the new diff. The reviewer reports and the lead decides which findings block; non-blocking findings never start a round, and a round 3 or later needs a written reason. With two parallel reviewers, a real blocker from either blocks, edge cases from either do not, and round 2 goes only to the reviewer(s) that raised the blockers. Scars: [case study 07](case-studies/07-the-fix-round-nobody-reviewed.md), [case study 10](case-studies/10-normal-gates-and-six-rounds.md).
3. **Worktrees isolate files, not RAM or disk.** Check free disk (about 10 GB) and memory before parallel lanes. Lanes run targeted tests only; the lead runs tests, lint, typecheck, and build one at a time, once per branch, before push or review — or leaves them to CI. Scar: [case study 08](case-studies/08-parallel-lanes-crashed-the-host.md).

## The loop that makes it stick

Level 3 is not a static install; it's the [applied-learning loop](../docs/concepts/04-memory.md): incident → feedback memory → injection → skill/hook → retire. Your `QUALITY_GATES.md` Section C (gate-to-incident map) is the scoreboard. A year in, every gate should trace to a scar — and gates without scars should face deletion review. To see whether a change to your instructions, skills, hooks or model helped or hurt, score it: [`scripts/trace-check.sh`](../scripts/trace-check.sh) counts how often agents follow a few rules in their real session logs, and [the task set](../evals/README.md) runs fixed small tasks before and after the change ([ADR-0016](../docs/decisions/0016-harness-evals.md)).

## Exercise

Simulate incident 01 end-to-end in a scratch project: write a plan that mass-NULLs a column "softly", and walk it through your own gates. Count how many independent layers would have to fail for it to ship: state simulation (plan), REVIEW-ONLY pass (workflow), sentinel skill (judgment), destructive-scan hook (enforcement), backup requirement (recovery). That defense-in-depth stack — plus [the verified backup](case-studies/02-the-50-dollar-backup-you-already-had.md) — is what "full governance" means.
