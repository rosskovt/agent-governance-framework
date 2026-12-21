# ADR-0011: `install.sh --update-rules` replaces an old, unedited section

- **Status:** Accepted (2026-12-03)
- **Incident/need that motivated this:** a project that installed v0.2.0 kept the old Level 2 section after v0.6.0 changed it, because `install.sh` skips a section that exists (ADR-0007 lists this as a minus). Without a way to tell an old section from an edited one, a safe replace was not possible.

## Context

- (a) Always replace on a second run. It breaks the promise that nothing of the user's is overwritten.
- (b) A checksum or version inside the marker. Sections that are already installed do not have it.
- (c) A list of the hashes of every released section text. It works for installs that exist today and needs no change in user files.

## Decision

Option (c), opt-in.

1. `templates/instructions/known-sections.txt` has one line per released section text: `<level> <git hash-object> <first version>`. A line is never removed. The section text runs from the start marker to the end marker, without CR.
2. The section equals the current template: skipped, as before.
3. The section is listed for its level and is not the current one: a NOTE by default; `--update-rules` replaces it. Bytes outside the section and the file mode stay.
4. The section is not listed: the user edited it. It is never changed. With `--update-rules` the run says `REFUSED`, goes on with the other files and exits 1.
5. No list, no git, or a hash that is listed only for another level: treated as edited.
6. `--level 0 --update-rules` is a usage error (exit 2). `--force` never changes a section. A symlink, a damaged section and a file without the `agf:levels` marker behave as before.
7. A file with CRLF line ends is refused, so line ends are never mixed. A file with a NUL byte is refused, because `awk` can cut a line there. If the file changes while the new one is built, the run stops and keeps the user's file.
8. Other files (`scripts/verify-closeout.sh`, the templates) are not updated. The run says so once.

`scripts/verify-framework.sh` fails when a current template is not in the list, so a release cannot forget the line.

## Test results (2026-12-03)

- `scripts/test-update-rules.sh` (rules 2 to 8) and `scripts/test-known-sections.sh` (the release check).
- 16 deliberate breaks in `install.sh`, one at a time: all 16 make a test fail. In the first version of the tests 2 were not caught (file mode, wrong level); both tests were fixed.
- Review found two things that the tests had missed: a file larger than a pipe buffer (about 21 to 64 KB and up) stopped the run with exit 141, and a file with a NUL byte or a save during the update could lose text. Each has a test now. A later round found that a save just before the snapshot could still pass; the checks now run again on the snapshot.
- Review: two reviewers from other model families, two rounds each. All findings were fixed with a test first. The last round found only a save in a window of a few milliseconds; after that fix the review stopped, and the lead checked it with the deliberate breaks.
- A project installed from the real v0.2.0 tree at Levels 0 to 3, with one line added by the user: the plain run changed nothing in `CLAUDE.md` and printed the NOTE; `--update-rules` replaced the Level 2 section in `CLAUDE.md` and `AGENTS.md` and kept the user's line.
- Not tested: Windows, and a project that uses the SHA-256 object format (there the hash is not in the list, so the section counts as edited).

## Consequences

- (+) An old install can get new rules with one command, and an edited section is safe.
- (−) The release process has one more file. The check makes a missing line fail.
- (−) A save in the short time between the last compare and the final `mv` can still be lost, as in the first insert (ADR-0007).
- (−) One changed character in a section is enough to need the by-hand step.
- (−) Rules can be newer than the scripts they name, because only the section is updated.
- Reopen when: users need the other installed files updated too, or the list grows hard to read.
