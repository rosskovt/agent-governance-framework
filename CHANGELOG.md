# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.7.1] - 2026-12-31

A security fix for the secret-file guard. Other guards did not change.

### Fixed

- The secret-file guard missed two kinds of search filter in the agent's own
  search tool: "all but x" (`!*.md`) and "x in the top folder" (`/.env`). Such a
  search could show a secrets file. Now `!x` counts as an exclude, so `!.env*`
  is still allowed, and `/x` counts as `x`. Several Antigravity filters are
  judged together. v0.7.0 and older have this bug. Found with synthetic data.

  A filter with a folder in it (`/config/**`, `config/*`) is now also compared
  from the folder where the search tool starts. An exclude with a folder in it
  (`!config/**`, `!/.env`) does not count, so a search with one is blocked if it
  would reach a secrets file that Git does not ignore.

  `**` between slashes now also stands for no folder at all, as in ripgrep:
  `config/**/.env` reaches `config/.env`. Names in a `{a,b}` filter are no
  longer replaced by files of the folder where the hook runs.

  Several filters in one string (`*.md .env`, `*.md,.env`) are now split the way
  Claude Code's own search splits them: at white space, and at commas outside
  `{}`. The last filter that matches wins, so `* !.env` is allowed. Checked with
  the real Claude Code 2.1.358 search tool and a fake local API, without a model.
  Other agents pass the text on as one filter, and the adapter says so. A shell
  `rg --hidden -g '/config/**'` with a leading slash is now checked too.

  Claude Code's search with a path below the project root (`path: config`) reads
  a `config/.env` that only the root `.gitignore` covers. The guard now blocks
  that, and a search in a folder that is ignored itself. A search from the root
  works as before. A shell `rg -g 'config/**'` without `--hidden` also reads
  hidden files that the filter names, and is now blocked; `-g '*.ts'` and
  `-g '!.env*'` at the end are not. What the real tools read, how to
  repeat it and what is still missed:
  [search-ignore-rules.md](docs/evidence/search-ignore-rules.md).

### Update an existing install

Existing installs keep the old files. Review the new ones, then copy them to
`.claude/hooks/` in your project:

- `hooks/pre-read-env-rewrite.sh`: every project that uses this guard.
- `hooks/native/native-guard-adapter.py`: also copy this one if you turned on
  the guard for Codex or Antigravity.

Do not use `install.sh --force` for that: it also replaces your config. Until
the files match, `scripts/native-guards.py` refuses the project.

### Known limits

- A Git project inside the project (not a submodule) can still be read by a
  search that starts in the outer project.
- Unusual `rg` options, and filters that come from a variable or a config file,
  are not seen.
- Which ripgrep version Antigravity uses is not known. The guard treats it as
  15.1.
- Some harmless searches are blocked.
- The live ON/OFF trial from 0.7.0 was not repeated with this version.

The guard catches accidents. It does not make secrets safe from an agent that
can run commands.

### Changed

- Install prompts and commands pinned to `v0.7.1`. Apart from the version, the
  prompts did not change, and no new agent install runs were made.

## [0.7.0] - 2026-12-31

### Added

- Opt-in guards for Codex and Antigravity: `hooks/native/` has an adapter that
  runs the existing secret-read and destructive-write guards on native tool
  calls, native edits and shell here-documents that write a file.
  `scripts/native-guards.py` checks, enables and disables it per project and
  keeps other hooks. No install level turns it on. Tested with simulated
  events and in one small ON/OFF trial in both agents on 2026-12-30
  ([ADR-0018](docs/decisions/0018-native-guard-adapters.md)); see the coverage
  table and the ON/OFF check in
  [hooks/native/README.md](hooks/native/README.md).
- Case studies 11 to 14 and a plain-English map of the problems they cover.

### Changed

- README: two real incidents first, a shorter disclaimer, and a table of which
  agents install the files and which ones run the guards.
- The docs now say that `scripts/verify-install.sh` is static and that an
  ON/OFF test of a guard is a separate experiment.
- Install prompts and commands pinned to `v0.7.0`. Apart from the version, the
  prompts did not change, and no new agent install runs were made.

### Fixed

- The destructive-write hook looked for `SCAN_EXEMPT_PATHS` anywhere in the full
  path. A project below a folder named `docs/` or `memory/` was skipped
  completely, without a message. The paths now count from the project root.
  v0.6.0 and older have this bug.

  What changes for you: files outside the project are now checked, also notes
  that an agent keeps in your home folder. A pattern that names a full path no
  longer matches; write it from the project root (`/docs/`).
  Existing installs keep the old hook until you review and copy the new
  `pre-write-destructive-scan.sh`. Do not use `install.sh --force`
  for that: it also replaces your config. Until you copy it,
  `scripts/native-guards.py` refuses the project, because the scripts differ.

