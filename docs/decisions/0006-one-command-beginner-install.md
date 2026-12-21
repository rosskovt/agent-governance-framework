# ADR-0006: One-command Beginner install and a short README

- **Status:** Accepted (2026-12-01)
- **Incident/need that motivated this:** first readers of v0.1.0 said the repo was too hard to get into. The README opened with a clone, four levels and six manual steps; the Beginner prompt was 60 lines. A builder who lands from a social post leaves before trying it.

## Context

ADR-0005 made install possible for an agent, but the first screen still asked the reader to choose a level, clone, and read. Options: (a) keep the long prompts and only shorten the README, (b) a one-line agent prompt only, with the agent cloning and running `install.sh`, (c) a `get.sh` script that does the whole Beginner install with zero questions, plus a one-line agent prompt that runs it and then fills the blanks that need judgment.

## Decision

Option (c).

1. `get.sh` at the repo root, run as `curl -fsSL <raw URL at the tag>/get.sh | bash`. It downloads the framework at the pinned tag (a tarball, no git clone) into a temp folder that it removes, runs `install.sh --level 0`, keeps `CLAUDE.md`, `AGENTS.md` or both by what the project already has, fills what it can detect (name, branch, test/lint/build/typecheck commands, stack) and writes `TBD` for the rest, then runs `verify-install.sh`. It never overwrites, never commits, refuses outside a git repo or in `$HOME`, and changes only files it just created. `--dry-run` and `--check` exist. All code sits in functions and runs from the last line, so a cut-off download runs nothing.
2. The README first screen is a 2-sentence pitch, the one-line agent prompt (A), the one command (B), what changes and how to undo it. Everything else moved to `docs/GUIDE.md`; the curriculum, case studies, hooks and long prompts stay as they are.
3. Proof: `scripts/test-get.sh` runs `get.sh` piped through bash against throwaway projects (empty, Node, Python, Go, an existing `CLAUDE.md`, a re-run, `--dry-run`, no git repo) on every bash it finds.

## Test results (2026-12-01)

- `scripts/test-get.sh`: all checks pass on macOS bash 3.2 and on Debian bookworm bash 5.2 (Docker), and again from a tree made by `scripts/export-public.sh HEAD <scratch> --tag v0.2.0`.
- One-line agent prompt (A), two cold runs with Claude Code, a Haiku model (`claude -p`, `--setting-sources project,local --strict-mcp-config`), on a fresh repo holding `app.py`, `test_app.py` and one commit. The `curl` part was replaced by `AGF_SOURCE=<export> bash <export>/get.sh`, because the tag is not public yet. Both runs: `INSTALL VERIFIED` on the lead's own re-run, 0 `TBD` left, `CLAUDE.md` and `AGENTS.md` identical, test command filled as `python3 -m unittest`, no commit, `app.py` untouched. 0.9 minutes and $0.015 per run.
- After review round 1 changed the prompt text ("fill only files marked added, change no other file"), two more cold runs with the final text, same setup: both `INSTALL VERIFIED` on the lead's re-run, 0 `TBD`, files identical, no commit, `app.py` untouched; 0.6 and 0.7 minutes, $0.010 and $0.014.
- Review: round 1 by two reviewers from other model families (GPT and Gemini, read-only). One blocked with 10 findings; 8 were fixed with a test each, 2 were judged edge cases (a file created by another process during the 1-second run; a symlinked `docs/` is now refused instead). Ban-list allowlist negative tests: another owner, a secret-shaped owner, the private `-dev` repo, and another banned term on the same line all still fail; no `AGF_URL` line allows nothing. Round 2 (blockers-only re-check, same reviewer): 4 smaller findings, all fixed: the whole script is now one `{ ... }` block (a cut right after `set` used to print every shell variable; the test now cuts at 197 points), npm scripts are read with `node` when present, the README says "up to 7 files", and the read-first command uses `mktemp`. No round 3 on that pass. A later cross-model review of the merged release (2026-12-01) found 5 more blockers, fixed by three implementation lanes and checked by the lead: `curl | bash` exits 0 when the download fails (now download to a temp file, then run); a plain file named `docs` left a half install (now a check before any write, plus rollback); a kept instruction file trapped prompt A (prompt now allows the one hint line; `GEMINI.md` gets the hint); the gates trusted the candidate's own `AGF_URL` and passed on a `grep` error (now a fixed URL and fail closed, with `scripts/test-gates.sh`); the long prompts reused a fixed temp path (now `mktemp -d` and a required clone).
- Later rounds on the same release: round 4 made the sanitization scans locale-safe and checked every ban-list entry on its own; round 4b refused non-ASCII ban-list entries and a directory in place of the verifier script. Round 5 approved by both reviewers. The Beginner file cleanup that followed is in [ADR-0007](0007-level-sections-in-instruction-files.md).
- Not tested yet: the real `curl` from the public tag (rerun once after the tag is pushed), Codex and Cursor on prompt A, Windows.

## Consequences

- (+) A reader can try the framework in one paste, and an agent only has to do the judgment part (fill `TBD`).
- (+) Detection runs in plain bash, so the same file works on macOS bash 3.2 and Linux bash 5.
- (−) `curl | bash` asks for trust. Mitigation: pinned tag, short readable script, no sudo, writes only in the current folder, and the README shows a read-first variant.
- (−) Only Beginner has the one-command path. Intermediate and Advanced still use the long prompts, because they change git config and Claude Code settings that need the user's consent.
- (−) A project with its own `CLAUDE.md` keeps it unchanged, so the check fails until the user adds the "Read SPRINT_STATE.md first" line; `get.sh` prints that line.
- Reopen when: the tag URL changes, a user reports a failed one-command install, or a level above Beginner gets the same path.
