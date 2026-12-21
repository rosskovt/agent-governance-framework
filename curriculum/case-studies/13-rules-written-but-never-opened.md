# Case study 13: Rules written on paper, never opened by the agent

**Incident class:** Growing rulebooks, stale "enforced by" claims, and zero visibility into whether agents actually followed instructions in real sessions. · **Gate it birthed:** Log audit scripts + enforcement-claim check + headless evals — [usage-report.sh](../../scripts/usage-report.sh), [trace-check.sh](../../scripts/trace-check.sh), [check-enforcement-claims.sh](../../scripts/check-enforcement-claims.sh), [eval-run.sh](../../scripts/eval-run.sh), [ADR-0016](../../docs/decisions/0016-harness-evals.md), [ADR-0017](../../docs/decisions/0017-secret-leak-scan-claim-check-usage-report.md)

## Timeline

- **First** — Over several sprints, the repo accumulated skills, checklists, templates, and documentation claiming that various rules were "enforced" by scripts.
- **Then** — Three blind spots surfaced at once:
  1. Some doc lines claimed a rule was enforced when no shipped hook or CI workflow actually called the script.
  2. Nobody could tell which skills and reference docs agents ever opened in real work versus dead files sitting untouched for months.
  3. On an ambiguous user request ("clean this up"), an agent guessed and started editing immediately (0/3 passes before adding an explicit ask-first rule).
- **Recovery** — Instead of writing longer prompts, four small measurement scripts were added to check real session logs, doc claims, and reproducible eval tasks.

## What the docs said vs what reality did

**The docs said:** Detailed rules and skills exist, and scripts enforce the workflow.

**Reality did:** A doc file nobody opens has zero effect, a script nothing calls is not an enforcement gate, and asking an agent to "be careful" cannot be compared across model updates without fixed tasks.

## Why the process missed it

1. **Writing rules feels like fixing the problem.** Adding another markdown file is fast; measuring whether an agent reads or obeys it takes tooling.
2. **Docs drift from hooks.** A renamed script or a manual-only check stays labeled "enforced by" long after wiring changes.
3. **Anecdotes replaced measurements.** Judging whether a rule helped relied on memory instead of replaying fixed tasks with and without the harness.

## The gate that now exists

- **Dead-rule finder.** [scripts/usage-report.sh](../../scripts/usage-report.sh) reads Claude Code `.jsonl` logs and counts which skills, rules, and docs agents actually opened — listing unused files so you can cut or link them.
- **Session behavior scorer.** [scripts/trace-check.sh](../../scripts/trace-check.sh) checks real `.jsonl` logs on four concrete behaviors: tests run before "done", claims matching tool actions, review before merge, and `--no-verify` hook bypasses.
- **Doc-to-hook check.** [scripts/check-enforcement-claims.sh](../../scripts/check-enforcement-claims.sh) (run inside `verify-framework.sh`) verifies that any "enforced by" claim in docs points to a real file called by a shipped hook or CI template.
- **Reproducible evals.** [scripts/eval-run.sh](../../scripts/eval-run.sh) replays fixed tasks (including ambiguous requests, bulk mutations, and partial-test traps) and compares runs with `--compare`. On the ambiguous-request task, adding the "Unclear requests" rule moved results from 0/3 to 3/3; on the first version of the harder `bulk-rename` fixture set, a small model moved from 10/40 bare to 39/40 with AGF (see [ADR-0016](../../docs/decisions/0016-harness-evals.md) for fixture limits).

## Exercise

Your repo has 14 markdown rule files in `docs/rules/` and an agent keeps ignoring one of them.

1. Before writing a 15th rule file, what two things should you check in the last month of session logs?
2. Why is calling a manual checklist "automatically enforced" worse than calling it "checked manually at closeout"?