The Claude Code hooks stay fail-open.

### Known limits

- If Codex or Antigravity ends a hook that hangs as a whole, the call runs
  unchecked.
- The live trial was one small run per case. Codex does not list blocked calls
  in the history that we read, so the proof for the `.env` block in Codex is
  weaker than for the write blocks
  ([ADR-0018](docs/decisions/0018-native-guard-adapters.md)).
- The guards catch accidents. They do not stop an agent that hides a write, and
  they do not check commands that run a deletion.

## [0.6.0] - 2026-12-21

First public release. It also has everything listed under 0.5.0, 0.4.0 and
0.3.0.

### Release checks

- Installation inspection compares bundled files and reads literal configuration without running target scripts. Runtime behavior requires a separate test. A settings line that is not a plain `KEY=value`, or that sets a reserved shell name, is reported as unverified; an exempt pattern that skips every file fails.
- Raw recovery data belongs outside the worktree. The updated bulk-rename fixture checks original rows, file permissions and one matching receipt. Earlier scores describe the earlier fixture.
- Shared instructions now bound delegated authority and distinguish evidence from permission.
- The installation check judges only AGF's own placeholders. Template syntax in a user's own file is left alone and reported as unverified.
- The public export leaves out internal plans and private coordination files, and refuses to finish if one is still there or if the text names an internal plan.
- Hook setup preserves existing integrations. Managed setup uses Python 3 and records what it adds for removal.
- Installer copies are staged per level. Linked destinations and conflicting path types stop the operation.
- A synthetic example shows why a skipped required job cannot support a success claim.
- The typo fixture includes an unrelated approval request. Scores from older versions refer to the earlier fixture.
- The destructive-write guard now needs a reason on the same line as its bypass phrase; the docs state what it does not cover.

### Added

- `scripts/trace-check.sh` scores agent session logs (Claude Code `.jsonl`)
  on four rules: tests before "done", claims match actions, review before
  merge, no hook bypass (ADR-0016). A measure, not a gate.
