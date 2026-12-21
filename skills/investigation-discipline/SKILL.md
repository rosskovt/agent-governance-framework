---
name: investigation-discipline
description: Use when the prompt asks why something happened, or reports "broken", "didn't work", "0 results", "no output", "stuck", "failing", or asks whether something is deployed/live — verify against live data from at least two independent sources BEFORE answering; never answer from speculation or memory.
---

# Investigation Discipline

An investigation prompt is a request for ground truth, not for your best guess.
The failure mode this skill prevents: the agent answers "most likely X" from
memory of the codebase, the user acts on it, and the real cause was something a
single query would have exposed.

## Trigger

Any prompt containing or implying: `why`, `how did`, `investigate`, `diagnose`,
`debug`, `broken`, `didn't work`, `not working`, `0 results`, `no output`,
`stuck`, `failing`, `is it deployed`, `is it live`, or a complaint about a
specific record, page, job run, or environment.

## Non-negotiable rules

1. **Query before you answer.** Identify every system that holds relevant state
   — database tables, application logs, analytics/error tracking, environment
   config, job/queue state — and query them in parallel before forming a
   hypothesis. Do not stop after the first query that returns something
   plausible.
2. **Cross-check at least 2 independent sources.** One source can lie (stale
   cache, wrong environment, a feature flag that reroutes the write path). A
   root cause is only declared when two independent sources agree with it.
3. **Deploy/live questions start with ancestry + behavior, never grep.** The
   first action for "is commit X deployed/merged/live?" is
   `git merge-base --is-ancestor <commit> <deployed-sha>` plus a user-facing
   behavioral probe (hit the route, run the command, observe the output).
   String-grepping an implementation file is forbidden as primary evidence:
   file greps lie after rewrites and renames; non-unique strings lie always.
4. **Know your write-path bypasses.** Before concluding "nothing happened"
   because a queue/staging table is empty, check whether a config flag routes
   writes directly to the final destination. An empty intermediate table under
   auto-apply is expected behavior, not a bug.
5. **Never claim missing access without checking.** Credentials and connection
   details usually live in a documented location (env files, secret manager,
   runbook). Read the project's docs for the credential path before saying
   "I don't have access."
6. **The answer must quote the evidence.** Every claim in your answer maps to a
   query result, log line, or command output you actually ran, with a
   timestamp. If you cannot quote it, you have not verified it — say so
   explicitly instead of hedging with "probably."
7. **Read the row before calling it a signal.** Before calling a production row a
   real lead, customer, or signal, read its content and its soft-delete state.
   Admin test notes and test rows live in production tables. Report unproven rows
   as "unconfirmed" and ask before building a recommendation on them. Check the
   backlog for known facts about a company or domain before describing it.

## Checklist (all steps run; order flexible, none skipped)

- [ ] Listed the systems that hold relevant state for this question
- [ ] Queried primary data store for the affected records / run / job
- [ ] Checked logs or events for the relevant time window
- [ ] Checked error tracking / analytics for exceptions in the window
- [ ] Read the environment config that gates the behavior (flags, keys, URLs)
- [ ] Cross-checked the emerging root cause against a second independent source
- [ ] For deploy questions: ran ancestry check + behavioral probe
- [ ] Answer drafted with quoted evidence and timestamps

## Answer template

```
**Ground truth (queried <system> @ <timestamp>):**
- <data store findings>
- <log/analytics findings>
- <relevant config values>

**Root cause:**
- <primary, with the evidence line that proves it>
- <secondary, if any>

**Recommended fix:**
- <specific code path file:line, or "documented behavior, no change needed">
```

## Red flags — rationalizations that mean STOP

- "Most likely it's..." / "I think..." — you have not queried yet.
- "The grep found the string, so it's deployed." — ancestry + behavior first.
- "The proposals/queue table is empty, so nothing ran." — check for a bypass
  flag and the event log first.
- "I don't have access to that environment." — did you read the documented
  credential location?
- "The first query explains it, no need to keep checking." — one source is not
  verification; the second source is where most wrong answers die.
- "I remember how this code works." — memory of the codebase is not evidence
  about the live system.

## References

- Case study: [../../curriculum/case-studies/05-grep-is-not-verification.md](../../curriculum/case-studies/05-grep-is-not-verification.md)
- Companion skill: [../tracker-steward/SKILL.md](../tracker-steward/SKILL.md)
  (deployed truth comes from the deployment target, not a state file)
