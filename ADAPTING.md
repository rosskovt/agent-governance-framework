# Adapting to Other Agents

This framework is written Claude Code-first. Levels 0–2 share Markdown rules and Git checks. Managed hook setup also uses Python 3. Level 3 uses Claude Code-specific machinery (hooks, skills, session memory); this page maps each piece to its equivalent elsewhere.

## Mapping table

Install runs were done on Claude Code, Codex and the Cursor command-line agent (Beginner and Intermediate), not on the other tools in this table. The Cursor mappings below were not tested.

| Framework piece | Claude Code | Codex CLI | Gemini CLI / Antigravity | Cursor | Any other agent |
|---|---|---|---|---|---|
| Agent instructions file | `CLAUDE.md` | `AGENTS.md` | `GEMINI.md` | `.cursor/rules/` or `AGENTS.md` | Whatever the tool auto-loads; else paste at session start |
| Discipline skills (`skills/`) | `.claude/skills/<name>/SKILL.md`, auto-triggered | Inline the skill body into `AGENTS.md` sections | Skills folder or inline into `GEMINI.md` | `.cursor/rules/` entries with glob/description triggers | Paste relevant skill into the task prompt |
| Pre-write destructive scan (hook) | `PreToolUse` hook, blocks the tool call | Opt-in [adapter](hooks/native/README.md), simulated tests and one small live trial. Also use the Git checks and review process. | Antigravity: same as Codex. Gemini CLI: no adapter | No adapter. Use the Git checks and review process | Same as Cursor |
| Session-start memory injection (hook) | `SessionStart` hook | Put a "read `memory/MEMORY.md` first" instruction at the top of `AGENTS.md` | Same in `GEMINI.md` | Same as Codex | Same |
| Env-secret redirect (hook) | `PreToolUse` hook on `Read`, `Grep`, `Bash` | Same adapter. Also name safe-use commands (never the secret path) in `AGENTS.md`; add secrets to `.gitignore` | Antigravity: same adapter. Same text in `GEMINI.md` | Safe-use commands and `.gitignore` | Same as Cursor |
| Pre-commit gate | `.githooks/pre-commit` (plain git — works everywhere) | Same | Same | Same | Same |
| Closeout verifier (`verify-closeout.sh`) | Plain bash + git — works everywhere | Same | Same | Same | Same |
| Subagent dispatch | `Agent` tool / Task | Spawn separate `codex exec` runs | Headless CLI (read-only mode) or orchestrator thread | Cursor background agents | Separate sessions with the dispatch template as the prompt |
| Model routing | Model picker per subagent | `--model` flag | Resolve model ID from CLI/orchestrator catalog at run time | Model dropdown / `composer` | Whatever the tool exposes |

## The multi-file drift rule (`CLAUDE.md` / `AGENTS.md` / `GEMINI.md`)

If your team mixes agents (e.g., Claude Code, Codex, and Gemini/Antigravity), keep **every active instruction file** (`CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, etc.) **byte-identical** and enforce the **drift rule**: any governance edit updates all active files in the same commit. Copy one canonical file to the others rather than hand-editing each copy — "structurally parallel" drifts silently over time. Enforce it mechanically with `scripts/check-memory-index.sh --instruction-sync` (or pass `--instruction-files CLAUDE.md,AGENTS.md,GEMINI.md` to require the full set). `hooks/pre-commit` runs the same check on the staged files with `--staged`, and the CI example `templates/github/governance-checks.yml.template` runs it with `--ci`. Single-agent teams: keep one file, delete the rest.

## What degrades without hooks

[Codex hooks](https://developers.openai.com/codex/hooks/) include `SessionStart` and `PreToolUse`. Non-managed hooks require trust review. The bundled settings target Claude Code. Matching event names alone do not establish compatibility. The alternatives in the table describe AGF coverage only. For two of the guards there is an opt-in [adapter for Codex and Antigravity](hooks/native/README.md).

Local hooks cover particular events and can be missing, disabled or skipped. Use independent CI or runtime permissions for required controls. Without the supplied Claude Code hooks:

- **Destructive-write scan** → becomes a process gate: the REVIEW-ONLY dispatch pass and mass-mutation guardrails section in every dispatch. Weaker (relies on the agent following instructions) but the workflow is designed so a second agent checks the first.
- **Memory injection** → becomes a session ritual: instruction #1 in your agent file is "read `memory/MEMORY.md` and treat feedback entries as active rules." Works, but agents skip rituals under long context — re-state it in dispatch prompts.
- **Env redirect** → becomes documentation + `.gitignore`. Audit occasionally.

Rule of thumb: **every instruction-only gate needs a verification counterpart** (a script or a second-agent check) and test the check itself with a failing case.

## Dispatch prompts are agent-agnostic by design

The dispatch template (`templates/sprints/dispatch.md.template`) is a self-contained work order: mode, scope, commit discipline, guardrails, DoD, closeout format. It was used in production to hand identical work to Codex and Cursor interchangeably. When adapting, keep the `MODE: REVIEW-ONLY | EXECUTE` header verbatim — mode confusion is the highest-blast-radius handoff failure.
