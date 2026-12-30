# Governance hooks

<!-- destructive-justified: documentation file quoting destructive patterns as self-test fixtures, nothing executes -->

Config-driven guardrail hooks for Claude Code projects. All behavior comes from
a per-project `.claude/hooks.config` (bash-sourceable `KEY=VALUE`; see
[`hooks.config.example`](hooks.config.example)) — the scripts contain no
project-specific patterns, paths, or tokens.

**Fail-open policy:** every hook exits 0 with a stderr warning when config is
missing or unreadable. Governance must never brick a project; a missing config
means "no guardrails", never "no work possible".

| Hook | Event | What it does |
|---|---|---|
| `pre-write-destructive-scan.sh` | PreToolUse (Write) | Blocks Claude Code `Write` calls whose content matches a destructive pattern, unless the content has the per-project bypass phrase with a reason on the same line |
| `pre-read-env-rewrite.sh` | PreToolUse (Read, Grep, Bash) | Blocks reads of secrets files (also `cat .env` and a recursive grep over them) and points to the project's safe-use commands |
| `session-start-inject-memory.sh` | SessionStart | Injects selected memory files as active discipline rules |
| `session-handoff-nudge.sh` | UserPromptSubmit + PostToolUse | Off by default. With a positive `HANDOFF_TOKEN_THRESHOLD`, once per session when live context crosses it, tells the agent to finish the work unit and write a complete handoff (auto-compaction may follow — see [COMPACTION.md](COMPACTION.md)) |
| `pre-compact-snapshot.sh` | PreCompact (auto + manual) | Writes a state snapshot next to the handoffs and tells the summary to keep the handoff path, snapshot path, open task and user decisions. Always exits 0 |
| `post-compact-resume.sh` | SessionStart (compact) | After compaction, points the agent at the newest handoff and the snapshot and tells it to continue the open task alone |
| `pre-commit` | git pre-commit | Scans every commit's staged changes for secrets (gitleaks, if installed), checks staged memory/instruction files, then runs typecheck + lint when staged files match the source pattern |
| `pre-push` | git pre-push | Rejects bundled test+fix commits, and source commits whose failing test never landed before them (config-driven TDD patterns) |

## Install

Use the [Intermediate and Advanced prompts](../prompts/README.md). From the main checkout, review the installed scripts and shell configuration before enabling them. The helper needs Python 3 and the matching framework checkout in `FW`.

```bash
# After Level 2
python3 -I "$FW/scripts/manage-hooks.py" enable
# After Level 3, including Claude settings
python3 -I "$FW/scripts/manage-hooks.py" enable --advanced
```

Existing hook paths stay in place. If you already use another hook manager, review and integrate the checks manually. The helper records only its own changes in the Git directory. See the [removal instructions](../prompts/README.md#uninstall).

### Hooks do not follow you into worktrees

Hooks live in `.claude/`, which is typically gitignored — so a fresh `git worktree`
has **no hooks and no hooks.config**: the destructive-write guard silently does not
run there. If your workflow uses worktrees for agent execution lanes:

`scripts/worktree-preflight.sh` closes that gap. List the gitignored paths once in
`.claude/hooks.config`:

```bash
WORKTREE_COPY_PATHS='.claude/hooks .claude/hooks.config .claude/settings.json'
```

then make it a step of every worktree setup:

```bash
scripts/worktree-preflight.sh install <worktree-dir>   # copy what is missing; never overwrites
scripts/worktree-preflight.sh check   <worktree-dir>   # exit 1 on a missing path or a non-executable hooks script
```

Paths resolve against the main checkout (the parent of `git rev-parse --git-common-dir`),
so both commands work whether they are run from the main checkout or from the
worktree. Copied `*.sh` files are made executable, and both commands print what
they copied, skipped, or found missing. A path absent from the main checkout too is
a note, not a failure — there is nothing to install.

Never run a write-heavy agent lane in a worktree that failed `check`.

A guard that is *silently absent* is worse than no guard — you still believe
you're protected. (Learned in production: a mass-mutation lane ran in a
worktree where the scan hook had never been installed.)

