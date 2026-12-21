# Curriculum: phased adoption

Install governance in four levels, each triggered by an incident class — not by calendar, not all at once. Full rationale: [ADR-0003](../docs/decisions/0003-phased-adoption-with-graduation-triggers.md).

Public names map to levels: Beginner is Level 0, Intermediate is Levels 1–2, Advanced is Level 3.

| Level | Time | You get | Graduate when |
|---|---|---|---|
| [**Beginner — Level 0: Shared state**](level-0.md) | ~30 min | State files, ADRs, report naming | First multi-session task, or a second agent joins |
| [**Intermediate — Level 1: Workflow**](level-1.md) | ~1 h | Plan/dispatch/closeout cycle, review-first for destructive work | First off-plan ship or destructive proposal |
| [**Intermediate — Level 2: Evidence**](level-2.md) | ~1 h | Red/green commits, closeout verifier, pre-commit gate, 3 skills | First fake or unverifiable "done" |
| [**Advanced — Level 3: Full governance**](level-3.md) | ~2 h | Guardrail hooks, memory system, orchestration contract | Multi-agent orchestration, or a data-loss near-miss |

Each level page: exact install list (`install.sh --level N` does the copying), why each piece exists, the case study behind it, and an exercise.

**Using `/goal`?** Read [goal-loops.md](goal-loops.md) first: what "met" means, and how to limit a run.

**Jump-ahead rule:** triggers are minimums, not fences. About to run a mass data mutation at Level 1? Install [data-mutation-sentinel](../skills/data-mutation-sentinel/SKILL.md) + the [destructive-scan hook](../hooks/pre-write-destructive-scan.sh) *now*, then come back.

**Teaching order for workshops:** case studies first ([case-studies/](case-studies/)), gates second. The incidents are what make the ceremony land — every gate in this framework is a scar, and teaching the scar before the bandage is the whole trick.
