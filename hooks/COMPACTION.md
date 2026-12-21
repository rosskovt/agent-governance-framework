# Ceiling-based auto-compaction (handoff → compact → resume)

The nudge is off by default. When `HANDOFF_TOKEN_THRESHOLD` is a positive
number it asks for a handoff at that size. If the agent then finishes, nothing
else happens. If it keeps working, Claude Code compacts the context
automatically near the ceiling, and the two compaction hooks make the agent
pick up from the handoff alone:

1. `session-handoff-nudge.sh` (off by default; set a positive
   `HANDOFF_TOKEN_THRESHOLD`) — "write a complete handoff".
2. `pre-compact-snapshot.sh` — snapshot file + summary instructions.
3. Claude Code replaces the conversation with a summary.
4. `post-compact-resume.sh` — "read the handoff and the snapshot, continue".

**Claude Code has its own default since 2.1.334:** auto-compaction near 400k on most 1M-context
models. The [official docs](https://code.claude.com/docs/en/model-config#set-the-auto-compact-window)
say it runs at about 367k (one session here compacted at 375,012), and later in some cases. If you
turn the nudge on, set `HANDOFF_TOKEN_THRESHOLD` below that point: 300000 on a 1M-context model,
about 120000 on a 200k one. Keep it below the size at which Claude Code compacts.

**Our own ceiling is optional and off by default.** Without it the hooks stay passive and act on any
compaction that happens anyway (Claude Code's default, manual `/compact`, idle compaction, the model
limit). Turn it on only to move the trigger: set it for all sessions in settings, or for one session
with the env var.

The ceiling is the `autoCompactWindow` key in `.claude/settings.json` (or the
`CLAUDE_CODE_AUTO_COMPACT_WINDOW` env var). Know three things about it:

- **The key and the env var are read at session start.** Changing them mid-session
  (a hook, or the agent, rewriting settings) does not move the trigger. Restart to
  apply them. The user can move it in a running session with `/autocompact <size>`,
  unless the env var or a higher-priority settings scope sets the window.
- **The trigger is the window minus a harness reserve**, not the window
  itself. Measured with Claude Code 2.1.325: see
  [the calibration table](#calibration) below.
- **Agent-triggered compaction is not supported.** The agent cannot choose the
  moment; the window decides. Do not build on it.

A window larger than the model's context (600000 on a 200k model) does not
error; the model's own limit applies (smoke-tested headless on a 200k-context
Haiku: task done, no error, no compaction).

Where the snapshot goes: `<HANDOFF_DIR>/.compact-snapshot-<session_id>.md`.
With no `HANDOFF_DIR` key and neither `handoffs/` nor `docs/handoffs/` on disk,
it goes to `${TMPDIR:-/tmp}/claude-compact-snapshots/` instead, so a project
without handoffs never gets a new folder. After compaction Claude Code also
re-attaches the files read most recently, so the context right after a
compaction is the summary plus those files, not the summary alone.

## Calibration

Measured headless (`claude -p`, Claude Code 2.1.325, a Haiku model with a 1M
context window, so the window — not the model — set the trigger). The context size at each compaction is `compactMetadata.preTokens` on
the `compact_boundary` line of the transcript; the bracket's lower end is the
largest turn that did *not* compact.

| `autoCompactWindow` | Compaction fired at | Did not fire at | Reserve (window − trigger) |
|---|---|---|---|
| 100000 | 68,012 and 67,914 | 67,760 | ~32k |
| 150000 | 116,235 | 113,415 | ~34–37k |

Plan with a reserve of about 33k: `600000` compacts near 565k. For a different trigger, set the
window to the trigger you want plus ~33k. The reserve belongs to the harness
and can change between Claude Code versions — re-measure after upgrades.
Not measured: a 1M-context model at the real 600k ceiling.

Wiring: [settings.snippet.json](settings.snippet.json). Self-tests 24-27: [README.md](README.md#pre-compact-snapshotsh--post-compact-resumesh).

## End-to-end results (headless, window 100000, nudge at 40000)

| Run | Handoff written | Compactions / resumes | Result |
|---|---|---|---|
| 20 files, nudge on | yes | 4 / 4 | all 20 answers right, `DONE` |
| 20 files, nudge on, model ignored the nudge | no | 5 / 5 | all 20 answers right, `DONE` (snapshot + git path) |
| 14 files, no nudge | no | 3 / 3 | all 14 answers right, `DONE` |

The nudge is advice: one run in two, the model did not write the handoff. The
snapshot path is what makes that case safe. Not tested: the desktop app, and a
1M-context model at the real 600k ceiling.
