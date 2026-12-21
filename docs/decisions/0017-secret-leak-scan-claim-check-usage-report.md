# ADR-0017: Measure secret leaks and file use; check that "enforced" claims are true

- **Status:** Accepted (2026-12-11)
- **Incident/need that motivated this:** agent session logs can end up holding a copy of a secret, in plain text or encoded inside a command. Replacing the secret does not fix the cause: when instructions or a hook message tell agents where secrets live, agents read them and build commands by hand. Without a measure, such a leak is found only by chance. Two more gaps of the same kind: docs can call a rule enforced when nothing runs it (a check that only runs for an unrelated folder, a guard that exits 0 with no input, a style rule with no lint), and nobody can say which skills and docs agents ever open.

## Decision

1. **`scripts/secret-leak-scan.sh --secrets <dotenv> <logs>`** counts, per log file and per key, how often each secret value appears: as is, JSON-escaped (session logs are JSON lines), and base64-encoded at any of the three byte offsets inside a larger blob. It parses the dotenv file without running it, skips values shorter than 8 characters (named, not searched), and never prints a value or an encoding of one. Values reach `grep` on stdin, never in a process's arguments; the tests check stdout, stderr and the arguments of every `grep` call. It is a measure like `trace-check.sh` (ADR-0016): exit 0 when it scanned, hits or not. A companion script, not a `trace-check.sh` rule: it needs a secrets file, and its unit is a count per file, not a pass per session.
2. **`scripts/check-enforcement-claims.sh`**, run by `verify-framework.sh` (section 7), finds lines in tracked `.md` and `.template` files that claim a script or hook enforces a rule (the phrases "enforced by", "enforced with", "enforce it with"). The line must name a file, the file must exist, and a shipped hook (`hooks/`) or CI example (`templates/github/*.yml.template`) must run it in a line that is not a comment or a printed message; a hook file itself counts. A failing line is reworded to the truth (for example "checked by ... at closeout"), never deleted to pass. `CHANGELOG.md` is history and is not scanned.
3. **`scripts/usage-report.sh --root <repo> <logs>`** counts, from Claude Code session logs, how often agents named each skill, rule, doc, memory and template file in a tool call (Read, Grep, Bash, Skill), and lists the files nobody opened. Text the agent or the user only wrote does not count, nor tool results. Root instruction files load on their own and are not counted. It is a cheap stand-in for an ablation eval: a file nobody opens in a month of sessions is a candidate to cut or to point to from a place agents do read.
4. Like the ADR-0016 scripts, items 1 and 3 run from an AGF checkout and are not installed into projects.

## Consequences

- Plus: a leak can be counted on real logs after every change to the hooks, the instructions or a helper, instead of found by chance; the scan never adds a copy of the secret to its own output.
- Plus: an "enforced" line in the docs can no longer drift from what the hooks run. The rule found real cases in AGF itself.
- Plus: file-use counts give a signal for cutting text, which AGF's "no preachy lines" rule asks for but could not measure.
- Minus: the leak scan matches exact text. A value that was URL-encoded, split across lines, hex-encoded or only partly copied is missed; base64 at the very start or end of a value loses a few characters of the match, so values shorter than about 12 characters are found in base64 only when they are aligned.
- Minus: the claim check reads one phrase family ("enforced by/with", "enforce it with"). Other words ("guarded by", "blocked by") are not checked yet. A hook that names a script only inside a string that is never run (for example a variable that is never called) still counts.
- Minus: the usage report counts a named path even when the command failed, and a path inside a long command counts as opened. It does not see files that a hook injects at session start.
- Minus: only the Claude Code log format, as in ADR-0016.
