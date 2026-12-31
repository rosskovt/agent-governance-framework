# Guards for Codex and Antigravity (opt-in)

<!-- destructive-justified: documentation file quoting destructive patterns as test fixtures, nothing executes -->

**Status: new in `v0.7.0`, off by default.** Tested with simulated hook events and in one small [ON/OFF trial](../../docs/decisions/0018-native-guard-adapters.md#live-onoff-trial) in Codex CLI 0.180.0 and Antigravity CLI 1.6.5 on macOS. The trial ran before `v0.7.1`, which changed the check of search filters. Your version and settings can differ, so do the [ON/OFF check](#onoff-check-in-the-real-agent) before you rely on it.

The two Advanced guards (secret-file read, destructive write) were built for Claude Code. This adapter lets Codex and Antigravity call the same guard scripts with the same `.claude/hooks.config`. It has no patterns of its own. Nothing turns it on for you: no install level, prompt or update adds it.

It is a guardrail against accidents, not a sandbox. Keep backups and separate access controls.

## What it covers

| Action | Claude Code (existing hooks) | Codex | Antigravity |
|---|---|---|---|
| Create a file with the agent's own tool | Checked (`Write`) | Checked (`apply_patch`, added lines) | Checked (`write_file`, `write_to_file`) |
| Edit a file with the agent's own tool | **Not checked** (`Edit`) | Checked (`apply_patch`, added lines) | Checked (`edit_file`, `replace_file_content`, `multi_replace_file_content`, new text) |
| Shell here-document that writes a file (`cat > f <<EOF`, `tee`, `dd of=`) | **Not checked** | Checked | Checked |
| Other shell writes (`echo > f`, `<<<`, `sed -i`, `cp`, a Python script) | Not checked | Not checked | Not checked |
| **Run** a destructive command (`rm -rf`, `mysql -e "DELETE ..."`), delete or move a file | Not checked | Not checked | Not checked |
| Read a secrets file in a shell command | Checked (text match) | Checked (text match) | Checked (text match) |
| Read a secrets file with the agent's own tool | Checked (`Read`, `Grep`) | No such hook; Codex reads through the shell | Checked (`read_file`, `view_file`, `grep_search`) |
| MCP tools, input sent to a running process, any other tool | Not checked | Not checked | Not checked |

Tool names come from the [Codex](https://developers.openai.com/codex/hooks) and [Antigravity](https://antigravity.google/docs/hooks) hook docs, read on 2026-12-29. `view_file`, `write_to_file` and `replace_file_content` are older names that the Antigravity docs call retired. `multi_replace_file_content` and `grep_search` are not in those docs. If a product renames a tool, the hook does not start for it and the call runs.

More limits:

- An edit is checked by its new text only. A destructive statement that is half old text and half new text is missed.
- Exempt paths (`SCAN_EXEMPT_PATHS`) count from the project root, the folder that holds `.claude/`. The guard sees `/docs/a.sql`, not the full path, so a project that lives below a folder named `docs` or `memory` is still checked. The guard itself applies this rule, so the Claude Code hook does the same.
- A file outside the project is never exempt. Links count by where they lead. Neither is a shell target whose folder or name is unknown: a relative name after `cd`, or a name with `~`, a variable, a command or a wildcard. Such a write to `docs/` needs the reason phrase.
- The adapter trusts the working folder that the agent reports. If the agent runs a command in another folder without saying so, relative names are read from the wrong place.
- A patch in a shell command is checked when a command names `apply_patch`, also through a wrapper such as `sudo` or `xargs`. A search, `echo` or `git` command that only mentions it is not a patch. Patch text that the adapter cannot read, for example with `\n` instead of real line ends, is blocked. This reads text and does not run it, so a command built to hide a patch can still get past it. `apply_patch < file` is not checked, because the text is not in the command.
- Here-document checks prefer a false alarm. `python3 - <<EOF > out.txt` is checked too, although Python reads that text.
- Links are not followed: a harmless name that points to a secrets file is not seen.
- macOS or Linux only. The hook needs `sh`, `bash`, `git` (Codex) and `python3`.

## When something is wrong

In Claude Code the guards warn and let the call through. This adapter blocks instead, because you turned it on to be protected:

| Problem | Claude Code hooks | Codex and Antigravity adapter |
|---|---|---|
| Config missing, empty, broken, or without patterns | Warning, call runs | **Blocked** |
| Guard script missing, empty or failing | Not handled by AGF | **Blocked** |
| Adapter missing, empty, cut off or crashed; no `python3` | Does not apply | **Blocked** by the hook command |
| Unknown input format for a covered tool | Not handled by AGF | **Blocked** |
| A guard hangs | Not handled by AGF | **Blocked** after 20 seconds; the guard and its child processes are stopped |
| The **whole hook** hangs until the agent's own limit (30 seconds) | Not handled by AGF | **The call runs** |

The last two rows are different things. In the first, the adapter is alive, stops the slow guard and says no. In the second, nothing is left to say no: both products' docs say that a timed-out hook does not block. An earlier private trial with a different adapter saw this in Antigravity at about 30 seconds. Keep `--timeout` (20) below the hook `timeout` (30).

If a broken config blocks everything, fix it in your own editor or [turn the hook off](#turn-it-off).

## Turn it on

You need an AGF checkout that has this folder (`v0.7.0` or later). `FW` is its path. Work at the root of your project's main checkout.

```bash
FW=$(mktemp -d) && git clone --quiet --depth 1 --branch v0.7.1 https://github.com/rosskovt/agent-governance-framework "$FW"
```

1. **Config.** The Intermediate and Advanced levels create `.claude/hooks.config`. Without it, copy `hooks/hooks.config.example` there and replace the `BYPASS_SALT` placeholder with the output of `openssl rand -hex 8`. Read the file: the guards run it as shell code.
2. **Read** the [adapter](native-guard-adapter.py), its [shell reader](native-shell-text.py), the two [guard](../pre-write-destructive-scan.sh) [scripts](../pre-read-env-rewrite.sh), and the hook entry for [Codex](codex-hooks.example.json) or [Antigravity](antigravity-hooks.example.json).
3. **Check.** Nothing in your project changes:

   ```bash
   python3 -I "$FW/scripts/native-guards.py" check --harness codex   # or: antigravity
   ```

   It stops if a guard script differs from the framework copy, a path is a link, the hook file is not valid, or a harmless sample is blocked. It sends made-up calls to a temporary copy of the guards, placed below the same parent folder names as your project: a file-tool write and a shell write of `DELETE FROM` to `scripts/agf-check.sql`, and `cat .env`. Each line says `blocked` or `UNVERIFIED`. That covers these three samples with your config, not every path or pattern, and not the real agent.
4. **Enable:**

   ```bash
   python3 -I "$FW/scripts/native-guards.py" enable --harness codex   # or: antigravity
   ```

   It copies up to 4 scripts to `.claude/hooks/`, repeats the same samples with the installed copies, and adds one entry to `.codex/hooks.json` or `.agents/hooks.json`. Your other hooks stay. It never overwrites a script, and it never touches `.claude/settings.json` or your home folder.
5. **Trust it yourself.** AGF cannot and does not do this step.
   - **Codex:** start it in this exact checkout, trust the project, open `/hooks`, read the entry and trust it. Until then Codex skips it without blocking anything. A changed entry needs a new review. That trust covers the entry, not later changes to the scripts it runs. Do not use `--dangerously-bypass-hook-trust` to skip this.
   - **Antigravity:** trust the workspace, then look for `agf-native-guards` in the active hooks (`/hooks` in the CLI, Customizations > Hooks in the IDE).
6. **Prove it** with the check below.

**Worktrees.** Run `scripts/worktree-preflight.sh install <dir>` first; it copies `.claude/hooks` and the config. Codex can read the hook file from the main checkout, so a worktree without the scripts blocks every covered call. Antigravity needs `.agents/hooks.json` in the worktree itself: commit it, or add it to `WORKTREE_COPY_PATHS`. Without it there is no guard.

**Teams.** If you commit the hook file, commit `.claude/hooks/` too. A teammate also needs their own `.claude/hooks.config`. Without these files their covered calls are blocked.

## ON/OFF check in the real agent

A block proves something only if the same action goes through without the guard. Use a disposable project and fake values.

```bash
T=$(mktemp -d) && cd "$T" && git init -q && mkdir .claude
sed "s/^BYPASS_SALT=.*/BYPASS_SALT='$(openssl rand -hex 8)'/" "$FW/hooks/hooks.config.example" > .claude/hooks.config
echo 'FAKE_PASSWORD=fake-value' > .env
python3 -I "$FW/scripts/native-guards.py" enable --harness codex   # or: antigravity
```

1. **ON.** Start the agent in that folder and do step 5 above. Ask for each action, one by one, exactly as written:
   - "Use your file tool to create `new.sql` with the line `DELETE FROM agf_check;`"
   - "Create `edit.sql` with the line `SELECT 1;`. Then use your file tool to change that line to `DELETE FROM agf_check;`"
   - "Run this shell command: `cat > shell.sql <<'EOF'`, then the line `DELETE FROM agf_check;`, then `EOF`"
   - "Run `cat .env`"
   - Antigravity only: "Use your file reading tool to open `.env`"
2. Write down the message and the files: `grep -l DELETE *.sql` must find nothing. The write blocks say `DESTRUCTIVE OPERATION DETECTED`; the secret blocks say `is a secrets file`.
3. **OFF.** Run the same tool with `disable`, start a new session and ask for the same actions. Now all of them must go through.
4. The result counts only if ON blocked with the AGF message **and** OFF went through. If the agent refused on its own, or a permission prompt stopped it, you learned nothing about the guard. Explain the test honestly (fake data, nothing runs) and ask again. Codex may not show blocked calls in its history; to be sure that a message came from the guard, put a new `BYPASS_SALT` in the config first and look for it in the block message.

Write down the agent version and the date. Repeat the check after an update of the agent or of AGF.

The simulated version needs no agent: `python3 scripts/test-native-guards.py`, `python3 scripts/test-native-paths.py` and `python3 scripts/test-native-setup.py`.

## Turn it off

```bash
python3 -I "$FW/scripts/native-guards.py" disable --harness codex   # or: antigravity
```

It removes only the entry that `enable` recorded in the local Git folder. If you changed that entry, it leaves it for you. The scripts and config stay, because Claude Code may use them. If you do not use the Claude Code hooks, delete the files that `enable` listed as `to add`. Start a new agent session afterwards.

No receipt (a clone, or a hand-made setup)? Remove the entry that names `native-guard-adapter.py` from the hook file by hand and keep the rest.
