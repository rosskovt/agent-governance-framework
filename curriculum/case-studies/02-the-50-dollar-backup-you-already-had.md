# Case study 02: The $50 backup you already had

**Incident class:** Recovery plan proposed net-new paid work while a zero-cost recovery asset sat in inventory. · **Gate it birthed:** Inventory-first — [inventory-first skill](../../skills/inventory-first)

## Timeline

- **First** — The incident in [case study 01](01-mass-null-under-a-friendly-name.md) hits: 24 published listings have lost their brand logos to a mass NULL.
- **Earlier in the same session** — The planner agent had reviewed the nightly database backup workflow. It did not connect that backup to the recovery problem.
- **Then** — Asked to plan the recovery, the planner proposes a paid re-scrape. The plan proposes a paid re-scrape of 33 listings. The estimate: about $50 in provider credits, plus a manual check of 33 rows.
- **Then** — The stakeholder catches the miss: the nightly backup already holds the exact old values.
- **Recovery** — Recovery is one SQL update from the backup. Cost: $0. The paid re-scrape plan is dropped.

## What the plan said vs what reality did

**The plan said:** the image data is gone, so re-acquire it from the original sources: 33 listings through a paid scrape provider, about $50, plus a manual check of each result.

**Reality did:** The data was never gone. It existed, exactly as it was before the deletion, in the nightly backup — a backup produced by a workflow the same agent had personally reviewed earlier in the same session. The "recovery problem" the plan solved did not exist; the actual problem was a lookup the plan never performed.

Note the compounding: the forward-build plan wasn't just more expensive. It was also *worse* — scraped data is a lossy, review-hungry approximation of what the backup held exactly.

## Why the process missed it

1. **Agents default to building forward, not inventorying what exists.** "Recover the data" pattern-matches to "acquire the data," and acquisition is a plan the agent knows how to write. Checking a filesystem for an artifact that makes the whole plan unnecessary is not a step any instinct supplies — it has to be forced.
2. **Session context is not recall.** The agent had reviewed the backup workflow earlier in the same session but did not connect it to recovery. A likely reason: information read under one framing does not automatically resurface under another. Having read something recently is not the same as being able to use it.
3. **Cost asymmetry hid the error.** A $50 plan sounds cheap enough that nobody interrogates it hard. The gap between $50 and $0 is small in dollars and enormous in what it reveals: the plan's entire premise ("the data is gone") was false, and no step existed to test the premise.

## The gate that now exists

The [inventory-first skill](../../skills/inventory-first) fires on any prompt containing *restore, recover, rebuild, mass-fix, re-acquire, backfill, rollback, lost data* — and blocks plan-writing until five questions are answered **in the plan body**, with evidence:

1. Do existing **backups** cover the affected data? (Check retention, check the timestamp against the incident.)
2. Do existing **ops scripts** already do part or all of this?
3. Do **CI workflows** touch this data or already automate a relevant path?
4. Do **prior reports** document this exact situation or a previous recovery?
5. Do **runbooks** prescribe a procedure?

Only after all five are answered may the plan propose net-new work — and the net-new work must state why the inventory doesn't cover it. The gate is deliberately dumb and mechanical. It doesn't ask the agent to "remember" anything; it forces a fresh lookup under the recovery framing, which is exactly the step instinct skips.

## Exercise

Your agent reports: "The nightly export job has been silently failing for 12 days; the analytics tables are missing that data. Proposed fix: replay the 12 days of source events through the transform pipeline — estimated 6 hours of compute and a schema-compatibility risk on the older events."

Before approving:

1. Write the five inventory-first questions as they apply here, and guess which one kills the plan.
2. The agent read the export job's config yesterday while debugging something else. Why is that fact *not* reassuring?
3. The replay plan costs "only" 6 hours of compute. Explain why cheap-sounding recovery plans deserve *more* scrutiny of their premise, not less.
