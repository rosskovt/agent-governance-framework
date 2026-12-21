# ADR-0003: Phased adoption with incident-shaped graduation triggers

- **Status:** Accepted (2026-07-06)
- **Incident/need that motivated this:** The source project grew its governance incrementally, each gate born from a specific incident — and the gates stuck *because* the pain was fresh. Teams that install a full governance stack on day 1 abandon it: the ceremony precedes the trust.

## Context

The framework has ~30 installable pieces. Adopters need an ordering. Options: (a) install everything, (b) calendar-based rollout, (c) trigger-based levels — install the next level when the project experiences the incident class that level prevents.

## Decision

Four levels (0 shared state → 1 workflow → 2 evidence → 3 full governance), each with an explicit **graduation trigger** phrased as an incident ("first fake done", "first destructive proposal"). `install.sh --level N` installs exactly one level's file set. Each gate's curriculum page links the case study of the incident that birthed it.

## Consequences

- (+) Ceremony is always justified by lived (or vividly narrated) pain; adoption survives.
- (+) Level 0 takes ~30 minutes — near-zero barrier to start.
- (−) A project can be hit by a Level-3 incident while at Level 1. Mitigated: curriculum's "if you're about to do X, jump ahead" pointers (mass data mutation → install the sentinel *now*).
- (−) Trigger recognition requires honesty about failures. The closeout evidence discipline (Level 2) makes failures visible, which feeds this loop.
