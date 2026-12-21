# ADR-0001: Ship as a standalone template repo, not a plugin

- **Status:** Accepted (2026-07-06)
- **Incident/need that motivated this:** Framework must be teachable to people who don't use Claude Code, and readable as learning material — not just installable.

## Context

The governance machinery could ship as (a) a Claude Code plugin (skills + hooks + slash commands, one-command install), (b) a docs folder inside the source project, or (c) a standalone template repo with copy-in files.

## Decision

Standalone template repo. Users clone it, read the curriculum, and copy files into their project (manually or via `install.sh`).

## Consequences

- (+) Works for Codex/Cursor/any-agent users; the files are plain markdown + bash.
- (+) The repo doubles as teaching material — you can read a hook before trusting it.
- (+) No coupling to plugin API churn.
- (−) No auto-update path; adopters vendor the files and own them. Mitigated by keeping files small and self-contained.
- (−) Install is copy-based; `install.sh` must never overwrite existing files without `--force`.

## Relitigation notes

A plugin wrapper can be added later on top of this repo (repo stays source of truth). Revisit if >50% of adopters are Claude Code-only and ask for one-command install.
