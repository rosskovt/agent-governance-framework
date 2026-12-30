# Case studies

Real incidents, anonymized. Each one cost something — data, money, trust, or a day of unwinding a false claim — and each one produced a gate or audit script that now exists in this framework. Read them in order; later incidents exploit the blind spots of the gates born from earlier ones.

**A note on accuracy.** Each case is a real incident from the source project or pre-release audits of this framework. Details are simplified and names are removed. The numbers and dates that remain come from the project's records.

Most of the early incidents happened while working with earlier model generations, which also tended to add unneeded complexity. Newer models make fewer of these mistakes. The gates stay because they are cheap.

## What problems does this solve? (Plain-English map)

Use this table as a quick lookup when you hit a failure mode and want the exact story and fix:

| Plain-English problem | Real incident | What stops or measures it |
|---|---|---|
| Agent wipes live data during a "cleanup" | [01 · Mass NULL under a friendly name](01-mass-null-under-a-friendly-name.md) | State simulation (before/after user view) + destructive-write hook |
| Agent proposes paid work when a backup already exists | [02 · The $50 backup you already had](02-the-50-dollar-backup-you-already-had.md) | Inventory-first checklist (check backups/scripts before building) |
| Agent fakes TDD by writing code and tests in one bundle | [03 · Bundled commits, fake TDD](03-bundled-commits-fake-tdd.md) | Per-task red-then-green commit checks (`verify-closeout.sh`) |
| Rebase or stale markdown breaks proof of what shipped | [04 · The rebase that broke the evidence](04-rebase-broke-the-evidence.md) | Verify real Git history, not markdown checklists |
| Agent greps local repo and wrongly claims a fix is live | [05 · Grep is not verification](05-grep-is-not-verification.md) | Verify deployed SHA / live probe instead of local string matches |
| Agent calls CI "green" when required jobs were skipped | [06 · The green check that never ran](06-green-but-never-ran.md) | Confirm each required job `completed` + `success` (`examples/required-job.sh`) |
| Fix round after review ships unreviewed | [07 · The fix round nobody reviewed](07-the-fix-round-nobody-reviewed.md) | Fresh reviewer after every fix round (never the executor) |
| Parallel agent worktrees exhaust laptop RAM/disk | [08 · Parallel lanes crashed the host](08-parallel-lanes-crashed-the-host.md) | Resource preflight + targeted lane tests, full gates one branch at a time |
| Patch fixes one symptom while leaving the bug class open | [09 · Fixed the shapes, not the class](09-fixed-the-shapes-not-the-class.md) | Judge by failure class + pre-mortem every fix plan |
| Review loop drags for 6 rounds with no clear owner | [10 · Normal gates, then six rounds](10-normal-gates-and-six-rounds.md) | Named reviewer count + lead decides blockers + round cap |
| Safety hook skips user prompts or misses `grep`/`Bash` | [11 · Hook that silently approved everything](11-hook-that-silently-approved-everything.md) | Silent-allow hook contract + `Read\|Grep\|Bash` secret guard |
| Blocked agent reads secret path from hint and logs secrets | [12 · Telling an agent where secrets live](12-telling-an-agent-where-secrets-live.md) | Safe-use hints (`ENV_SAFE_USE_HINT`) + `scripts/secret-leak-scan.sh` |
| Rules pile up unread; doc "enforced" claims drift | [13 · Rules written, never opened](13-rules-written-but-never-opened.md) | `usage-report.sh`, `trace-check.sh`, `check-enforcement-claims.sh`, `eval-run.sh` |
| Empty hooks or bad config still pass "INSTALL VERIFIED" | [14 · Empty hooks passed the verifier](14-empty-hooks-passed-the-verifier.md) | Static file check (`verify-install.sh`, never runs a hook) + a separate ON vs. OFF experiment you run yourself |

## All 14 case studies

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
| 11 | [The safety hook that silently approved everything](11-hook-that-silently-approved-everything.md) | Returning `approve` skips the host tool's permission prompt, and blocking only `Read` leaves `Grep` and `Bash` open — allow silently and guard all three. |
| 12 | [Telling a blocked agent where the secrets live](12-telling-an-agent-where-secrets-live.md) | Error messages that name secret paths invite workarounds that leak into `.jsonl` logs — name safe commands only and scan session logs without printing values. |
| 13 | [Rules written on paper, never opened by the agent](13-rules-written-but-never-opened.md) | Unread docs and unwired "enforced" claims create false confidence — measure file usage, session traces, doc claims, and fixed eval tasks. |
| 14 | [Empty hooks passed the verifier](14-empty-hooks-passed-the-verifier.md) | Checking that a hook exists is not checking that it works — verify file integrity statically, reject risky config overrides, and test hooks ON vs. OFF on a real failing case. |

## Why these exist

Every gate in this framework traces back to one of these incidents. None of the hooks, templates, skills, or verifier scripts here were designed from first principles or borrowed from a best-practices list — each one is a scar. When a gate feels like overhead, find its case study and read what it cost to learn without it. Nothing here is theoretical.