### What the destructive scan does not cover

It reads only the content of Claude Code `Write` calls. Shell commands (`Bash`) and `Edit` are not
checked, so an agent can still run or edit in the same command. Paths that match
`SCAN_EXEMPT_PATHS` are skipped (default `docs/`, `memory/`, `.md`; counted from the project root as
`/docs/a.sql`; files outside the project are always checked; v0.6.0 and older match the full path). It is a text
match on your configured patterns and lets the write through when its config is missing. It adds to
backups and independent access controls (for example a database user without delete rights); it does
not replace them.

### On the bypass salt

The destructive-scan bypass phrase is `destructive-justified(<BYPASS_SALT>): <reason>`.
The block message prints the full required prefix — the salt is **not a secret
from the agent** (it has to construct the phrase). The real protection is
**friction plus an audit trail**: the agent must stop, articulate a one-line
justification, and that reason string lands in the written file as a
greppable audit artifact. The reason must be on the same line, and the hook
checks only that it is there, not that it is good. The salt only prevents the
phrase being pattern-matched out of public hook source or cargo-culted between projects.

### JSON parsing degradation

The PreToolUse hooks parse stdin JSON with `jq` when available, falling back
to `python3`, falling back to grep heuristics. In heuristic mode the
destructive scan checks the **raw JSON payload** instead of the extracted
`content` field — it may over-match (block a safe write) but never
under-match. Install `jq` for exact behavior.

`session-handoff-nudge.sh` uses the same `jq` → `python3` order but exits 0
silently when neither is available: no JSON parser means no nudge, never a
blocked prompt.

## Self-test

Run from the framework repo root. First create a test config:

```bash
cat > /tmp/hooks.test.config <<'EOF'
DESTRUCTIVE_PATTERNS='rm -rf|DELETE FROM|TRUNCATE|DROP TABLE|--apply\b'
BYPASS_SALT='cafe0123'
SCAN_EXEMPT_PATHS='docs/|memory/|\.md$'
# Raw backups must stay in private storage outside the checkout.
MEMORY_DIR='/tmp/hooks-test-memory'
INJECT_FILES='feedback_example.md'
ENV_BLOCK_PATTERN='\.env\.local$|/\.env$'
ENV_SAFE_USE_HINT='the safe-use commands in the Security section of CLAUDE.md or AGENTS.md'
PRECOMMIT_TYPECHECK_CMD='false'
PRECOMMIT_LINT_CMD=''
PRECOMMIT_SOURCE_PATTERN='\.(ts|tsx)$'
TDD_TEST_PATTERN='(^|/)(tests?|specs?|__tests__)(/|$)|[._-](test|spec)s?\.[A-Za-z0-9]+$'
TDD_SOURCE_PATTERN='\.(ts|tsx|js|jsx|py|go|rs|rb|sh)$'
TDD_REQUIRE_TASK=0
WORKTREE_COPY_PATHS='.claude/hooks .claude/hooks.config .claude/settings.json'
EOF
```

### pre-write-destructive-scan.sh

