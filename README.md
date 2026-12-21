# Agent Governance Framework

AI coding agents forget what is true, say "done" when it is not, and sometimes wipe data. This framework adds a few plain markdown files to your project, so every agent session starts from the same facts and has instructions to show how it checked its work.

I use AGF in my own projects and share occasional snapshots. I can’t promise support or a release schedule, and rough edges/issues are to be expected — feedback and bug reports are welcome. Everything here is plain markdown and shell scripts with no malicious intent, but still let your own agent inspect the scripts before running anything. Start with the shared state files, and test any hooks you adopt in a disposable checkout before relying on them. A static installation check cannot prove that a tool will block an action.

## Try it in 30 seconds

Open the root folder of your git repo.

**A. Ask your AI agent** (Claude Code, Codex, Cursor, or any agent that runs commands). Paste:

```text
Install the Agent Governance Framework in this repo. From the repo root, run: `f=$(mktemp) && curl -fsSL https://raw.githubusercontent.com/rosskovt/agent-governance-framework/v0.6.0/get.sh -o "$f" && bash "$f"; rc=$?; rm -f "$f"; (exit $rc)` Then replace every TBD in the files it marks "added" with what is true in this repo. If it added both CLAUDE.md and AGENTS.md, keep them identical. If it says "Your <file> was kept. Add this line to it", add only that one line to that file. Change no other file. Do not commit.
```

**B. Or run it yourself:**

```bash
f=$(mktemp) && curl -fsSL https://raw.githubusercontent.com/rosskovt/agent-governance-framework/v0.6.0/get.sh -o "$f" && bash "$f"; rc=$?; rm -f "$f"; (exit $rc)
```

**Windows** remains untested. WSL or Git Bash may work. The installer uses Bash.

**What it does:** adds up to 7 markdown files: `CLAUDE.md` and/or `AGENTS.md` (your agent's rules), `SPRINT_STATE.md` (what is true now), `STATUS.md`, `BACKLOG.md`, `docs/adr/`, `docs/reports/`. It fills what it can detect (name, branch, test and build commands) and marks the rest `TBD`. It never overwrites a file, never commits, never needs sudo. **Undo:** delete the files it marks `added`.

**Already have a `CLAUDE.md` or `AGENTS.md`?** The installer keeps your file as it is. The check cannot judge your own rules, so it ends with `INSTALL VERIFICATION HAS UNVERIFIED ITEMS`: review those lines yourself. If your file lacks a required instruction, such as reading `SPRINT_STATE.md` first, the check ends with `INSTALL VERIFICATION FAILED` and names what is missing. In both cases the command can exit with code 1. The installer itself never changes your file; the agent prompt above may add the one line that the installer names.

Read it before you run it? `f=$(mktemp) && curl -fsSL https://raw.githubusercontent.com/rosskovt/agent-governance-framework/v0.6.0/get.sh -o "$f" && less "$f" && bash "$f"`

**Then, one habit:** start every agent session with *"Read SPRINT_STATE.md first."*

## How it fits together

![Framework map: install, session start, plan and guard, build and hooks, prove and hand off. Each box shows the level that adds it.](docs/assets/architecture-diagram.png)

## Why

Every rule here exists because an agent really made the mistake:

| What the agent did | What stops it |
|---|---|
| Set 24 rows to NULL and called it a "soft" change | Simulate the data state before any mass write |
| Proposed a $50 paid re-download while a backup held the exact data | Check what you already have first |
| Said "CI is green" when the CI jobs were skipped and never ran | Confirm each required job ran and passed |
| Claimed "deployed" because a string was in a file | No claim without a check you can re-run |
| Leaked `.env` values into `.jsonl` session logs | Safe-use hints + `scripts/secret-leak-scan.sh` (counts hits without printing secrets) |
| Ignored half the rules docs and skipped tests before "done" | `scripts/usage-report.sh` + `scripts/trace-check.sh` on real session logs |
| Passed "INSTALL VERIFIED" even when both Git hooks were empty | Static integrity check + ON vs. OFF hook test (`scripts/verify-install.sh`) |

Read all [14 case studies and the plain-English "problems solved" map](curriculum/case-studies/). To try [the skipped CI job example](curriculum/case-studies/06-green-but-never-ran.md) locally, run `bash examples/required-job.sh` in this checkout. It uses synthetic results and needs no credentials.

## Grow when you need it

Start at Beginner. Move up only when the trigger happens to you. Installing everything on day 1 is the most common way this fails.

| Level | Move up when | How |
|---|---|---|
| **Beginner** — shared state | Now | The command above |
| **Intermediate** — workflow + proof gates | One task needs many sessions, or a second agent or person joins | Paste [the Intermediate prompt](prompts/install-intermediate.md) into your agent |
| **Advanced** — guardrail hooks + memory | You run several agents at once, or an agent almost destroyed data | Paste [the Advanced prompt](prompts/install-advanced.md) (Claude Code only) |

The Advanced destructive-operation guard checks only what Claude Code writes
with its `Write` tool. It does not check shell commands or `Edit`, and it
skips the exempt paths in its config (docs, memory and `.md` files by
default). Keep backups and separate access controls; this check adds to them.
See [what the destructive scan does not cover](hooks/README.md#what-the-destructive-scan-does-not-cover).

## Learn more

- [Guide](docs/GUIDE.md) — the four layers, all levels in detail, manual install, repo map.
- [Curriculum](curriculum/README.md) — what to do at each level, with the incident behind each rule.
- [Install prompts](prompts/README.md) — the long paste-in prompts, exactly what each level changes, and uninstall.
- [Other agents](ADAPTING.md) — Codex, Cursor, Gemini.
- Check an install again: `f=$(mktemp) && curl -fsSL https://raw.githubusercontent.com/rosskovt/agent-governance-framework/v0.6.0/get.sh -o "$f" && bash "$f" --check; rc=$?; rm -f "$f"; (exit $rc)`

## License

MIT — see [LICENSE](LICENSE). Before a pull request, read [CONTRIBUTING.md](CONTRIBUTING.md). Security reports: [SECURITY.md](SECURITY.md).
