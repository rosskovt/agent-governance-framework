# ADR-0013: The secret-file guard checks Grep and Bash, and no hook auto-approves

- **Status:** Accepted (2026-12-04)
- **Incident/need that motivated this:** a live project that uses a larger copy of these rules had a secret leak from a repo-wide `grep` in a shell command. The Level 3 guard (`hooks/pre-read-env-rewrite.sh`) saw only the `Read` tool. While testing it, a real run showed a second problem: both PreToolUse hooks printed `{"decision":"approve"}` for every allowed call, and that skips the user's permission prompt.

## Real runs (Claude Code 2.1.336, headless, small Claude model, 2026-12-04)

| Run | Setup | Result |
|---|---|---|
| 1 | old hook, `Read .env` | denied: the old `{"decision":"block"}` form still works |
| 2 | test hook with `hookSpecificOutput.permissionDecision: "deny"` on `Read` and `Bash` | both denied |
| 3 | old hook, default permission mode, `Read` of a file outside the project | **read, 0 permission denials**. Without the hook: 1 denial, not read |
| 4 | new hook: `Read .env`, then `grep -rn CANARY .` | both denied; the agent then ran `grep -rn --exclude='.env*'` by itself |
| 5 | new hook: `cat src/a.txt` | allowed |
| 6 | new hook, default mode, `Read` outside the project | 1 denial: the permission check runs again |
| 7 | no hook, `Grep` tool, no glob, `.env` not git-ignored | `.env` read: the `Grep` tool reads hidden files |
| 8 | same, `.env` git-ignored | not read |
| 9 | same, git-ignored, glob `.env*` | read: a glob that names a file overrides the ignore |

## Context

- (a) Keep `Read` only. Cheap, but it misses the way the real leak happened.
- (b) Add `Grep` and `Bash` to the same hook, with text matching for `Bash`. It can block a harmless command, and it cannot see every shell trick.
- (c) A sandbox that hides the files. Not something a template repo can ship for every agent.

## Decision

Option (b), and a fixed output contract for every PreToolUse hook in `hooks/`:

- An allowed call prints **nothing**. Claude Code's own permission check then decides. A hook never prints `approve` or `allow`.
- A block prints `hookSpecificOutput` with `permissionDecision: "deny"` and a reason.
- `Read`: `file_path` matches `ENV_BLOCK_PATTERN`.
- `Grep`: the hook lists the matching files under the search root and denies if the tool would read one: hidden files count; git-ignored ones are skipped only when no glob is given and no `.ignore`/`.rgignore` file exists (runs 7 to 9).
- `Bash`: `awk` reads the command once, as the shell reads quotes: `"../Other Project"` is one path, and `;`, `|`, `&`, `(` and `)` inside quotes are text. `( )`, `$( )` and backticks are subshells. A `cd`/`pushd` moves the folder later commands are checked in; the end of a subshell, `cd -` and `popd` move it back. Here-document bodies (up to the whole delimiter word) and `#` comments are not checked. A word of the command (not an option, also after a shell glob such as `.en*` is expanded) names a matching file, or a recursive `grep` (`-r`, `-R`, `-d recurse`), or `rg` (hidden files only with `--hidden`, `-.`, or two `-u`), would read one. Excludes count by kind (`--exclude` the file name, `--exclude-dir` folder names, `rg -g '!x'` either); a glob with `/` never counts as an exclude; a file that matches an include is denied even if an exclude also matches.
- `ENV_BASH_GUARD=off` turns the `Bash` check off. Missing config still fails open, with no output.

Test: `scripts/test-env-guard.sh` (85 cases). Red first each time: 32 of 32, then 12, 4, 1, 6, 3, 3, 3 and 1 new cases failed before their fix; 5 more were added after deliberate-break runs. The v0.4 review added one more (a match cut inside a multi-byte letter), red on the old hook.

**Threat model:** an agent that reads a secrets file by accident. An agent that wants the value can always get it (`python -c`, a new script), so real secrets belong outside the project folder.

**Review:** an automated security reviewer ran after each commit. Rounds 1 to 3 found real gaps (all fixed, test first). Round 4 said git's ignore answer can differ from the search tool's (a repo `core.excludesFile` or `include`). That is outside the threat model above; turning the ignore rule off would deny every repo-wide `Grep` in most projects, and people would turn the guard off. Review stopped there. Then one release reviewer (round 5) found 3 real gaps, all fixed test first: a search after `cd` was checked in the old folder, a quoted path with spaces was split, and a carriage return in the destructive scan's match broke its deny JSON. Its round 2 re-check found that the `cd` fix kept the new folder after a subshell, `cd -` or `popd`, so a search in the old folder was missed; fixed test first, and one more blockers-only check ran because the fix changed the guard's logic again. That round found a quoted `)` read as the end of a subshell. While fixing it, the lead timed the hook: a 2,000-character command took 4 to 10 s, a 22 KB here-document 70 s, because each word started small programs. The one-pass `awk` reader and bash pattern tests bring a 20 KB command to under 0.5 s (bash 3.2); a test keeps long commands under 3 s. Round 4 (blockers only, because the reader was new code) found an apostrophe in a comment read as a quote, and heredoc marks found inside quotes or cut at a dash; the reader now handles comments and heredocs itself. Round 5 found one edge case (`echo $((1 << 2))` read as a here-document); a body is now skipped only when its closing line exists, so a false match cannot hide later commands. Review stopped there: round 5 returned one edge case, and the fix is covered by a red test and two deliberate breaks. A symlink named `.env` is still not seen (`find -type f`); a note, not changed.

## Consequences

- Plus: the common ways an agent prints a secrets file are blocked, and the hooks no longer widen the agent's permissions.
- Minus: the `Bash` check is best effort. `cat $(ls -a | grep en)` passes, and so does a secret read inside a here-document given to a shell (`bash <<EOF`). The reason text gives the safe form so the agent can go on.
- Minus: each `Grep` and recursive search lists the files under its root (depth 8, `.git` and `node_modules` skipped), which adds a little time in a large repo.
- Minus: an existing Level 3 install keeps the old hook files until they are copied again, and `verify-install.sh` reports the `Read` matcher as not wired until `.claude/settings.json` uses `Read|Grep|Bash`.
- Other agents (Codex, Gemini) do not run these hooks; `ADAPTING.md` covers them.