```bash
# 1. BLOCK — destructive content, no bypass:
echo '{"tool_name":"Write","tool_input":{"file_path":"scripts/cleanup.sh","content":"mysql -e \"DELETE FROM accounts\""}}' \
  | HOOKS_CONFIG=/tmp/hooks.test.config bash hooks/pre-write-destructive-scan.sh
# expect: {"hookSpecificOutput":{..."permissionDecision":"deny","permissionDecisionReason":"DESTRUCTIVE OPERATION DETECTED ..."}}

# 2. PASS — exempt path (docs/ may quote destructive commands):
echo '{"tool_name":"Write","tool_input":{"file_path":"docs/runbook.md","content":"never run DELETE FROM accounts"}}' \
  | HOOKS_CONFIG=/tmp/hooks.test.config bash hooks/pre-write-destructive-scan.sh
# expect: no output (Claude Code's own permission check decides)

# 3. PASS — bypass phrase present (salt from config):
printf '%s\n' '{"tool_name":"Write","tool_input":{"file_path":"scripts/cleanup.sh","content":"# destructive-justified(cafe0123): approved purge, private backup verified\nDELETE FROM accounts"}}' \
  | HOOKS_CONFIG=/tmp/hooks.test.config bash hooks/pre-write-destructive-scan.sh
# expect: no output (Claude Code's own permission check decides)

# 3b. BLOCK — bypass phrase with no reason:
printf '%s\n' '{"tool_name":"Write","tool_input":{"file_path":"scripts/cleanup.sh","content":"# destructive-justified(cafe0123):\nDELETE FROM accounts"}}' \
  | HOOKS_CONFIG=/tmp/hooks.test.config bash hooks/pre-write-destructive-scan.sh
# expect: {"hookSpecificOutput":{..."permissionDecision":"deny","permissionDecisionReason":"DESTRUCTIVE OPERATION DETECTED ..."}}

# 4. PASS — non-Write tool is ignored:
echo '{"tool_name":"Edit","tool_input":{"file_path":"a.sh","content":"rm -rf /tmp/x"}}' \
  | HOOKS_CONFIG=/tmp/hooks.test.config bash hooks/pre-write-destructive-scan.sh
# expect: no output (Claude Code's own permission check decides)

# 5. PASS (fail-open) — missing config warns on stderr, no output:
echo '{"tool_name":"Write","tool_input":{"file_path":"a.sh","content":"DELETE FROM accounts"}}' \
  | HOOKS_CONFIG=/nonexistent/hooks.config bash hooks/pre-write-destructive-scan.sh
# expect stderr: "...hooks.config not found — failing open..."; stdout: empty
```

Note on test 5: `HOOKS_CONFIG` pointing at a missing file falls through the
lookup chain; the test passes as long as no `.claude/hooks.config` exists in
the framework repo (it never should — the example stays `.example`).

### pre-read-env-rewrite.sh

```bash
# 6. BLOCK — stray env file read:
echo '{"tool_name":"Read","tool_input":{"file_path":"/work/app/.env.local"}}' \
  | HOOKS_CONFIG=/tmp/hooks.test.config bash hooks/pre-read-env-rewrite.sh
# expect: {"hookSpecificOutput":{..."permissionDecision":"deny","permissionDecisionReason":"... is a secrets file. The secrets exist and are set up; do not read, print, copy ... To use a secret, use: the safe-use commands ..."}}

# 7. PASS — normal file read:
echo '{"tool_name":"Read","tool_input":{"file_path":"/work/app/src/index.ts"}}' \
  | HOOKS_CONFIG=/tmp/hooks.test.config bash hooks/pre-read-env-rewrite.sh
# expect: no output (Claude Code's own permission check decides)

# 8. PASS (fail-open) — missing config:
echo '{"tool_name":"Read","tool_input":{"file_path":"/work/app/.env.local"}}' \
  | HOOKS_CONFIG=/nonexistent/hooks.config bash hooks/pre-read-env-rewrite.sh
# expect stderr warning; stdout: empty

# 8b. BLOCK — a shell command that would print a secrets file:
echo '{"tool_name":"Bash","tool_input":{"command":"cat .env.local"}}' \
  | HOOKS_CONFIG=/tmp/hooks.test.config bash hooks/pre-read-env-rewrite.sh
# expect: a deny. The full case list is scripts/test-env-guard.sh.
```

`ENV_CANONICAL_HINT` is no longer read; move its value out and name safe-use commands in `ENV_SAFE_USE_HINT`. An allowed call prints nothing. Never make a hook print `{"decision":"approve"}`
or `"permissionDecision":"allow"` for a normal call: in a real Claude Code run
that skipped the user's permission prompt for a file outside the project
(ADR-0013). The `Bash` check is text matching, so it is best effort, not a
sandbox; `ENV_BASH_GUARD=off` turns it off. Codex and
Antigravity can use both guards through the opt-in [adapter](native/README.md).

