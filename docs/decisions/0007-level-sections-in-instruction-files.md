# ADR-0007: Level rules as marked sections in the instruction files

- **Status:** Accepted (2026-12-02)
- **Incident/need that motivated this:** an inspection of a fresh Beginner install found 4 groups of references to files that Beginner does not install (the quality-gates spec and the sprint-plan paths, the memory folder and its checker script, the skill paths under `.claude/skills/`, and the placeholder paths in `SPRINT_STATE.md` that read like real files, such as "none yet"). A Beginner agent was told to read and update files that the install never created.

## Context

The instruction file was one full template for every level. A Beginner install copied the Level 3 rule set, so the first file a new user read pointed at hooks, skills and scripts that were not there. Options: (a) one full template for all levels, (b) a separate full template per level, (c) marked sections added per level.

- (a) A Beginner install reads at Level 3 and names missing files, or a Level 3 install loses rules it needs. The file cannot be both short and complete.
- (b) `install.sh` writes a full file only when no file exists. A user who has filled the Beginner file, or uses their own file, cannot be upgraded without overwriting their text.
- (c) The Beginner file names only Beginner files. Each later level inserts its own marked section above a last-line marker. The user's text outside the section stays as written.

## Decision

Option (c).

1. `templates/CLAUDE.md.template` and `templates/AGENTS.md.template` hold only what Beginner installs. Their last line is a marker comment that starts with `<!-- agf:levels` and tells later levels to add their rules above it.
2. `templates/instructions/level-N.md.template` holds one section per level, between `<!-- agf:level-N -->` and `<!-- /agf:level-N -->`, with no placeholders.
   - Level 1: quality gates link, plans in `docs/sprints/`, backlog scripts, review-first dispatch.
   - Level 2: RED/GREEN commits, closeout verifier, a 3-skill table.
   - Level 3: the `@.claude/rules/session-handoff.md` line, project memory, instruction sync, worktree preflight, a 4-skill table.
3. `scripts/install.sh --level N` (N = 1, 2, 3) inserts the section above the first marker line in `CLAUDE.md`, `AGENTS.md` and `GEMINI.md`, and prints `updated: <file> (level N rules added)`. A file without the marker is never changed, and the run prints a NOTE with the section file's path. A second run of the same level adds nothing.
4. `scripts/verify-install.sh` checks the sections only in files that have the marker.
5. `templates/SPRINT_STATE.md.template` keeps only `{{SHORT_SHA}}`, `{{YYYY-MM-DD}}` and `{{BRANCH}}`. `deployed_sha` and `deployed_date` start as "none yet", and `get.sh` no longer fills the removed placeholders. `product_code_sha` is the tip of the branch named in `default_branch`, not of the current checkout.

## Test results (2026-12-02)

- `scripts/test-levels.sh` (new), `scripts/test-get.sh`, `scripts/test-gates.sh`: pass on macOS bash 3.2 and Debian bookworm bash 5.2. They check every path named in the live files after Beginner and after Levels 1, 2 and 3, re-runs, own and symlinked files, and damaged sections.
- Cold runs, a Haiku model, same setup as ADR-0005 and ADR-0006 (local copy of the export instead of the public URL). Three batches, 28 of 28 end with `INSTALL VERIFIED` on the lead's own re-run, 0 dangling paths, no commit by the agent, source files untouched. Final text of each prompt: one-line prompt 2 of 2, Beginner 2 of 2, Intermediate 2 of 2, Advanced 2 of 2, Beginner then Intermediate 2 of 2. 0.5 to 1.8 minutes and $0.010 to $0.029 per run.
- The first batch showed that the Intermediate prompt left 12 `TBD`s from an unfilled Beginner install; the prompt now fills them. In the last batch 4 of 8 runs left 1 to 3 `TBD`s for facts the agent could not see in the toy repo, which the prompt allows.
- Review by two model families (GPT and Gemini, read-only). Round 1: one approved with 5 notes, one blocked with 8 findings. 6 were fixed, 1 was disproved by a run on bash 5.2 (`&` in a name), 1 was kept on purpose (the Advanced prompt adds one handoff line to an unmarked file, and says so). Round 2: one approved, one blocked on 2 prompt texts (SHA of a branch that exists only on the remote, and an unclear one-line rule), both fixed.
- Not tested: the real public `curl`, Windows, Codex and Cursor on these prompts.

## Consequences

- (+) A Beginner install names only files that exist after the install.
- (+) Each level's rules live in one section, so they can be reviewed and changed on their own.
- (+) Instruction files made by hand, or by v0.1.0, are left untouched.
- (−) `install.sh` now edits a file the user has. It only inserts at the marker line and prints a NOTE for any file it cannot edit.
- (−) v0.1.0 files and the user's own instruction files need a by-hand step. Paste the section file's contents into the file.
- (−) An existing section is skipped, so a later change to a section is not applied to an install that already has it. Replacing that text stays a by-hand step. (Since ADR-0011: `--update-rules` replaces it when the user did not edit it.)
- Reopen when: a level's rules need to change in files already installed, the marker line proves unreliable, or the instruction files grow too long for one section per level.
