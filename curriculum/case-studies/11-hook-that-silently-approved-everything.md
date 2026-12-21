# Case study 11: The safety hook that silently approved everything

**Incident class:** A guardrail script widened permissions instead of narrowing them, while a shell search bypassed a Read-only file check. · **Gate it birthed:** Silent-allow hook contract + `Read|Grep|Bash` secret guard — [pre-read-env-rewrite hook](../../hooks/pre-read-env-rewrite.sh), [test-env-guard.sh](../../scripts/test-env-guard.sh), [ADR-0013](../../docs/decisions/0013-secret-file-guard-and-hook-output.md)

## Timeline

- **First** — A project using an earlier copy of these rules had a secret leak from a repo-wide `grep` run inside a shell command. The secret guard (`hooks/pre-read-env-rewrite.sh`) only watched Claude Code's `Read` tool, so `Bash` and `Grep` calls walked right past it.
- **Then** — While testing a fix in a live Claude Code session, a second bug showed up: both PreToolUse hooks printed `{"decision":"approve"}` for every allowed tool call.
- **Then** — In Claude Code's hook protocol, returning `"approve"` does not mean "pass to the normal check" — it means "allow immediately and skip the user's permission prompt." A test `Read` of a file outside the project succeeded with **0 permission prompts** when the old hook was on, versus **1 denial** when the hook was removed.
- **Recovery** — Both hooks were changed to print **nothing** on allowed calls and only emit a structured `permissionDecision: "deny"` on blocks. The secret guard was expanded to `Read`, `Grep`, and `Bash` with 85 regression tests.

## What the hook said vs what reality did

**The hook said:** `{"decision":"approve"}` ("this call is not a `.env` read, carry on").

**Reality did:** Claude Code treated that output as explicit approval and skipped its own permission boundary on unrelated files outside the project. Meanwhile, a plain `grep -rn` in Bash read `.env` anyway because the hook only watched `Read`.

## Why the process missed it

1. **Hook outputs were written from intuition, not tested against the real permission prompt.** Printing `"approve"` sounds polite in JSON until you test what the host tool actually does with it.
2. **Guarding one tool leaves the other tools open.** Blocking `Read .env` stops accidental file reads, not `Grep` or `grep -rn` in `Bash`.
3. **Positive controls were missing.** Nobody tested an unrelated out-of-project read with hooks ON versus hooks OFF.

## The gate that now exists

- **Silent allow contract.** Every PreToolUse hook in [hooks/](../../hooks/) prints nothing when a call is allowed, letting the host tool's own permission prompt run normally. Blocks emit `hookSpecificOutput` with `permissionDecision: "deny"`.
- **Multi-tool secret guard.** [hooks/pre-read-env-rewrite.sh](../../hooks/pre-read-env-rewrite.sh) checks `Read`, `Grep`, and common `Bash` patterns (`cat .env`, recursive `grep`/`rg`, globs, `cd` before search), covered by [scripts/test-env-guard.sh](../../scripts/test-env-guard.sh).
- **Honest threat model.** Shell text checks are best effort (an agent that wants a secret can still write a one-line script). Real production secrets belong outside the project folder.

## Exercise

You add a PreToolUse hook that checks Bash commands for `rm -rf` and prints `{"decision":"approve"}` for everything else.

1. What happens when the agent tries to run a completely unrelated dangerous command (like `curl ... | sh` or reading `~/.ssh/id_rsa`)?
2. What is the one-line test (hooks ON vs OFF) that catches this bug immediately?
