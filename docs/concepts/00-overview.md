# 00 — Overview: governing agent-driven development

## The operating model this framework assumes

A human **stakeholder** sets direction, reviews post-hoc, and decides on irreversible actions and spend. **Agents** do everything else: plan, implement, test, merge, deploy. This only works if the process makes agent failures *visible and recoverable* — the stakeholder is not a pre-merge gate, so the gates must be.

## The core insight: gate-to-incident

Every gate in this framework traces to a specific incident where an agent failed in a way instructions alone didn't prevent (see [case studies](../../curriculum/case-studies/)). This matters for two reasons:

1. **Justified ceremony.** A gate that can't name the failure it prevents is bureaucracy, and agents (and humans) learn to route around bureaucracy. Your project's `QUALITY_GATES.md` keeps a gate-to-incident map for exactly this reason.
2. **Right-sized adoption.** You install gates when you hit (or can vividly foresee) their incident class — the [curriculum](../../curriculum/README.md) sequences this.

## The four layers

| Layer | Question it answers | Main artifacts |
|---|---|---|
| [Core governance](01-core-governance.md) | Where does truth live? | State files, ADRs, gate taxonomy, report conventions |
| [Workflow](02-workflow.md) | How does work ship? | Plan → review → execute → closeout templates |
| [Orchestration](03-orchestration.md) | Which agent does what? | Delegation table, escalation ladder |
| [Memory](04-memory.md) | How does the system learn? | Typed memory files, session-start injection |

Cross-cutting: [evidence discipline](05-evidence.md) — the rules that make claims verifiable.

## Three principles the whole framework rests on

**1. Test the controls.** An instruction ("always back up before mass mutation") works until context runs long or a plan reframes the situation. For critical rules, test both an allowed action and a blocked one. Local hooks can be absent or disabled. Use independently managed permissions or required checks where bypass would be unacceptable. The pairing is deliberate throughout: skill ↔ hook, template section ↔ verifier script.

**2. Check reality, not reports about reality.** The most dangerous verification failures are *false greens*: a checker that validates an artifact's shape while the claim it encodes is dead (a closeout table full of rebased-away SHAs; a "deployed" verdict from a string grep). Verification must touch the system of record — git ancestry, live data, observed behavior.

**3. Plans state who gets worse.** Every plan that changes data or user-facing behavior must simulate its own outcome: what a user sees before vs after, the count delta, **which entity gets worse**, and the recovery path. The mass-NULL incident shipped precisely because the plan's own framing defined the damage as success.

## Glossary

- **Dispatch** — a self-contained work order handed to an executor agent ([template](../../templates/sprints/dispatch.md.template)). Always `MODE: REVIEW-ONLY` or `MODE: EXECUTE`, never both.
- **Closeout** — the evidence document that closes a sprint: TDD table, gate outputs, deviations.
- **Red/green commits** — per task: one commit with only the failing test (output pasted in body), then one with only the implementation.
- **State simulation** — the mandatory plan section describing observable before/after effects.
- **Live state file** — `SPRINT_STATE.md`: the single current-truth file, updated on every merge/deploy.
- **Graduation trigger** — the incident class that tells you to install the next adoption level.

<!-- Adapting to other agents: see ADAPTING.md in the framework repo. -->
