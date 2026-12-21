# Case study 14: Empty hooks passed the install verifier

**Incident class:** An installation verifier checked file existence instead of integrity, and later missed shell config lines that silently disabled guards. · **Gate it birthed:** Static integrity comparison + honest `RUNTIME NOT TESTED` verdict + config-safety checks — [verify-install.sh](../../scripts/verify-install.sh), [test-install-inspection.sh](../../scripts/test-install-inspection.sh), [test-install-settings.sh](../../scripts/test-install-settings.sh)

## Timeline

- **First** — All 16 local framework test scripts were green and the repo was almost published. A pre-release audit tested the install verifier inside a throwaway checkout.
- **Then** — The reviewer replaced both installed Git hooks with empty `exit 0` scripts and trimmed `AGENTS.md` to one line. `verify-install.sh` still printed `INSTALL VERIFIED`, and running it in Level 2 mode executed a target config file three times.
- **Then** — After switching the verifier to static (non-executing) inspection, two more review rounds broke the new static parser: first with non-plain shell lines in `.claude/hooks.config` (`unset KEY`, `KEY ='x'`, `true; KEY=''`), and then with plain `KEY=value` lines that still broke guards at runtime (`PATH=/nonexistent`, `UID=5`, `SCAN_EXEMPT_PATHS='.'`).
- **Recovery** — Release was delayed by a week across six adversarial review rounds. `verify-install.sh` now compares bundled scripts statically without executing target code, flags non-plain or shell-reserved config lines as `UNVERIFIED`, fails blanket exempt patterns like `.`, and explicitly prints `RUNTIME NOT TESTED`. Runtime blocking was separately verified in a live Claude Code session with hooks ON versus OFF.

## What the verifier said vs what reality did

**The verifier said:** `INSTALL VERIFIED` (the files exist and are executable).

**Reality did:** Both Git hooks were empty no-ops, or `.claude/hooks.config` had silently disabled the destructive-write guard. Any user reading `INSTALL VERIFIED` would assume protection was live.

## Why the process missed it

1. **Existence checks masqueraded as behavior checks.** Checking `test -x .git/hooks/pre-commit` proves a file is executable, not that it runs the shipped guard.
2. **Text parsers disagree with Bash.** Reading `.claude/hooks.config` with simple text rules missed that Bash `source` executes arbitrary statements (`unset`, `PATH=...`, CRLF/NUL tricks).
3. **No adversarial tamper tests existed.** Tests checked happy-path installs, not deliberate sabotage of hooks and settings.

## The gate that now exists

- **Static, non-executing inspection.** [scripts/verify-install.sh](../../scripts/verify-install.sh) compares installed AGF files against bundled copies and never sources target configs or runs target scripts during inspection.
- **Honest verdict labels.** Passing static checks print `STATIC INSTALL VERIFIED ...; RUNTIME NOT TESTED` so nobody mistakes file integrity for a live behavioral test.
- **Strict config checks.** Non-plain lines, CRLF/NUL bytes, and reserved shell names (`PATH`, `UID`, etc.) are flagged `UNVERIFIED` with line numbers (never printing secret values); blanket exempt patterns (`SCAN_EXEMPT_PATHS='.'` or `'.*'`) fail outright. Covered by [scripts/test-install-inspection.sh](../../scripts/test-install-inspection.sh) and [scripts/test-install-settings.sh](../../scripts/test-install-settings.sh).
- **ON vs. OFF runtime rule.** Never trust a hook until you watch it block a real failing case with hooks ON and allow that same synthetic case through with hooks OFF.

## Exercise

Your CI or setup script checks `[ -x .git/hooks/pre-commit ] && echo "OK"`.

1. Name two ways a broken or bypassed hook still prints `OK`.
2. Why does testing a Claude Code hook ONLY with hooks ON fail to prove the hook caused the block?
