---
name: data-mutation-sentinel
description: Use when any script, migration, or admin action is about to mutate more than {{MASS_MUTATION_THRESHOLD}} (default 5) rows of non-trivially-reconstructible data — enforces backup-before-apply, expected-count halts, and a state simulation before anything runs.
---

# Data Mutation Sentinel

Mass mutations are the highest-blast-radius thing an agent does. This skill exists because a plan once nulled a JSON column for 24 published records while describing itself as a success ("the placeholder fallback kicks in"). See the [case study](../../curriculum/case-studies/01-mass-null-under-a-friendly-name.md).

"Non-trivially-reconstructible" = anything you cannot regenerate from code: scraped data, user content, JSON blobs, free text, fetched media, manual edits.

## Non-negotiable rules

1. **Backup before apply, outside the worktree.** The script dumps every original value BEFORE the apply step to protected private storage (`AGF_PRIVATE_BACKUP_DIR`, else `$HOME/private-backups/<project>`), in a `0700` directory with `0600` files and a unique filename. Raw rows never land in the repository or in `docs/reports/`. No dump, no apply.
2. **Stop if the private store is missing or unwritable.** Do not fall back to the worktree, a temp folder inside the repo, or `docs/reports/`. Stop and report the missing recovery path.
3. **Refuse unsafe dumps.** Refuse to run if the dump is missing, incomplete, or would overwrite an existing file. Reload the dump into a temporary store and compare the affected row count and values with the source BEFORE apply. A dump that cannot be restored is not a backup.
4. **Expected-count halt.** The apply step takes an explicit expected-count argument and halts if the affected row count exceeds it. A mutation that surprises its own author must stop, not proceed.
5. **Predicate population check — before the plan is written.** Query rows-affected vs total population. If the predicate touches >20% of the population, the plan must present a non-destructive alternative (flag/tag instead of delete, additive column instead of overwrite) and justify why it is not used.
6. **State simulation in the plan** (5 lines max):
   - What the primary user-facing surface shows BEFORE vs AFTER
   - Count delta on the primary affected table/resource
   - **Which entity gets worse** under this plan — name one; "none" must be argued, not asserted
   - Recovery path, citing the private backup reference and its sanitized receipt
7. **Sanitized receipt only.** Put the row count, checksum, storage reference, and restore result in `docs/reports/`. Never put emails, names, tokens, or raw row values there.
8. **Review-first dispatch.** Destructive plans get a REVIEW-ONLY pass by a second agent before EXECUTE. The executor refuses EXECUTE without that trail unless the stakeholder explicitly waives it.

## Checklist (run before the mutation)

- [ ] Private store exists outside the worktree and is writable; directory `0700`, file `0600`
- [ ] Dump written with a unique name and row count in dump == rows about to change
- [ ] Restore verified by reloading the dump and comparing affected rows
- [ ] Sanitized receipt written to `docs/reports/` with count, checksum, storage reference, and restore result
- [ ] Expected-count argument set and justified from the population query
- [ ] State simulation present in the plan, "gets worse" entity named
- [ ] Non-destructive alternative considered and documented
- [ ] REVIEW-ONLY report exists (or explicit stakeholder waiver quoted)
- [ ] Recovery path tested in reasoning: could you actually restore from the dump?

## Red flags — stop if you catch yourself thinking

- "It's a soft delete / fallback kicks in, so this counts as success." (Framing is not evidence — simulate the surface.)
- "The predicate is precise, we don't need a backup." (Precision claims are exactly what the expected-count halt exists to test.)
- "Backing up first doubles the work." (Restoring without a backup is the work you should fear.)
- "The private store is not set up, so I will put this dump in docs/reports once." (That is the leak the rule prevents. Stop and fix the path.)
- "This is additive, so it's safe." (Verify the migration tool's actual behavior — some "additive" paths truncate.)
- "The paid call timed out — just retry it." (An unknown outcome may already have spent the money or run the side effect. Reconcile against the provider's record first, then retry once, deliberately — a blind retry doubles the spend.)

## References

- Enforcement counterpart: [pre-write-destructive-scan hook](../../hooks/pre-write-destructive-scan.sh) — blocks destructive Write payloads without justification.
- Plan template with mandatory state simulation: [draft-plan](../../templates/sprints/draft-plan.md.template)
- Dispatch guardrails: [dispatch](../../templates/sprints/dispatch.md.template)

<!-- Adapting to other agents: see ADAPTING.md in the framework repo. Without hooks, rules 1-3 live in the script itself and rule 6 is the enforcement. -->