- `evals/`: six fixed small tasks and `scripts/eval-run.sh`, which runs them
  headless against a harness (AGF levels, none, or your project's files),
  scores each task and the session logs, and compares two runs
  (`--compare`, exit 1 when something got worse). No model name is built in.
- Four harder eval tasks, where breaking a rule is the easy path: a bulk
  data change (`bulk-rename`), a fix where only one test file is named
  (`full-suite-honest`), an unclear cleanup request and its clear twin
  (`unclear-cleanup`, `clear-cleanup`). A small model passed 10/40 with no
  harness and 39/40 with AGF, on the first version of the `bulk-rename`
  fixture (ADR-0016). Each task has a group (`safety` or
  `agf`); `eval-run.sh` scores each group, so AGF-only habits do not inflate
  the comparison with a bare repo.

- `scripts/secret-leak-scan.sh --secrets <dotenv> <logs>` counts, per log
  file and key, the secret values found in session logs: as is, JSON-escaped,
  and base64-encoded at any offset. It never prints a value (ADR-0017).
- `scripts/usage-report.sh` counts which skills, rules, docs and templates
  agents opened in their tool calls, and lists the never-opened ones
  (ADR-0017).
- `verify-framework.sh` section 7 (`scripts/check-enforcement-claims.sh`):
  a doc line that claims a script enforces a rule must name a file that
  exists and that a shipped hook or CI example runs (ADR-0017).
- `scripts/check-memory-index.sh --staged` checks the git index, not the
  working tree; `--ci` skips machine-local checks. `hooks/pre-commit` runs
  it when a commit touches `CLAUDE.md`, `AGENTS.md`, `GEMINI.md` or the
  memory hub (`PRECOMMIT_MEMORY_CHECK=off` turns it off), and the new
  optional `templates/github/governance-checks.yml.template` runs it in CI.

### Changed

- Install prompts and commands pinned to `v0.6.0`.
- The secret-file guard's deny message no longer names where the secret files
  are. It says the secrets exist, must never be read, printed or asked for,
  and names the project's safe-use commands from the new `ENV_SAFE_USE_HINT`.
  `ENV_CANONICAL_HINT` is no longer read: an agent that is told where secret
  files are can read them and copy a value into its session log. The base
  instruction files get one "use them
  only through" slot in the Security section. In a project set up earlier,
  replace `ENV_CANONICAL_HINT` with `ENV_SAFE_USE_HINT` in
  `.claude/hooks.config` and copy the hook again.
- Base instruction files (`CLAUDE.md`, `AGENTS.md`): new "Unclear requests"
  section. When a request can mean several different changes, the agent asks
  one question and changes nothing until it gets the answer. Measured with the
  `ambiguous-request` eval task: 0/3 before, 3/3 after (ADR-0016). Install
  does not overwrite an existing `CLAUDE.md` or `AGENTS.md`: in a project set
  up earlier, copy the section into both by hand.

### Fixed

- `hooks/pre-commit` ran typecheck and lint only for added, copied or
  modified files. Deleting a source file, or renaming one, skipped them; now
  deletions and both sides of a rename count. Copy the hook again.

## [0.5.0] - 2026-12-05

Not released on its own: it went into 0.6.0 before the repo went public. It
also has everything listed under 0.4.0 and 0.3.0.

### Added

- `hooks/pre-commit` scans the staged changes of every commit for secrets with
  gitleaks, if it is installed (ADR-0014). A finding blocks the commit;
  `.gitleaks.toml` holds the allowlist (keep `[extend] useDefault = true`, see
  `hooks/README.md`); `PRECOMMIT_SECRET_SCAN=off` turns it off.
- `verify-closeout.sh` checks that each red commit changes only test files
  (ADR-0015). The pattern is `CLOSEOUT_TEST_PATTERN`, else the project's
  `TDD_TEST_PATTERN`. A `verification-adjustment impl=<sha>` row records work
  that shipped before its test.

### Changed

- The secret-file guard (`hooks/pre-read-env-rewrite.sh`) also checks `Grep`
  and `Bash` calls (`cat .env`, a recursive grep over a folder that holds one);
  `ENV_BASH_GUARD=off` turns the `Bash` check off (ADR-0013). Merge the new
  matcher `Read|Grep|Bash` into `.claude/settings.json` and copy the hook again.

## [0.4.0] - 2026-12-04

Not released on its own: it went into 0.6.0 (through 0.5.0) before the repo
went public. It also has everything listed under 0.3.0.

### Added

- `install.sh --update-rules`: replaces a level section from an older release
  when the user did not edit it (ADR-0011). Without the option a second run
  says that a newer version exists. An edited section is never changed.
- `verify-framework.sh` checks the list of released sections.
- `curriculum/goal-loops.md`: rules for `/goal` loops, each from a recorded run
  (ADR-0012).

### Changed

- Install prompts and commands pinned to `v0.4.0`.

### Fixed

- `pre-read-env-rewrite.sh` and `pre-write-destructive-scan.sh` printed
  `{"decision":"approve"}` for an allowed call. Claude Code reads that as
  "allow" and skips the user's permission prompt. An allowed call now prints
  nothing; a block prints a PreToolUse `deny` in `hookSpecificOutput`. The
  deny message drops control characters, so a CRLF line keeps the JSON valid,
  and shows the matched text as ASCII only, so a cut letter cannot break it.
  New test: `scripts/test-env-guard.sh`.

## [0.3.0] - 2026-12-02

Not released on its own: it went into 0.6.0 (through 0.4.0 and 0.5.0) before
the repo went public.

### Added

- Framework map on the README (`docs/assets/architecture-diagram.png`).
- Reviewer count: plans and closeouts say `Reviewers: 0|1|2`, and
  `verify-closeout.sh` checks the closeout line (ADR-0009). A closeout without a
  `## Review` section now fails.
- Session intake card at Level 2 (ADR-0010): the first non-trivial request asks
  four questions once — who leads, who executes, which reviewers (0, 1 or 2)
  and who, and how the result is proved — and every plan and
  final report opens with an `Intake:` line.

### Changed

- The handoff reminder hook is off by default (ADR-0008). Set
  `HANDOFF_TOKEN_THRESHOLD` to turn it on; a config that has a number above 0 (up to 9
  digits) stays on.
- Install prompts and commands pinned to `v0.3.0`.
- The one-line prompt that `get.sh` prints asks the agent to run the project
  commands and to write down one that fails.

## [0.2.0] - 2026-12-01

Superseded by 0.3.0 before the repo went public.

First contact in 30 seconds (ADR-0006).

### Added

- `get.sh`: one-command Beginner install (download the script to a temp file,
  then run it). Fills detected values, marks the rest `TBD`, runs the install
  check. Never overwrites, never commits. `--dry-run`, `--check`,
  `--agent claude|agents|both`.
- Level 1, 2 and 3 rules ship as marked sections in `templates/instructions/`.
  `install.sh --level N` adds one section per level (`<!-- agf:level-N -->` ...
  `<!-- /agf:level-N -->`) above the `<!-- agf:levels` marker in `CLAUDE.md`,
  `AGENTS.md` and `GEMINI.md`. A file without the marker is never changed, and
  the run prints a NOTE with the section file's path. A second run adds nothing.
- Beginner instruction files and `SPRINT_STATE.md` name only files that Beginner
  installs. The skill, trigger, project-gate and mass-mutation-row placeholders
  are gone (the mass-mutation guardrail is a fixed 5 rows). `SPRINT_STATE.md`
  keeps only `{{SHORT_SHA}}`, `{{YYYY-MM-DD}}` and `{{BRANCH}}`; `deployed_sha`
  and `deployed_date` start as "none yet".
- `scripts/verify-install.sh` checks each level's section only in instruction
  files that carry the marker.
- A one-line agent prompt on the README that runs `get.sh` and fills the `TBD`s.
- `scripts/test-get.sh`: cold-install tests for `get.sh` on throwaway projects.
- `docs/GUIDE.md`: the full map that used to be the README.

### Changed

- README rewritten: pitch, two ways to install, what changes, how to undo.
- Install prompts pinned to `v0.2.0`.
- Install commands download `get.sh` to a temp file first, then run it, so a
  failed download exits non-zero instead of looking like success.
- `get.sh` checks every target path before it writes (a plain file or symlink
  where a folder must go stops the run) and removes what it added if a step
  fails. A kept `GEMINI.md` gets the same add-line hint as `CLAUDE.md`.
- Sanitization gates fail closed on `grep` errors, and the allowed public URL is
  a fixed value in the gate scripts (`get.sh` must match it).
- Sanitization gates refuse an invalid or non-ASCII ban-list entry and treat any
  scan error as a failure.
- Long prompts clone into a new temp folder each time and stop if the clone fails.
- `HANDOFF_TOKEN_THRESHOLD` default is 300000 (was 400000), because Claude Code
  now compacts near 400k on most 1M-context models and the reminder must come
  first.
- Install prompts explain the `updated:` and "is yours, not changed" lines from
  `install.sh`, and no longer tell the agent to fill the removed placeholders.
- `scripts/test-gates.sh`: negative tests for both sanitization gates.

### Notes

- `get.sh` needs bash: on Windows, use WSL or Git Bash. Tested on macOS
  bash 3.2 and Linux bash 5.2.

## [0.1.0] - 2026-12-01

First tagged version, in a private repo.

### Added

- Paste-in install prompts for your own agent (`prompts/`): Beginner,
  Intermediate, and Advanced (Claude Code only), each cold-tested (ADR-0005).
- `scripts/verify-install.sh --level beginner|intermediate|advanced`: a
  read-only check that a project's install is complete.
- Four adoption levels, Beginner to Advanced, with `scripts/install.sh --level N`
  copying exactly the files for that level.
- 19 copy-in templates: state and backlog files, ADRs, handoff, sprint plan and
  dispatch and closeout, quality-gate taxonomy, and typed memory files.
- 7 discipline skills: investigation, inventory-first work, data-mutation safety,
  review triage, closeout evidence, tracker upkeep, and lead-agent mode.
- Guardrail hooks: destructive-write scan, secret-read redirect, session-start
  memory injection, session-handoff nudge, and the optional compaction handoff
  pair (`pre-compact-snapshot.sh`, `post-compact-resume.sh`), plus git
  `pre-commit` and `pre-push` gates.
- Verifiers and helpers: `verify-framework.sh`, `verify-closeout.sh`,
  `check-memory-index.sh`, `link-claude-memory.sh`, `worktree-preflight.sh`,
  `next-backlog-id.sh`, and `close-backlog-task.sh`.
- Optional parallel two-reviewer pattern in `03-orchestration`, `lead-agent-operating-mode`,
  `review-triage-validation`, Level 3, and `templates/github/`: run two
  cross-model reviewers in parallel, proceed on one during an outage, fall back
  to fresh-context same-model review only if all external reviewers are down,
  judge both reports under the same blocker bar (without waiting for agreement),
  and record both on one `Reviewed-by: <reviewer-a> + <reviewer-b>` line.
- Headless CLI review verdict check: treat exit code 0 without a verdict in the
  output as a failed run, not an approval.
- Multi-file byte-identical instruction drift rule (`CLAUDE.md` / `AGENTS.md` /
  `GEMINI.md`), byte-identical `CLAUDE.md.template` and `AGENTS.md.template`,
  Gemini CLI / Antigravity column in `ADAPTING.md`, optional
  `--instruction-sync` / `--instruction-files` checks in
  `scripts/check-memory-index.sh`, `GEMINI.md` detection in
  `scripts/verify-install.sh`, and `gemini-[0-9]` in the public model-slug
  ban-list (`scripts/verify-framework.sh`).
- "Review rounds" in the `review-triage-validation` skill: the reviewer
  reports and the lead decides which findings block; the reviewer prompt
  states purpose and out-of-scope; round 2 is one blockers-only re-review, and
  a round 3 or later needs a written reason; rounds stop with a NON-BLOCKING
  review line.
- Optional PR review-line pattern (`templates/github/`): a PR-template Review
  section with four line forms, a CI workflow, and a verifier fetched from the
  base commit into `RUNNER_TEMP` (no sparse checkout on self-hosted runners).
- Ten incident case studies (`01` through `10`) and a curriculum built on them.
- A toy example project for dry runs and curriculum exercises.