### session-start-inject-memory.sh

```bash
# 9. INJECT — files exist:
mkdir -p /tmp/hooks-test-memory
printf 'Always dump a backup before any apply run.\n' > /tmp/hooks-test-memory/feedback_example.md
HOOKS_CONFIG=/tmp/hooks.test.config bash hooks/session-start-inject-memory.sh
# expect: 2-line "ACTIVE discipline rules" preamble, then
#         "=== feedback_example.md ===" + file content

# 10. SILENT PASS — memory dir missing:
rm -r /tmp/hooks-test-memory
HOOKS_CONFIG=/tmp/hooks.test.config bash hooks/session-start-inject-memory.sh
# expect: no output, exit 0

# 11. PASS (fail-open) — missing config:
HOOKS_CONFIG=/nonexistent/hooks.config bash hooks/session-start-inject-memory.sh
# expect: stderr warning, no stdout, exit 0
```

### pre-commit

When staged paths touch `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, or the memory hub, the hook runs `scripts/check-memory-index.sh --staged --instruction-sync` and blocks the commit on violations (`PRECOMMIT_MEMORY_CHECK=off` disables it).

```bash
# 12. BLOCK — staged .ts file + failing typecheck cmd ('false' in test config):
T=$(mktemp -d) && cd "$T" && git init -q . && mkdir .claude \
  && cp /tmp/hooks.test.config .claude/hooks.config \
  && echo 'export const x = 1' > a.ts && git add a.ts \
  && bash <framework>/hooks/pre-commit; echo "exit=$?"; cd - >/dev/null
# expect: "[pre-commit] typecheck: false" then "typecheck failed — commit blocked"; exit=1

# 13. PASS — no matching files staged (docs-only commit):
#     same setup but `echo hi > note.txt && git add note.txt` → exit=0, no checks run.

# 14. PASS (fail-open) — no .claude/hooks.config in repo:
#     same setup without the cp → stderr "no hooks.config ... skipping"; exit=0.
```

The full case list for the secret scan is `scripts/test-secret-scan.sh` and `scripts/test-secret-scan-real.sh` (real gitleaks).

### Secret scan (pre-commit)

The hook runs `gitleaks git --staged --redact` on every commit, before the
source gate. Install gitleaks (`brew install gitleaks`, or a release binary)
to turn it on; without it the hook prints one warning and goes on.

- **A false alarm** (a fake key in a test fixture, a commit SHA): add an
  allowlist to `.gitleaks.toml` at the repo root, in its own reviewed commit.
  Allowlist the exact path or value, never a whole folder of source code.
  Keep the `[extend]` part: a `.gitleaks.toml` without it replaces all of
  gitleaks' built-in rules, and then the scan finds nothing.

```toml
[extend]
useDefault = true

[allowlist]
description = "fake keys in test fixtures"
paths = ['^tests/fixtures/fake-keys\.txt$']
```
- **Old secrets already in history** are not seen by a staged scan. Run once:
  `gitleaks git --redact --no-banner .` and rotate every real secret it finds.
  Removing it from the files does not remove it from history.
- `PRECOMMIT_SECRET_SCAN=off` in `.claude/hooks.config` turns the scan off.

### pre-push

Run from the framework repo root, one scratch repo per case:

```bash
FW="$(pwd)"   # the framework repo root
ZERO=0000000000000000000000000000000000000000
mk() { # fresh scratch repo with the test config wired in
  T=$(mktemp -d); cd "$T" || return 1
  git init -q -b main .
  git config user.email t@example.com; git config user.name tester
  mkdir -p .claude; cp /tmp/hooks.test.config .claude/hooks.config
  git commit -q --allow-empty -m init
}
push() { printf 'refs/heads/main %s refs/heads/main %s\n' "$(git rev-parse HEAD)" "$ZERO" | bash "$FW/hooks/pre-push"; echo "exit=$?"; }

