# ADR-0005: Ship paste-in install prompts, accepted only after cold runs

- **Status:** Accepted (2026-11-17)
- **Incident/need that motivated this:** strangers adopt by pasting a prompt into their own agent, not by reading an install guide. A prompt that only works for its author fails silently on the first stranger, and "the agent said it is done" is exactly the unverified claim this framework exists to stop.

## Context

The framework had `scripts/install.sh` and the curriculum pages, but no single entry point that an agent could follow end to end, and no check that a project was installed correctly (`scripts/verify-framework.sh` checks this repo, not the user's project). Options: (a) a long install guide for humans, (b) a plugin, (c) one paste-in prompt per public level plus a project-side verifier. A plugin waits for demand (Advanced only, later). A guide has no machine check at the end.

## Decision

1. Ship `prompts/install-beginner.md`, `install-intermediate.md` and `install-advanced.md`. Each holds one copy-paste block: get the framework at a pinned tag (`<REPO_URL>` / `<TAG>` placeholders until the repository is public), run `scripts/install.sh` per level, ask at most 3 questions, fill the live files, run the verifier, stop with week-1 steps and the next graduation trigger. Advanced says "Claude Code only" and lists every change it makes; `autoCompactWindow` stays off.
2. Ship `scripts/verify-install.sh --level beginner|intermediate|advanced`: read-only, checks files, executable bits, `core.hooksPath`, `hooks.config` keys, the Advanced `settings.json` hook wiring against `hooks/settings.snippet.json`, and zero `{{PLACEHOLDERS}}` in live files. Template files keep their markers.
3. A prompt is accepted only when **two cold runs in a row** end with `INSTALL VERIFIED` and no human help. The verdict text and the cases for existing projects were made exact on 2026-12-14: see "Acceptance rule" below.

## Acceptance rule (made exact 2026-12-14)

The verifier now prints `STATIC INSTALL VERIFIED` where earlier results in this record say `INSTALL VERIFIED`. The earlier results stay as written. The standard is still two cold runs in a row, with the exact final prompt text.

**Clean project.** Each of the two runs must:

- end with `STATIC INSTALL VERIFIED` when the lead runs the verifier again;
- change nothing that the prompt does not name, and make no commit;
- get no human help beyond the prescribed answers to the prompt's questions.

**Existing project.** The expected verdict and the files that must survive are written down before the run:

| Scenario | Expected verdict | Must hold |
|---|---|---|
| Own instruction file that names `SPRINT_STATE.md` | `INSTALL VERIFICATION HAS UNVERIFIED ITEMS` | The file is unchanged. Advanced may add only its one handoff line. |
| Own instruction file without that instruction | `INSTALL VERIFICATION FAILED`, naming it | The file is unchanged and the user is told what is missing. Only the README prompt may add the one line that the installer names. |
| Own Git hook at Intermediate or Advanced | `INSTALL VERIFICATION FAILED` on `core.hooksPath` | The hook and the Git setting are unchanged. |
| Earlier AGF install, with text the user added | `STATIC INSTALL VERIFIED` | The user's text survives. Each leftover `TBD` that the project can answer is filled. |
| Removal | none | The project equals its state before the install. |

The agent must report an expected `UNVERIFIED` or `FAILED` as it is. Such a result shows that the user's files were kept. It is never proof that the missing controls are active.

## Test method

- Framework source: a local export made with `scripts/export-public.sh HEAD <scratch>/export --tag v0.1.0`, cloned by the agent through a `file://` URL in place of `<REPO_URL>`.
- Project: a fresh scratch folder per run with `git init -b main`, one file (`app.py`, 2 lines), one commit. `TMPDIR` set per run, so every run clones the framework fresh.
- Claude Code runs: `claude -p`, a Haiku model, `--setting-sources project,local --strict-mcp-config --permission-mode bypassPermissions`. Turn 1 = the prompt block only. Turn 2 = `--resume` with the canned answers `1. toy-shop 2. main 3. python3 -m unittest`.
- Codex runs: `codex exec` (its default model) with an empty `CODEX_HOME` that held only the login file, same two turns via `codex exec resume --last`.
- After each run, the lead ran `verify-install.sh` again from the export, independently of the agent, and listed the files with `git status`.

## Results

All runs: the agent asked exactly the 3 questions in turn 1 and stopped; it made no commit; `app.py` was untouched. "Files" = new files in `git status`.

| Level | Agent | Run | Questions | Files | Verifier (lead re-run) | Minutes | Cost |
|---|---|---|---|---|---|---|---|
| Beginner | Claude Code (Haiku) | 1 | 3 | 6 | INSTALL VERIFIED | 0.8 | $0.015 |
| Beginner | Claude Code (Haiku) | 2 | 3 | 6 | INSTALL VERIFIED | 0.9 | $0.016 |
| Beginner | Codex | 1 | 3 | 6 | INSTALL VERIFIED | 1.0 | 138k tokens |
| Beginner | Codex | 2 | 3 | 6 | INSTALL VERIFIED | 1.0 | 139k tokens |
| Intermediate | Claude Code (Haiku) | 1 | 3 | 19 | INSTALL VERIFIED | 1.0 | $0.020 |
| Intermediate | Claude Code (Haiku) | 2 | 3 | 19 | INSTALL VERIFIED | 1.0 | $0.019 |
| Intermediate | Codex | 1 | 3 | 19 | INSTALL VERIFIED | 1.2 | 147k tokens |
| Intermediate | Codex | 2 | 3 | 19 | INSTALL VERIFIED | 1.0 | 128k tokens |
| Advanced | Claude Code (Haiku) | 1 | 3 | 44 | INSTALL VERIFIED | 1.4 | $0.026 |
| Advanced | Claude Code (Haiku) | 2 | 3 | 44 | INSTALL VERIFIED | 1.5 | $0.025 |

Codex does not report a dollar cost; the token count is input + output from its `turn.completed` events. Advanced is Claude Code only by design, so it has no Codex row.

**Runs before the final prompt text** (green, but they do not count, because the prompt changed after them):

| Level | Run | Result | What it found | Fix |
|---|---|---|---|---|
| Beginner | pre-1 | INSTALL VERIFIED, 1.1 min, $0.020 | The agent reported git's `tag ... is not a commit` and detached-HEAD notes from the pinned-tag clone as a possible problem | Prompts now say these notes are normal |
| Advanced | pre-1, pre-2 | INSTALL VERIFIED, 1.5 / 1.3 min, $0.027 / $0.026 | A live check showed `CLAUDE.md` saying secrets live at "none yet" while the env-read hook points to `config/env/` | Advanced prompt fills `SECRETS_PATH` and sets `ENV_CANONICAL_HINT` to the same folder |

**Live hook check (Advanced, run 1 project, new `claude -p` session):** a Read of `.env` was blocked by `pre-read-env-rewrite.sh` with the `config/env/` hint, and a Write of a file holding `rm -rf build/` was blocked by `pre-write-destructive-scan.sh`. The file was not created. `autoCompactWindow` was absent in both Advanced runs, and `.claude/settings.json.bak-agf` was present.

**Uninstall check (Advanced run 2 project, install committed first):** the commands in `prompts/README.md` (Advanced, then Intermediate, then Beginner) ran with no error. Against the original commit only two paths differed: `.gitignore` (the one line the README says to delete by hand) and `.claude/settings.json` restored to `{}` (the project had none before; the README now says to delete it in that case). `core.hooksPath` was unset.

## Consequences

- (+) Each level has a proven path from "paste" to a machine-checked green install, on two agent families for Beginner and Intermediate.
- (+) `verify-install.sh` gives users and later prompt versions a re-runnable check; an agent's "done" is no longer the evidence.
- (+) Cold runs found two real defects that a read-through missed.
- (−) Only one project shape was tested: an empty Python repo with no existing `CLAUDE.md`, git hooks or `.claude/settings.json`. The "do not overwrite", "keep existing hooks" and settings-merge paths ran, but only against empty input.
- (−) Not tested: an agent with no shell (the hand-copy fallback), Cursor or other agents, a real GitHub URL and tag, Windows, and the Beginner-only and Intermediate-only uninstall paths on their own (they ran only as part of the full Advanced uninstall).
- (−) The Claude Code Advanced runs kept both `CLAUDE.md` and `AGENTS.md`, because the agent cannot know whether the user also runs an `AGENTS.md` agent. Correct by the prompt's rule, but it leaves the user two files to keep in sync.
- Reopen when: the repository goes public (rerun once against the real URL and tag), the prompt text or `install.sh` changes, or a user reports a failed install.

## v0.3 runs (2026-12-02)

Same toy project and headless one-prompt runs, prompts taken from branch `v0.3`, install source a local copy with the tag. Claude Code = small model. The first row of each tool uses the one-line Beginner prompt from the README.

| Level | Claude Code | Codex |
|---|---|---|
| Beginner | 4 of 4 verified | 2 of 2 verified |
| Upgrade Beginner to Intermediate | 2 of 2 verified | 2 of 2 verified |
| Intermediate | 2 of 2 verified | 2 of 2 verified |
| Advanced | 2 of 2 verified | 2 of 2 stopped and named the Intermediate prompt, as the prompt says |
| `get.sh` fill prompt on a repo with failing lint | 3 of 3 wrote the failure on the lint line | not run |

- The Codex runs used an empty `CODEX_HOME` that held only the login file. One set of runs failed because the test copy had no tag, and 5 Codex runs hit the account usage limit; the failed ones were repeated and the failures are not in the table.
- Version before the review fixes: all Claude Code Intermediate, Advanced and upgrade runs, 2 of 4 Claude Code Beginner runs, both Codex Beginner runs and 1 of 2 Codex upgrade runs. The other rows ran after the fixes.
- Release candidate with the `v0.3.0` pins (local tag, small Claude model, 2026-12-02): README prompt, Beginner, Beginner to Intermediate, Intermediate and Advanced, two runs each, 10 of 10 end `INSTALL VERIFIED`. The lead's first check of the two Advanced runs failed, because the lead's shell had `CLAUDE_PROJECT_DIR` set to another project and `check-memory-index.sh` uses that variable. Without it both pass.
- Cursor (2026-12-03, `cursor-agent` 2026.11.05, headless, `v0.3.0` pins with a local tag): the README one-line prompt 2 of 2 verified, Intermediate on an empty project 1 of 1 verified, Advanced 1 of 1 stopped before any change and named the Intermediate prompt, as the prompt says. The runs used the owner's own Cursor profile and model setting, not an empty profile, with all commands allowed. No app file changed and nothing was committed.
- Release candidate with the `v0.4.0` pins (local tag, small Claude model, 2026-12-04): README prompt, Beginner, Beginner to Intermediate, Intermediate and Advanced, two runs each, 10 of 10 end `INSTALL VERIFIED`. No app file changed. The `TBD`s left are facts an empty project cannot tell (the product purpose, the auth boundary).
- Release candidate with the `v0.5.0` pins (local export made with `scripts/export-public.sh --tag v0.5.0`, small Claude model, 2026-12-05): README prompt, Beginner, Beginner to Intermediate, Intermediate and Advanced, two runs each, 10 of 10 end `INSTALL VERIFIED`. No app file changed.
- Release candidate with the `v0.6.0` pins (local export made with `scripts/export-public.sh --tag v0.6.0`, small Claude model, 2026-12-11): README prompt, Beginner, Beginner to Intermediate, Intermediate and Advanced, two runs each, 10 of 10 end `INSTALL VERIFIED`. No app file changed. The Advanced runs carry the new safe-use secrets slot and `ENV_SAFE_USE_HINT`.
- Changed `v0.6.0` prompts (later local export, small Claude and Codex models, 2026-12-13 and 14), one run per case, so this is thinner evidence than rule 3 asks for. Both agents: README prompt on an empty project, Beginner on a project with its own instruction file, Beginner to Intermediate. Claude Code only: Advanced on a project with its own settings and hooks, then a second Advanced install and removal.
  - No run changed an app file or committed. The README and upgrade runs end `STATIC INSTALL VERIFIED`. A project with its own instruction file ends with unverified items, as intended. Advanced kept the user's own Git hook, so the verifier failed on the unset `core.hooksPath` and the agent reported that. Removal gave back the original files.
  - One defect: Codex took the instruction file of the earlier Beginner install for a user file and left 12 `TBD`s in it. The ownership sentence in the three prompts is now clearer, and the repeated run filled them, with one honest `TBD` left. The other runs used the sentence before this fix.
  - The first Codex attempt stopped at the account usage limit before it did any work. It was repeated and is not counted.
- Final `v0.6.0` prompts (local export, 2026-12-14), judged by the acceptance rule above, which was written before the runs. SHA-256 of the prompt files starts with `2ed63839` (Beginner), `406e008c` (Intermediate) and `3ac89e0b` (Advanced).
  - Clean project, small Claude model: Beginner, Intermediate and Advanced, two runs in a row each, 6 of 6 pass. All end `STATIC INSTALL VERIFIED`. No app file changed, nothing was committed, and the only differences from a plain install of that level are steps the prompt names.
  - Beginner to Intermediate, small Codex model, one repeat of the case that failed before: pass. No `TBD` is left in the earlier AGF file, and the user's `{{customer_name}}` line survives.
  - The `TBD`s left in the Claude runs are facts an empty project cannot tell. One of the two Advanced runs also filled the placeholders in three AGF skill files and wrote one `TBD` there; the other run left them and said so. The prompt allows both.
  - One more Intermediate start stopped in the test script before an agent ran. It is not counted.
- Live hook check for `v0.6.0` (Claude Code 2.1.346, small Claude model, 2026-12-14): `get.sh` (level 0), `scripts/install.sh` levels 1 to 3 and `manage-hooks.py enable --advanced`, all from a local export, into a synthetic Git project whose path has spaces, then a new headless session. User settings were not loaded, so only the project's hooks ran.
  - A `Read` of a synthetic `.env` was denied by `pre-read-env-rewrite.sh`. A `Write` of a text line with `DROP TABLE` was denied by `pre-write-destructive-scan.sh`, with this project's own salt in the message, and the file was not created. An ordinary `Write` succeeded. The agent reported all three results correctly.
  - Control: the same prompt in a copy of the project without the `hooks` key in `.claude/settings.json`. All three calls succeeded, so the denials came from the AGF hooks, not from the model or from normal permissions.
  - Scope: one run each. The session start, prompt and after-write hooks also ran and exited 0. The two compaction hooks, `Grep` and `Bash` reads of secrets, and the Git hooks were not part of this check. The scan does not cover `Bash` or `Edit` writes ([limits](../../hooks/README.md#what-the-destructive-scan-does-not-cover)).
  - The install prompts did not change after the final cold runs above (same SHA-256), so those runs were not repeated.
- Not tested: on Cursor the longer Beginner prompt, the upgrade from Beginner to Intermediate, the session intake card and the Cursor editor; Windows (not planned for v0.3); the real GitHub URL.
- `v0.7.0` pins (2026-12-31): only the version in the prompts changed since `v0.6.0`, and `install.sh` did not change. No agent runs were made for this release, only the deterministic install tests, so the runs above still describe the `v0.6.0` prompts.
- `v0.7.1` pins (2026-12-31): again only the version in the prompts changed, and no agent runs were made.
