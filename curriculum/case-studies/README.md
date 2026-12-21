# Case studies

Real incidents, anonymized. Each one cost something — data, money, trust, or a day of unwinding a false claim — and each one produced a gate that now exists in this framework. Read them in order; later incidents exploit the blind spots of the gates born from earlier ones.

**A note on accuracy.** Each case is a real incident from the source project. Details are simplified and names are removed. The numbers and dates that remain come from the project's records.

Most of the early incidents happened while working with earlier model generations, which also tended to add unneeded complexity. Newer models make fewer of these mistakes. The gates stay because they are cheap.

| # | Case study | Lesson |
|---|------------|--------|
| 01 | [Mass NULL under a friendly name](01-mass-null-under-a-friendly-name.md) | A plan can define destruction as success — simulate the after-state and guard mass mutations before dispatch. |
| 02 | [The $50 backup you already had](02-the-50-dollar-backup-you-already-had.md) | Inventory existing assets before proposing net-new recovery work — the fix often already exists. |
| 03 | [Bundled commits, fake TDD](03-bundled-commits-fake-tdd.md) | Evidence that cannot distinguish compliance from theater is not evidence — enforce per-task commit order. |
| 04 | [The rebase that broke the evidence](04-rebase-broke-the-evidence.md) | Checking a document's shape is lint, not verification — interrogate git, not the markdown that cites it. |
| 05 | [Grep is not verification](05-grep-is-not-verification.md) | String and filename matches are proxies that drift — claims of "deployed/fixed" require git ancestry or a behavioral probe, quoted in the answer. |
| 06 | [The green check that never ran](06-green-but-never-ran.md) | Absence of red is not green — a skipped or missing required job proves nothing; confirm status `completed` + conclusion `success` before claiming CI passed. |
| 07 | [The fix round nobody reviewed](07-the-fix-round-nobody-reviewed.md) | "Review: lead" is a handoff, not a glance — every executor change gets a reviewer that is not the executor, risky changes get reviewer and lead, and every fix round gets a fresh review. |
| 08 | [Parallel lanes crashed the host](08-parallel-lanes-crashed-the-host.md) | Worktrees isolate files, not RAM or disk — check free disk and memory before parallel lanes, lanes run targeted tests, and the lead runs the full gates one at a time per branch. |
| 09 | [Fixed the shapes, not the class](09-fixed-the-shapes-not-the-class.md) | A fix that adds the next known bad shape repeats the outage — judge by error class, pre-mortem every fix plan, and name the risk left open. |
| 10 | [Normal gates, then six rounds](10-normal-gates-and-six-rounds.md) | A brief that names no reviewer gets none, and a review rule with no judge loops — every PR names its reviewer and records a review line, the lead decides which findings block, and a self-hosted runner never gets a sparse checkout. |

## Why these exist

Every gate in this framework traces back to one of these incidents. None of the hooks, templates, skills, or verifier scripts here were designed from first principles or borrowed from a best-practices list — each one is a scar. When a gate feels like overhead, find its case study and read what it cost to learn without it. Nothing here is theoretical.
