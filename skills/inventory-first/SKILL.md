---
name: inventory-first
description: Use when the prompt asks to restore, recover, rebuild, mass-fix, rerun, backfill, or roll back data or infrastructure — answer 5 inventory questions (backups, ops scripts, CI workflows, prior reports, runbooks) IN THE PLAN BODY before proposing any net-new code or paid operation.
---

# Inventory First

Planners default to building. When data is lost or broken, the instinct is to
write a new script or re-run an expensive acquisition — even when a nightly
backup, an existing guarded script, or a documented runbook already solves the
problem. This skill is the speed bump: prove the inventory is empty before you
build.

## Trigger

Any prompt containing or implying: `restore`, `recover`, `fix data`,
`regression`, `rebuild`, `rerun`, `re-fetch`, `mass-update`, `mass-null`,
`backfill`, `cleanup script`, `rollback`, `bring back`, `lost data`,
`missing <assets>`.

## Non-negotiable rules

1. **The 5 answers come before the plan.** No plan body, no proposal, no code
   until all 5 inventory questions below have explicit yes/no answers with
   paths on the page.
2. **A "yes" answer changes the default.** If a backup exists, restore-from-
   backup is the primary path and rebuild is the fallback. If a script exists,
   adapt it — do not write a parallel one. If a runbook exists, follow it (and
   fix it in the same change if it is wrong).
3. **Net-new requires justification against every "yes".** If the verdict is
   net-new work while any inventory answer was "yes", the plan must state why
   net-new wins (cost, time, review burden are valid; "I didn't look" is not).
4. **Name the destructive guard up front.** Any restore/backfill/mass-fix plan
   also names: target table + columns, the exact selection predicate, dry-run
   row count, expected apply count with a refusal threshold, the backup
   artifact that can undo it, and the post-apply verification query. (Full
   requirements: the data-mutation-sentinel skill.)
5. **Do not broaden the predicate to "make it work."** If the dry-run selects
   different rows than the known-bad set, stop and reconcile before applying.

## The 5 inventory questions

1. **Backups** — does a backup (database dump, snapshot, export) contain the
   prior good state? Check the backup location and retention window; identify
   the specific artifact that predates the incident.
2. **Existing ops scripts** — does a script in the project's ops/scripts
   directory already do this operation, or something close? Search by keyword
   before assuming it doesn't exist.
3. **CI workflows** — does a scheduled or manually-triggerable workflow already
   run this operation? A manual dispatch of an existing job beats new code.
4. **Prior reports** — has this exact problem (or its diagnostic) been written
   up before? Search the project's reports/postmortems by keyword; re-read and
   cite any match before writing a new plan.
5. **Runbooks** — is there a documented procedure for this? Follow it; if it is
   wrong, fix the runbook in the same change.

## Required output block (verbatim structure, before any plan)

```
## Inventory check

1. Backups:        <yes/no — artifact path + timestamp, or "checked <location>, none">
2. Ops script:     <yes/no — path to closest match>
3. CI workflow:    <yes/no — workflow file if relevant>
4. Prior reports:  <yes/no — report path(s)>
5. Runbook:        <yes/no — runbook path>

Verdict: <restore-via-backup | adapt-existing-script | trigger-existing-workflow
          | follow-runbook | net-new (justified above against each "yes")>
```

## Checklist

- [ ] All 5 questions answered with evidence (paths, not "probably not")
- [ ] Each search actually executed (ls / grep the real locations), not recalled
- [ ] Verdict stated; net-new justified against every "yes"
- [ ] Destructive guard named (predicate, counts, backup, refusal threshold)
- [ ] Cheapest recoverable path chosen as primary; expensive rebuild as fallback

## Red flags — rationalizations that mean STOP

- "It's faster to just re-fetch/rebuild everything." — did you price the backup
  restore first?
- "I'll write a quick one-off script." — the ops directory probably has one;
  you haven't looked.
- "This situation is new." — search reports and runbooks before claiming that.
- "The backup is probably too old." — check the actual timestamp; don't assume.
- "We can skip the inventory, the fix is obvious." — the canonical failure of
  this class was an "obvious" paid rebuild proposed while the backup containing
  the exact lost values sat on disk.

## References

- Case study: [../../curriculum/case-studies/02-the-50-dollar-backup-you-already-had.md](../../curriculum/case-studies/02-the-50-dollar-backup-you-already-had.md)
- Companion skill: [../data-mutation-sentinel/SKILL.md](../data-mutation-sentinel/SKILL.md)
  (guards the apply step once the plan is chosen)