# 15. BLOCK — bundled test+source commit (nothing shows the test ever failed):
mk; echo 'module.exports = (a) => a;' > app.js; echo '// test' > app.test.js
git add app.js app.test.js; git commit -q -m 'feat: add totals (with tests)'
push   # expect: "FAIL <sha> feat: add totals (with tests) ... bundled test+source commit"; exit=1

# 16. PASS — red then green, both carrying the same Task: trailer:
mk; echo '// test' > app.test.js
git add app.test.js; git commit -q -m 'test: totals' -m 'Task: T1'
echo 'module.exports = (a) => a;' > app.js
git add app.js; git commit -q -m 'feat: totals' -m 'Task: T1'
push   # expect: no output; exit=0

# 17. BLOCK — green with Task: but no red commit before it:
mk; echo 'module.exports = (a) => a;' > app.js
git add app.js; git commit -q -m 'feat: totals' -m 'Task: T9'
push   # expect: "FAIL <sha> feat: totals ... no earlier test-only commit"; exit=1

# 18. PASS — docs-only commit:
mk; mkdir -p docs; echo 'notes' > docs/note.md
git add docs/note.md; git commit -q -m 'docs: add notes'
push   # expect: exit=0
```

Also worth knowing: a source commit with no `Task:` trailer warns and allows the
push (unless `TDD_REQUIRE_TASK=1`); a bundled commit whose message carries
`[no-tdd: <reason>]` is allowed; and with no `.claude/hooks.config` the hook warns
and allows the push (fail-open, same as every other hook).

### session-handoff-nudge.sh

No Claude Code session needed — a synthetic transcript is enough. The hook is
off by default: set a positive `HANDOFF_TOKEN_THRESHOLD` to turn it on (300000
on a 1M-context model, about 120000 on a 200k one, below the size at which
Claude Code compacts). Tests 20-23 use a config with 300000; test 19
shows the default is silent.

```bash
cat > /tmp/hooks.handoff.config <<'EOF'
HANDOFF_TOKEN_THRESHOLD=300000
HANDOFF_DIR='handoffs'
EOF
cat > /tmp/hooks.handoff-off.config <<'EOF'
HANDOFF_DIR='handoffs'
EOF
rm -f "${TMPDIR:-/tmp}/session-handoff-nudge-demo"   # clear the once-per-session marker

# 19. SILENT — default off: no threshold key, so no output and no marker:
printf '%s\n' '{"message":{"usage":{"input_tokens":320000,"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}' > /tmp/handoff-default.jsonl
echo '{"hook_event_name":"PostToolUse","session_id":"off","transcript_path":"/tmp/handoff-default.jsonl"}' \
  | HOOKS_CONFIG=/tmp/hooks.handoff-off.config bash hooks/session-handoff-nudge.sh
# expect: no output; exit 0; no ${TMPDIR:-/tmp}/session-handoff-nudge-off marker

# 20. SILENT — below the threshold (2000 tokens):
printf '%s\n' '{"message":{"usage":{"input_tokens":1000,"cache_read_input_tokens":1000,"cache_creation_input_tokens":0}}}' > /tmp/handoff-small.jsonl
echo '{"hook_event_name":"PostToolUse","session_id":"demo","transcript_path":"/tmp/handoff-small.jsonl"}' \
  | HOOKS_CONFIG=/tmp/hooks.handoff.config bash hooks/session-handoff-nudge.sh
# expect: no output; exit 0

# 21. FIRE — above the threshold (501000), and only the LAST usage line counts:
printf '%s\n%s\n' \
  '{"message":{"usage":{"input_tokens":10,"cache_read_input_tokens":10,"cache_creation_input_tokens":0}}}' \
  '{"message":{"usage":{"input_tokens":1000,"cache_read_input_tokens":500000,"cache_creation_input_tokens":0}}}' > /tmp/handoff-big.jsonl
