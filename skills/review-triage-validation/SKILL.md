---
name: review-triage-validation
description: Use when triaging PR comments, review findings, or audit lists, and when each review verdict comes back — every finding gets classified against current code before any action, the lead decides which findings block, and review rounds stop when only edge cases remain.
---

# Review Triage Validation

Review findings age badly: code moves, other fixes land, and a finding that was true at review time can be wrong by triage time. Acting on findings without validation produces two failure modes — "fixing" things already fixed (churn, sometimes regressions) and dismissing valid concerns because they were phrased against the wrong file.

## Non-negotiable rules

1. **Classify before acting.** Every finding gets exactly one label, with evidence:
   | Label | Meaning | Required evidence |
   |---|---|---|
   | still-valid | Problem exists as described | Current `file:line` showing it |
   | already-fixed | Resolved since review | The commit SHA that fixed it |
   | stale | Code moved/removed; finding's anchor is gone | Where it went (or removal commit) |
   | reframed | Valid concern, wrong location/mechanism | Corrected statement + real `file:line` |
   | false-positive | Never true | Why the reviewer's reasoning fails |
2. **Validate against current code, not memory.** Each classification cites what the code says NOW. "I remember fixing that" is not evidence; the fixing commit is.
3. **No blanket verdicts.** Never accept-all or dismiss-all a findings list. Mixed lists are the norm; a triage that returns one uniform label for 10+ findings is suspect by default.
4. **Reframed findings keep their priority.** A reviewer pointing at the wrong line of a real problem still found a real problem. Don't downgrade severity because the location was off.
5. **Act only on still-valid and reframed.** already-fixed/stale/false-positive get their evidence recorded in the triage report and no code change.
6. **Triage output is a report**, one line per finding: `<label> | <finding summary> | <evidence>`. Filed with the review artifacts (see report naming convention).
7. **Code and behavior are the only blocking findings.** A merge review's wording, style, and closeout-format findings are non-blocking notes: record them, fix them in passing if the fix is obvious, and never open another review round for them — review loops on prose don't converge. Another round is warranted only for a real correctness, safety, data, or spend risk in the change.

## Review rounds

The reviewer reports; the lead decides. A strict reviewer is useful, but a strict reviewer plus a lead that fixes every finding loops: each round finds a rarer case, and the work the stakeholder waits for stalls.

1. **Before the review:** write the change's purpose and what is out of scope into the reviewer prompt. Never set a stricter bar than the change needs. For example, a check that catches a forgotten line is not an anti-fraud control.
2. **After each verdict, before any fix:** classify every finding (rule 1), then judge it. A finding blocks only when it breaks the change's purpose with a realistic trigger, or hits security, data, money, or a user-visible break. Everything else is non-blocking: one line in the PR, no fix now.
3. **Count rounds.** Round 1 is the review. Round 2 is one blockers-only re-review: it checks the fixes of the blocking findings, against the same bar. A round 3 or later needs a written reason in the PR.
4. **Non-blocking findings never start a round.** This includes every wording finding (rule 7).
5. **Stop** when a round returns only edge cases or optional items. List them in the PR and close with `Reviewed-by: <reviewer> — NON-BLOCKING — <why the rest is non-blocking>`. `Review-override: self — <reason>` is only for "no other reviewer ran". The line forms are in the [PR template Review section](../../templates/github/pull_request_template.md.template).
6. **Two reviewers in parallel (optional):** judge both reports under the same bar. A real blocker from either blocks; non-blocking edge cases from either do not — do not wait for both reviewers to agree. Send a blockers-only round 2 only to the reviewer(s) that raised the blockers (or whichever is still up). Record both on one line: `Reviewed-by: <reviewer-a> + <reviewer-b> — APPROVE` (or name only the reviewer that ran if the other was down).

## Checklist

- [ ] Every finding has exactly one label and a cited evidence item
- [ ] Zero classifications made from memory
- [ ] Uniform-verdict lists double-checked (spot-verify 3 findings)
- [ ] Reframed findings restated precisely before fixing
- [ ] Reviewer prompt stated the change's purpose and what is out of scope
- [ ] Only blocking findings were fixed; a round 3 or later has a written reason in the PR
- [ ] The PR body closes with one review line (`Reviewed-by:` or `Review-override:`)
- [ ] Report filed under `{{REPORTS_DIR}}` with the standard naming

## Red flags

- "Most of these look outdated, skipping the list." (Classify each; stale lists still hide live findings.)
- Fixing a finding by re-applying a change that git shows already landed.
- Dismissing a finding because its file path no longer exists, without checking where the code went.
- Arguing with the reviewer's tone instead of the finding's substance.
- Fixing a rarer edge case only so that the next round approves. (Judge it; record it as non-blocking.)
- Starting another round because the reviewer listed optional items.

## References

- Report naming: [reports README](../../templates/reports-README.md.template)
- Receiving-review discipline pairs with [closeout-evidence-auditor](../closeout-evidence-auditor/SKILL.md) when findings target closeout evidence.

<!-- Adapting to other agents: see ADAPTING.md in the framework repo. Pure process — portable as-is. -->
