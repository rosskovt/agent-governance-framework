---
name: tracker-steward
description: Use after any merge or deploy, and whenever reporting project state — keeps the single live state file aligned with reality and forbids reporting state from memory.
---

# Tracker Steward

Projects with multiple agent sessions rot in one specific way: each session carries a stale mental model of "where we are", and the drift compounds. The cure is one live state file, updated at every state-changing event, and a hard rule against answering state questions from memory.

## Non-negotiable rules

1. **One live state file.** `SPRINT_STATE.md` (or your equivalent) is the single source for: current sprint, active dispatches, open gates, next planned work. History goes to `STATUS.md` — never mix the two. Record this split in an ADR so future sessions can't relitigate it casually.
2. **Update on every merge and every deploy.** The update is part of the merge/deploy action, not a follow-up task. A merge without a state-file update is unfinished work.
3. **Never report state from memory.** "What's open?", "what shipped?", "what's next?" → read the state file, then verify claims that matter with git (`git log`, `git merge-base --is-ancestor`). Sessions summarize and compact; the file doesn't.
4. **Deployed truth comes from the deployment target.** The state file's `deployed_sha` field is a convenience cache, not truth. Verify against the target itself (e.g. `readlink {{DEPLOY_CURRENT_SYMLINK}}` on the server, or your platform's release API). If the target is unreachable, say so and stop — do not fall back to the cached value.
5. **Stale-state findings are fixed immediately.** If you catch the state file disagreeing with git/deploy reality, fixing the file is the current task's business — don't note it for later.

## Checklist (post-merge / post-deploy)

- [ ] `Now` section reflects the merge/deploy that just happened
- [ ] Completed dispatch moved out of `Active dispatches`; closeout report linked
- [ ] `Open gates` updated (new gate opened? existing one closed with evidence link?)
- [ ] `Next up` still matches the actual plan documents
- [ ] `deployed_sha` refreshed FROM THE TARGET after deploy
- [ ] Shared backlog groomed as part of the same merge/deploy: rows this change finished are closed with evidence (link or SHA) via [`close-backlog-task.sh`](../../scripts/close-backlog-task.sh), no duplicate IDs, Open still matches reality

## Red flags

- Writing a status summary without having read the state file this session.
- "The state file says it's deployed." (The file says someone once wrote that. Check the target.)
- Queueing the state update as a TODO instead of doing it inside the merge action.
- Two files both claiming to be the live state. (Kill one — that's what the ADR is for.)

## References

- Template: [SPRINT_STATE](../../templates/SPRINT_STATE.md.template), [STATUS](../../templates/STATUS.md.template)
- Concept doc: [core governance](../../docs/concepts/01-core-governance.md) — state files, ADRs, and the shared backlog
- Related: [closeout-evidence-auditor](../closeout-evidence-auditor/SKILL.md) — closeout and state update happen together.

<!-- Adapting to other agents: see ADAPTING.md in the framework repo. This skill is pure process — works with any agent that can read a file. -->
