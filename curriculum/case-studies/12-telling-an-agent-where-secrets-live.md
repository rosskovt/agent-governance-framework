# Case study 12: Telling a blocked agent where the secrets live

**Incident class:** A helpful error message handed an agent the path to secret files, and the secret values ended up inside `.jsonl` session logs. · **Gate it birthed:** Safe-use hints (never secret paths) + log leak scanner — [secret-leak-scan.sh](../../scripts/secret-leak-scan.sh), [pre-read-env-rewrite hook](../../hooks/pre-read-env-rewrite.sh), [ADR-0017](../../docs/decisions/0017-secret-leak-scan-claim-check-usage-report.md)

## Timeline

- **First** — An earlier version of the secret guard blocked `.env` reads and printed a helpful redirect (`ENV_CANONICAL_HINT`) naming where the project's canonical secret file lived.
- **Then** — Because the agent now knew the exact path, it tried alternative commands to inspect the file and build commands by hand. Copies of secret values ended up stored in local `.jsonl` session logs — sometimes plain, sometimes JSON-escaped, sometimes base64-encoded inside a larger payload.
- **Then** — Rotating the leaked keys fixed the immediate exposure, but nobody had a way to check whether older or newer session logs still held secrets without risking printing them to stdout again.
- **Recovery** — The guard's deny message stopped naming secret file locations and switched to `ENV_SAFE_USE_HINT` (naming only safe wrapper commands). A standalone scanner was built to count secret hits in session logs without ever printing a secret value.

## What the setup said vs what reality did

**The setup said:** "Do not read that file; the real credentials live in `<canonical path>`."

**Reality did:** Telling a problem-solving agent where a credential lives is an invitation for it to work around the block. Once a value enters tool output or a command string, the harness persists it into session history on disk.

## Why the process missed it

1. **Deny messages acted like maps.** Naming the real secret file location gave the agent an exact target to reach via another tool.
2. **Session logs were never audited.** Secret scanners usually watch Git commits (`gitleaks`), not the local `.jsonl` transcripts saved by coding agents.
3. **Plain string grep misses encoded leaks.** Inside JSONL logs, values appear JSON-escaped or base64-encoded at arbitrary byte offsets.

## The gate that now exists

- **Safe-use hints only.** [hooks/pre-read-env-rewrite.sh](../../hooks/pre-read-env-rewrite.sh) reads `ENV_SAFE_USE_HINT` (telling the agent which safe CLI/script to call) and no longer reads `ENV_CANONICAL_HINT`.
- **Commit-time scanning.** [hooks/pre-commit](../../hooks/pre-commit) runs `gitleaks` on staged changes when installed ([ADR-0014](../../docs/decisions/0014-secret-scan-at-commit.md)).
- **Standalone session-log scanner.** [scripts/secret-leak-scan.sh](../../scripts/secret-leak-scan.sh) scans `.jsonl` logs against a `.env` file for plain, JSON-escaped, and unaligned base64 matches, feeds values over stdin (never in process arguments), and prints counts per file/key — never a secret value.

## Exercise

An agent needs to run a database migration script that requires `DATABASE_URL` from `.env`, and your hook blocks `Read .env`.

1. Write a **bad** deny message that leaks the file path and encourages workarounds.
2. Rewrite it as a **safe-use** deny message that lets the agent finish the task without ever seeing the value.
3. After rotating a leaked key, why is checking `git log` not enough?
