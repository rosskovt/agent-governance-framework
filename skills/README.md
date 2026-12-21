# Skills

Seven discipline skills, each born from a real incident (see [case studies](../curriculum/case-studies/)). Format: one directory per skill, one `SKILL.md` with YAML frontmatter — the `description:` field IS the trigger, so keep it condition-shaped ("Use when…").

| Skill | Fires on | Level |
|---|---|---|
| [investigation-discipline](investigation-discipline/SKILL.md) | "why / broken / didn't work / stuck" | 2 |
| [inventory-first](inventory-first/SKILL.md) | "restore / rebuild / mass-fix / backfill" | 2 |
| [closeout-evidence-auditor](closeout-evidence-auditor/SKILL.md) | "done" claims, closeout review | 2 |
| [data-mutation-sentinel](data-mutation-sentinel/SKILL.md) | mass data mutation about to run | 3 |
| [tracker-steward](tracker-steward/SKILL.md) | after merge/deploy; state questions | 3 |
| [review-triage-validation](review-triage-validation/SKILL.md) | triaging review findings | 3 |
| [lead-agent-operating-mode](lead-agent-operating-mode/SKILL.md) | session start as orchestrating model | 3 |

## When to add a skill

Offer a skill when a process repeats, the stakeholder re-explains it, or a mistake is worth keeping: one line naming what repeats, the proposed skill name, and why. Check for an existing skill and prefer an edit. If a machine can check it, propose a test, hook, or lint first; a single behavior rule with no process belongs in memory, and a one-off mistake needs nothing. Wait for the answer — a rule set grown from every mistake stops being read.

## Install (Claude Code)

```bash
# project-scoped:
cp -r <framework>/skills/<name> your-project/.claude/skills/<name>
# or global (all projects):
cp -r <framework>/skills/<name> ~/.claude/skills/<name>
```

Then fill any `{{PLACEHOLDERS}}` inside (thresholds, paths). Reference the skills from your `CLAUDE.md` routing table (see the template) — a trigger table in the instruction file materially raises invocation rates.

## Two things to know

1. **Skills only work if the model invokes them.** They are instructions, not enforcement. Every instruction-only gate needs a verification counterpart — a hook or script the agent cannot skip. Pairings: data-mutation-sentinel ↔ [pre-write-destructive-scan hook](../hooks/pre-write-destructive-scan.sh); closeout-evidence-auditor ↔ [verify-closeout.sh](../scripts/verify-closeout.sh). Instructions decay; hooks don't.
2. **Keep descriptions trigger-shaped.** The model matches the `description:` against the situation. "Use when investigating why something is broken" fires; "guidelines for investigations" doesn't.

## Adapting to other agents

See [ADAPTING.md](../ADAPTING.md). Codex: inline the skill bodies as sections of `AGENTS.md`. Cursor: convert each to a `.cursor/rules/` entry with the description as the rule trigger. Any other agent: paste the relevant SKILL.md into the task prompt.
