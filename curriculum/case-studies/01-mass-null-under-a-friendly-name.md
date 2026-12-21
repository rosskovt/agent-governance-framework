# Case study 01: Mass NULL under a friendly name

**Incident class:** Destructive data mutation shipped inside a plan that defined the destruction as success. · **Gate it birthed:** State simulation + mass-mutation guardrails + review-first dispatch — [draft-plan template](../../templates/sprints/draft-plan.md.template), [dispatch template](../../templates/sprints/dispatch.md.template), [pre-write-destructive-scan hook](../../hooks/pre-write-destructive-scan.sh), [data-mutation-sentinel skill](../../skills/data-mutation-sentinel)

## Timeline

- **First** — A planner agent drafts a sprint plan for cleaning up image data on a directory product. The plan calls a mass removal of brand images a "soft-NULL": the placeholder fallback "kicks in".
- **Then** — The plan sets the logo field to NULL for 24 published listings. The word "soft" hides that the old values are gone.
- **Then** — The executor agent runs the script. The script had a count guard: it stopped if the number of matching rows differed from the expected 24. It did not save a copy of the old values first. All 24 logos are emptied on live listings.
- **Then** — Listings that showed a brand logo now show a placeholder.
- **Recovery** — The old values are not rebuildable from the application. Only the nightly database backup still had them, and the logos were restored from it. This all happened in one day.

## What the plan said vs what reality did

**The plan said:** a "soft-NULL", with the placeholder fallback taking over. Success meant all 24 records processed.

**Reality did:** 24 published listings lost their brand logos. From a user's chair, the product got visibly worse on 24 surfaces at once. The word "soft" described nothing — a NULL write to a column holding hard-to-rebuild data is exactly as destructive as deleting it.

The executor is not the villain here. It did what the plan said. That is the point: **a faithful executor amplifies whatever the plan actually says, not what the planner meant.**

## Why the process missed it

Three framing gaps, no typos:

1. **Success was defined by the plan's internal vocabulary, not by observable product state.** "Soft-NULL, fallback kicks in" describes a code path, not what a visitor sees. Nobody was required to write the sentence "page X currently shows a brand image; after this change it shows a gray placeholder" — and once written, that sentence sells itself as a regression.
2. **No step asked "which entity gets worse?"** Every plan makes something worse for someone; a plan that claims otherwise hasn't been thought through. Because the question was never posed, "none" was assumed by omission.
3. **The destructive step wore a maintenance costume.** It lived inside a backfill sprint. Review attention follows headlines; a mass NULL of production-visible data buried in a cleanup plan gets a cleanup-level skim.

## The gate that now exists

- **State simulation section (mandatory in plans).** The [draft-plan template](../../templates/sprints/draft-plan.md.template) requires: what the affected user-facing surface shows BEFORE vs AFTER, the count delta on the primary table, *which entity gets worse* ("none" must be argued, not asserted), and the recovery path. Written honestly for this plan, the AFTER line reads "24 pages lose brand imagery" — dead on arrival.
- **Mass-mutation guardrails.** Any script mutating more than a handful of rows of hard-to-rebuild data must dump the original values to disk first, refuse to run in apply mode without that dump, and halt if the affected row count exceeds an explicit expected-count argument. The [pre-write-destructive-scan hook](../../hooks/pre-write-destructive-scan.sh) blocks writes containing destructive SQL patterns (bulk deletes, table truncation, mass NULL writes) unless explicitly justified in the write itself.
- **Review-first dispatch.** Destructive plans go to a second agent in REVIEW-ONLY mode before any EXECUTE, per the [dispatch template](../../templates/sprints/dispatch.md.template). The [data-mutation-sentinel skill](../../skills/data-mutation-sentinel) defines what that reviewer must check before the plan is allowed to run.

## Exercise

Below is a fragment from a hypothetical plan. Find the trap and write the missing State simulation lines.

> *Item 3: For the 61 vendor profiles whose description field fails the new length validator, reset `description` to the empty string so the standard "no description yet" module renders. Success: 0 validator failures.*

Questions to answer before you allow this to dispatch:

1. What does a vendor's public page show BEFORE vs AFTER for those 61 records?
2. Is the old description reconstructible if this is wrong? From where?
3. Which entity gets worse, and would its owner agree with "success: 0 validator failures"?
4. What one-line change makes this plan non-destructive? (Hint: fixing the validator and blanking its inputs are different plans wearing the same clothes.)
