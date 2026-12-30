# Agent Governance Framework

AI coding agents forget what is true, say "done" when it is not, and sometimes wipe data. This framework adds a few plain markdown files to your project, so every agent session starts from the same facts and has instructions to show how it checked its work.

Two of the real incidents behind it:

- **24 rows set to NULL.** A cleanup plan called it a "soft-NULL". The agent did what the plan said and emptied the logos of 24 live listings, without saving the old values first. Only the nightly database backup still had them. [Case study 01](curriculum/case-studies/01-mass-null-under-a-friendly-name.md)
- **A green check that never ran.** On a draft pull request the heavy CI jobs were skipped. The watch command had nothing to wait for and exited 0, so a run that tested nothing looked like a pass. [Case study 06](curriculum/case-studies/06-green-but-never-ran.md)

I use AGF in my own projects and share occasional snapshots. Expect rough edges. I can’t promise support or a release schedule, but feedback and bug reports are welcome. It is plain markdown and small scripts: let your own agent inspect them before you run anything, and test any hook in a disposable checkout before you rely on it.

## Which agents it works with

"Installs" and "guards" are two different things. The files install with several agents. The Advanced guardrail hooks are built for Claude Code. Since `v0.7.0`, you can turn on two of them for Codex and Antigravity too.

| Agent | Beginner and Intermediate (files, Git checks) | Advanced guardrail hooks |
|---|---|---|
| **Claude Code** | Install tested | Yes |
| **Codex** | Install tested | Two of the guards, [opt-in](hooks/native/README.md) |
| **Cursor** command-line agent | Install tested on v0.3.0 only | No |
| **Antigravity** | Not tested | Two of the guards, [opt-in](hooks/native/README.md) |
| Gemini CLI and others | Not tested. Needs an agent that runs shell commands | No |

The adapters for Codex and Antigravity passed simulated tests and one small ON/OFF trial in the real agents on 2026-12-30 ([results and limits](docs/decisions/0018-native-guard-adapters.md#live-onoff-trial)). What to use instead of the hooks: [ADAPTING.md](ADAPTING.md).

## Try it in 30 seconds

Open the root folder of your git repo.

**A. Ask your AI agent** (Claude Code, Codex, Cursor, or any agent that runs commands). Paste:

```text
Install the Agent Governance Framework in this repo. From the repo root, run: `f=$(mktemp) && curl -fsSL https://raw.githubusercontent.com/rosskovt/agent-governance-framework/v0.7.0/get.sh -o "$f" && bash "$f"; rc=$?; rm -f "$f"; (exit $rc)` Then replace every TBD in the files it marks "added" with what is true in this repo. If it added both CLAUDE.md and AGENTS.md, keep them identical. If it says "Your <file> was kept. Add this line to it", add only that one line to that file. Change no other file. Do not commit.
```

**B. Or run it yourself:**

```bash
f=$(mktemp) && curl -fsSL https://raw.githubusercontent.com/rosskovt/agent-governance-framework/v0.7.0/get.sh -o "$f" && bash "$f"; rc=$?; rm -f "$f"; (exit $rc)
```

**Windows** remains untested. WSL or Git Bash may work. The installer uses Bash.

**What it does:** adds up to 7 markdown files: `CLAUDE.md` and/or `AGENTS.md` (your agent's rules), `SPRINT_STATE.md` (what is true now), `STATUS.md`, `BACKLOG.md`, `docs/adr/`, `docs/reports/`. It fills what it can detect (name, branch, test and build commands) and marks the rest `TBD`. It never overwrites a file, never commits, never needs sudo. **Undo:** delete the files it marks `added`.

**Already have a `CLAUDE.md` or `AGENTS.md`?** The installer keeps your file as it is. The check cannot judge your own rules, so it ends with `INSTALL VERIFICATION HAS UNVERIFIED ITEMS`: review those lines yourself. If your file lacks a required instruction, such as reading `SPRINT_STATE.md` first, the check ends with `INSTALL VERIFICATION FAILED` and names what is missing. In both cases the command can exit with code 1. The installer itself never changes your file; the agent prompt above may add the one line that the installer names.

Read it before you run it? `f=$(mktemp) && curl -fsSL https://raw.githubusercontent.com/rosskovt/agent-governance-framework/v0.7.0/get.sh -o "$f" && less "$f" && bash "$f"`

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
| Passed "INSTALL VERIFIED" even when both Git hooks were empty | `scripts/verify-install.sh` compares the installed files with the originals. It is static: it never runs a hook |

Read all [14 case studies and the plain-English "problems solved" map](curriculum/case-studies/). To try [the skipped CI job example](curriculum/case-studies/06-green-but-never-ran.md) locally, run `bash examples/required-job.sh` in this checkout. It uses synthetic results and needs no credentials.

**Does a guard really block?** `scripts/verify-install.sh` cannot tell you. It only reads files and settings. To find out, run a separate experiment in a disposable checkout with fake data: with the guard ON, the bad action must be blocked; with the guard OFF, the same action must go through. If it is blocked both times, something else stopped it. The commands to start from are in the [hook self-tests](hooks/README.md#self-test).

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
- Check an install again: `f=$(mktemp) && curl -fsSL https://raw.githubusercontent.com/rosskovt/agent-governance-framework/v0.7.0/get.sh -o "$f" && bash "$f" --check; rc=$?; rm -f "$f"; (exit $rc)`

## License

MIT — see [LICENSE](LICENSE). Before a pull request, read [CONTRIBUTING.md](CONTRIBUTING.md). Security reports: [SECURITY.md](SECURITY.md).
