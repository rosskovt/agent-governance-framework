# ADR-0014: `pre-commit` scans every commit for secrets

- **Status:** Accepted (2026-12-04)
- **Incident/need that motivated this:** real credentials can reach Git history even when a text rule forbids it. Removing them later means a history scan and new credentials. A staged scan at commit time stops the next one before it is in history.

## Context

- (a) A text rule only ("never commit secrets"). An agent or a person can still miss it.
- (b) A scan in CI. It runs after the secret is in a pushed commit.
- (c) A scan in `pre-commit`, with an external scanner. Fast, local, before history.

## Decision

Option (c), with gitleaks, and it stays optional:

- The scan runs for every commit, also docs-only commits and also without `hooks.config`.
- No gitleaks installed: one warning line, the commit goes on (the hook fails open, like the rest of it). AGF ships no binary and adds no dependency.
- `PRECOMMIT_SECRET_SCAN=off` turns it off; `PRECOMMIT_SECRET_SCAN_BIN` names the only binary to use; `.gitleaks.toml` at the repo root is passed as `--config`.
- `hooks/README.md` gives the one-time history scan and the allowlist steps. Its `.gitleaks.toml` example starts with `[extend] useDefault = true`: a config without it replaces all built-in rules, and the scan then finds nothing (found in review, real gitleaks 8.30.1; `scripts/test-secret-scan-real.sh` case n uses the README example).

Built by a low-cost lane in a Codex `/goal` loop (ADR-0012 run 12): 13 cases (a to m), red first (12 failed); review added case n. Cases a to l use fake scanners (`scripts/test-secret-scan.sh`); m and n run the real gitleaks (`scripts/test-secret-scan-real.sh`).

## Consequences

- Plus: a real key in a staged file stops the commit.
- Minus: false alarms. Fake test keys, test secrets and commit SHAs can need allowlist entries. Each one blocks a commit until the allowlist changes.
- Minus: a scanner error also blocks the commit, with the "possible secret" message.
- Minus: old secrets already in history are not seen; the README's history scan covers that once.
