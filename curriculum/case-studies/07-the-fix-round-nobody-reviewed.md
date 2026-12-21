# Case study 07: The fix round nobody reviewed

**Incident class:** A review handed back to the lead, then skipped — and fix rounds accepted on their own claim. · **Gate it birthed:** reviewer independence and a fresh review per fix round — [lead-agent-operating-mode skill](../../skills/lead-agent-operating-mode/SKILL.md), [orchestration concept doc](../../docs/concepts/03-orchestration.md)

## Timeline

Two separate events, about a week apart. The fix-round event came first.

- **First, fix rounds** — Two tasks came back from fix rounds. Each report said the round had fixed all blockers. A second review found new merge-unsafe defects: 4 more in one task, 3 more in the other.
- **Later, the skipped review** — A worker agent builds a scoped change and ends its report with "review: lead". The line names who still owes the review.
- **Next** — The lead reads the diff quickly and takes that as enough. The independent reviewer is available, and the lead skips it. The pull request is called ready.
- **Then** — The independent review runs afterwards and finds a real contradiction in the change. The pull request was not ready.
- **After the miss** — The project owner rules that a worker agent's change with no reviewer other than the worker is a mistake.

## What the plan said vs what reality did

**The report said:** "review: lead" — a line that names the remaining owner, not a finished step.

**Reality did:** the lead read it as "the review is now mine", and a quick diff read was treated as the review. The diff was read against the report, which is where a change agrees with itself. The reviewer reads the change against the rest of the system, which is where a contradiction lives.

**The fix report said:** "fixed all blockers." That was true of the blockers that had been found. It made no claim about the defects those fixes introduced or exposed.

## Why the process missed it

1. **A handoff looked like a completed step.** "Review: lead" transfers responsibility; it does not transfer evidence. The sentence sat at the end of a report that otherwise read as finished, so it was scanned as one more completed line.
2. **A glance leaves nothing to inspect.** The lead's quick read produced no finding, no diff region, no command, nothing a second person could check. A review with no artifact cannot be told apart from no review.
3. **The reviewer being available made the skip a choice.** The route was not blocked and the reviewer was not missing.
4. **"Fixed all blockers" names the past.** Each fix round targets the defects already listed. The next review reads the new diff cold and finds what the round did not touch: the defects the fixes introduced, and the risky parts nobody had reason to look at the first time.

## The gate that now exists

- **Every executor change gets a reviewer that is not the executor.** The executor's report is a claim; the review is a separate pass with its own owner and its own output.
- **"Review: lead" is not a glance.** It means the launching lead runs the review outside the sandbox. When an independent reviewer is available, that is who runs it.
- **Risky changes get both passes.** Data, schema, security, deployment, and spend changes get the independent reviewer and the lead. The two passes check different things; neither replaces the other.
- **Every fix round gets a fresh review before merge.** A round that says "fixed all blockers" is a claim about the previous list, not about the new diff. Review the new diff. That review is blockers-only, and the lead decides which findings block: [case study 10](10-normal-gates-and-six-rounds.md) shows the loop that starts without that limit.
- **Name the reviewer honestly.** A reviewer on the same model as the author is a fresh-context same-model review. Report it as that, never as an independent review.

The general principle lives in [03-orchestration](../../docs/concepts/03-orchestration.md) and the [lead-agent-operating-mode skill](../../skills/lead-agent-operating-mode/SKILL.md): the lead owns the gate, and a gate nobody runs is not a gate.

## Exercise

Your executor lane ends every report with "review: lead", and the pull request template says "CI green, ready for review."

1. Write the two lines that would have caught the first incident: what the lead's report says about the review, and what evidence it quotes.
2. A fix round says "fixed all blockers". Name the two reviews it still needs and what each one reads.
3. Your reviewer runs the same model as the author. Write the sentence that describes the review without overstating it.
4. Pick one risky change from your own work and name which of the two passes it received.

Bonus: write the one-line rule that stops "review: lead" from being read as "already reviewed".
