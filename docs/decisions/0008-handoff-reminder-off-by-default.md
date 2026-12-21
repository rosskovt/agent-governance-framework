# ADR-0008: The handoff reminder is optional and off by default

- **Status:** Accepted (2026-12-02)
- **Incident/need that motivated this:** every Level 3 install used to get the handoff reminder at 300000 tokens. Claude Code now compacts on its own at about 367k on most 1M-context models, and the two compaction hooks keep the same session going. A reminder that fires by default adds noise for users who never write handoffs, while the standing rule already asks for one at a major milestone.

## Context

Long sessions still degrade, and a handoff file is still useful for a new session, another agent, or a person. The standing rule keeps "write a handoff at a major milestone" as its first trigger. The context reminder becomes a second, optional trigger.

Claude Code compacts automatically at about 367k on most 1M-context models (official docs, since 2.1.334; one session here compacted at 375,012). The framework's `pre-compact-snapshot.sh` and `post-compact-resume.sh` run on that compaction, so the session continues from the snapshot and the handoff without a new session.

Options:

- (a) Keep the reminder on by default at 300000.
  - (+) Every user gets the reminder before compaction without any setup.
  - (−) It fires in projects that do not use handoffs, and the agent spends a turn on a file nobody reads.
  - (−) The default ties the framework to one guessed context size.
- (b) Make the reminder optional, off by default, and keep it installed and wired (chosen by the owner).
  - (+) Users who want the earlier reminder turn it on with one number.
  - (+) The default stays silent, so automatic compaction remains the only default behavior.
  - (−) Users who relied on the old default stop seeing the reminder until they set a number.
- (c) Remove the reminder and its wiring.
  - (+) One less hook to install, test and explain.
  - (−) Loses the only prompt to write a handoff before compaction; the snapshot hook cannot ask for one.
  - (−) Users who want an early reminder would have to rebuild it.

## Decision

Option (b).

1. `session-handoff-nudge.sh` stays installed and wired in `hooks/settings.snippet.json` (unchanged).
2. `HANDOFF_TOKEN_THRESHOLD` unset, empty, 0 or non-numeric means off: exit 0, no output, no marker file. `00` is 0. A number of 10 or more digits is off too: it is no real size and can overflow the shell. A positive whole number of up to 9 digits turns the nudge on and keeps the previous behavior.
3. `hooks/hooks.config.example` ships `HANDOFF_TOKEN_THRESHOLD=0`, with the guidance to set 300000 on a 1M-context model or about 120000 on a 200k one, below the size at which Claude Code compacts.
4. The handoff rule puts the milestone first and the reminder second, marked "only if it is turned on".
5. An existing config with a number above 0 (up to 9 digits) stays on. No migration is needed.

## Consequences

- (+) A fresh install is silent: automatic compaction is the only default behavior.
- (+) Turning the reminder on is one line in `.claude/hooks.config`.
- (+) The milestone trigger works with the reminder off.
- (−) Users who relied on the old 300000 default get no reminder until they set it.
- (−) The rule and the config now carry an extra concept: two triggers, one of them conditional.
- (−) A typo such as `300k` is non-numeric and silently leaves the nudge off; the example shows a plain number.
- Reopen when: Claude Code stops compacting on its own or the compaction hooks stop preserving the session; the reminder becomes useful enough that most users set it; or the threshold needs a shared default again.