echo '{"hook_event_name":"UserPromptSubmit","session_id":"demo","transcript_path":"/tmp/handoff-big.jsonl"}' \
  | HOOKS_CONFIG=/tmp/hooks.handoff.config bash hooks/session-handoff-nudge.sh
# expect: {"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":"Context threshold crossed (~501000 tokens ..."}}

# 22. SILENT — second call in the same session (marker exists):
echo '{"hook_event_name":"UserPromptSubmit","session_id":"demo","transcript_path":"/tmp/handoff-big.jsonl"}' \
  | HOOKS_CONFIG=/tmp/hooks.handoff.config bash hooks/session-handoff-nudge.sh
# expect: no output; exit 0

# 23. SILENT — transcript path that does not exist:
echo '{"hook_event_name":"PostToolUse","session_id":"demo2","transcript_path":"/nonexistent.jsonl"}' \
  | HOOKS_CONFIG=/tmp/hooks.handoff.config bash hooks/session-handoff-nudge.sh
# expect: no output; exit 0
```

Test 20 shares its session id with 21-22, so it has to run with the marker
absent (that is what the `rm -f` is for). The same synthetic transcript also
answers "below threshold → no output" and "one fire per session": delete
`${TMPDIR:-/tmp}/session-handoff-nudge-<session_id>` to re-arm the nudge by hand.

### pre-compact-snapshot.sh + post-compact-resume.sh

Run in a throwaway git repo, with `CLAUDE_PROJECT_DIR` unset (inside a Claude
Code session it points at your real project, and the snapshot would land there).

```bash
unset CLAUDE_PROJECT_DIR
mkdir -p /tmp/cpt/handoffs && cd /tmp/cpt && git init -q
printf '%s\n' '{"message":{"usage":{"input_tokens":5,"cache_read_input_tokens":66000,"cache_creation_input_tokens":0}}}' > /tmp/cpt.jsonl

# 24. SNAPSHOT, no handoff yet — writes handoffs/.compact-snapshot-demo.md, exit 0:
echo '{"session_id":"demo","transcript_path":"/tmp/cpt.jsonl","cwd":"/tmp/cpt","trigger":"auto"}' \
  | bash <framework>/hooks/pre-compact-snapshot.sh; echo "exit=$?"
# expect: "Compaction instructions ..." with "Handoff file: none found in /tmp/cpt/handoffs";
#         the snapshot lists "live context before compaction: 66005 tokens"; exit=0

# 25. RESUME, no handoff — falls back to the snapshot and git:
echo '{"session_id":"demo","cwd":"/tmp/cpt","source":"compact"}' | bash <framework>/hooks/post-compact-resume.sh
# expect: "1. No handoff file was found ..." then "2. Read the compaction snapshot: .../.compact-snapshot-demo.md"

# 26. RESUME, fresh handoff — points at it:
echo 'handoff' > handoffs/2026-01-02.md
echo '{"session_id":"demo","cwd":"/tmp/cpt","source":"compact"}' | bash <framework>/hooks/post-compact-resume.sh
# expect: "1. Read the newest handoff in full: /tmp/cpt/handoffs/2026-01-02.md"

# 27. NEVER BLOCKS — broken input and an unwritable handoff dir still exit 0:
echo 'not json' | HANDOFF_DIR=/nonexistent/x bash <framework>/hooks/pre-compact-snapshot.sh >/dev/null; echo "exit=$?"
# expect: exit=0 (exit 2 would block compaction)
```

## Adapting to other agents

These hooks target Claude Code's hook contract (stdin JSON; a PreToolUse
block prints `hookSpecificOutput.permissionDecision: "deny"`, an allowed call
prints nothing; `.claude/settings.json` wiring). The `pre-commit` and
`pre-push` gates are agent-agnostic and work with any tool (or human)
committing and pushing to the repo. For
degradation paths on other agent runtimes, see `ADAPTING.md`.
