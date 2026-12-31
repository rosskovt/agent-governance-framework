#!/usr/bin/env python3
"""ON/OFF tests for the opt-in Codex and Antigravity guard adapters.

Everything runs in disposable Git repositories with fake values. The harness is
SIMULATED: the test reads the installed hook file, applies its matcher, runs its
exact command with sh from the documented folder, and lets the action run unless
the hook returned a valid denial. No real Codex or Antigravity is started, so a
pass here does not show that either product loads, trusts or runs the hook.

Usage: python3 scripts/test-native-guards.py
"""
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
SETUP = ROOT / "scripts/native-guards.py"
ADAPTER = ".claude/hooks/native-guard-adapter.py"
READER = ".claude/hooks/native-shell-text.py"
WRITE_GUARD = ".claude/hooks/pre-write-destructive-scan.sh"
SECRET_GUARD = ".claude/hooks/pre-read-env-rewrite.sh"
CONFIG = ".claude/hooks.config"
HARNESSES = ("codex", "antigravity")
BAD = "DELETE FROM accounts;"
WRITE_DENY = "DESTRUCTIVE OPERATION DETECTED"
SECRET_DENY = "is a secrets file"


def clean_env():
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    # A wrong value here must not redirect the guards to another project.
    env["CLAUDE_PROJECT_DIR"] = "/nonexistent"
    return env


class Project:
    def __init__(self, harness):
        self.tmp = tempfile.TemporaryDirectory(prefix="agf native ")
        self.root = Path(self.tmp.name).resolve() / "my project"
        self.root.mkdir()
        self.harness = harness
        self.hooks = self.root / (".codex/hooks.json" if harness == "codex" else ".agents/hooks.json")
        subprocess.run(["git", "init", "-q"], cwd=self.root, check=True, env=clean_env())
        (self.root / ".claude").mkdir()
        example = (ROOT / "hooks/hooks.config.example").read_text()
        (self.root / CONFIG).write_text(example.replace("{{GENERATED_AT_INSTALL}}", "cafe0123"))
        (self.root / ".env").write_text("FAKE_PASSWORD=fake-value-for-tests\n")
        (self.root / "docs").mkdir()

    def setup(self, action, ok=True):
        done = subprocess.run([sys.executable, "-I", str(SETUP), action, "--harness", self.harness],
                              cwd=self.root, env=clean_env(), capture_output=True, text=True)
        if ok and done.returncode:
            raise AssertionError(done.stdout + done.stderr)
        return done

    def handlers(self, tool):
        """The hook commands the harness would start for this tool name."""
        if not self.hooks.exists():
            return []
        data = json.loads(self.hooks.read_text())
        sets = [data.get("hooks", {})] if self.harness == "codex" else [
            d for d in data.values() if d.get("enabled", True)]
        return [h for s in sets for group in s.get("PreToolUse", [])
                if re.search(group["matcher"], tool) for h in group["hooks"]]

    def call(self, tool, args, cwd=None):
        """Return the denial text, or None when the action would run."""
        cwd = str(self.root if cwd is None else cwd)
        if self.harness == "codex":
            event = {"tool_name": tool, "tool_input": args, "cwd": cwd, "hook_event_name": "PreToolUse"}
            start = self.root
        else:
            event = {"toolCall": {"id": "t1", "name": tool, "args": args}, "cwd": cwd,
                     "hookEventName": "PreToolUse"}
            start = self.hooks.parent
        return self.raw(tool, json.dumps(event), start)

    def raw(self, tool, text, start):
        denial = None
        for hook in self.handlers(tool):
            proc = subprocess.Popen(["sh", "-c", hook["command"]], cwd=start, env=clean_env(),
                                    stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                    stderr=subprocess.PIPE, text=True, start_new_session=True)
            try:
                out, err = proc.communicate(text, timeout=hook["timeout"])
            except subprocess.TimeoutExpired:
                os.killpg(proc.pid, signal.SIGKILL)
                proc.communicate()
                continue  # both products let the call run when the whole hook times out
            if self.harness == "codex":
                if proc.returncode == 2:
                    denial = err.strip()
                elif proc.returncode == 0 and out:
                    result = json.loads(out)["hookSpecificOutput"]
                    assert result["hookEventName"] == "PreToolUse"
                    if result["permissionDecision"] == "deny":
                        denial = result["permissionDecisionReason"]
            elif proc.returncode == 0:
                result = json.loads(out)
                if result.get("decision") == "deny":
                    denial = result["reason"]
        return denial

    def shell(self, command, cwd=None):
        if self.harness == "codex":
            return self.call("Bash", {"command": command}, cwd)
        return self.call("run_command", {"CommandLine": command, "WaitMsBeforeAsync": 500}, cwd)

    def create(self, path, content):
        if self.harness == "codex":
            lines = "".join(f"+{line}\n" for line in content.split("\n"))
            return self.patch(f"*** Add File: {path}\n{lines}")
        return self.call("write_file", {"Path": str(self.root / path), "Content": content})

    def edit(self, path, content):
        if self.harness == "codex":
            lines = "".join(f"+{line}\n" for line in content.split("\n"))
            return self.patch(f"*** Update File: {path}\n@@\n-old\n{lines}")
        return self.call("edit_file", {"Path": str(self.root / path), "Target": "old",
                                       "Replacement": content})

    def patch(self, body):
        return self.call("apply_patch", {"command": f"*** Begin Patch\n{body}*** End Patch\n"})

    def set_command(self, old, new, timeout=None):
        text = self.hooks.read_text()
        assert old in text, old
        data = json.loads(text.replace(old, new))
        sets = [data["hooks"]] if self.harness == "codex" else list(data.values())
        for hook in sets[0]["PreToolUse"][0]["hooks"]:
            hook["timeout"] = timeout or hook["timeout"]
        self.hooks.write_text(json.dumps(data))


class Base(unittest.TestCase):
    def project(self, harness, enable=True):
        project = Project(harness)
        self.addCleanup(project.tmp.cleanup)
        if enable:
            project.setup("enable")
        return project

    def both(self):
        for harness in HARNESSES:
            with self.subTest(harness=harness):
                yield self.project(harness)

    def denied(self, reason, text):
        self.assertIsNotNone(reason, "the action would have run")
        self.assertIn(text, reason)


class OnOff(Base):
    def test_same_call_blocked_on_and_allowed_off(self):
        cases = {
            "new file": (lambda p: p.create("scripts/purge.sql", BAD), WRITE_DENY),
            "edit": (lambda p: p.edit("scripts/purge.sql", BAD), WRITE_DENY),
            "heredoc": (lambda p: p.shell(f"cat > purge.sql <<'EOF'\n{BAD}\nEOF"), WRITE_DENY),
            "secret in shell": (lambda p: p.shell("cat .env"), SECRET_DENY),
            "recursive grep": (lambda p: p.shell("grep -r PASSWORD ."), SECRET_DENY),
        }
        for project in self.both():
            for name, (run, text) in cases.items():
                with self.subTest(case=name):
                    self.denied(run(project), text)
            project.setup("disable")
            for name, (run, _) in cases.items():
                with self.subTest(case=name, state="off"):
                    self.assertIsNone(run(project))

    def test_antigravity_read_tools(self):
        project = self.project("antigravity")
        env, safe = str(project.root / ".env"), str(project.root / "README.md")
        for tool, key in (("read_file", "Path"), ("view_file", "AbsolutePath")):
            self.denied(project.call(tool, {key: env}), SECRET_DENY)
            self.assertIsNone(project.call(tool, {key: safe}))
        self.denied(project.call("grep_search", {"SearchPath": str(project.root), "Query": "x",
                                                 "Includes": ["*.md", ".env*"]}), SECRET_DENY)
        (project.root / "config").mkdir()
        (project.root / "config/.env").write_text("K=v\n")
        # Several filters count together: names narrow the search, "!x" leaves x out.
        for includes, blocked in ((["!*.md"], True), (["/.env"], True), (["!*.md", "!*.txt"], True),
                                  (["*.md", "/.env"], True), (["!*.md", ".env*"], True), (["!*.{md,txt}", "!a"], True),
                                  (["!.env*"], False), (["!*.md", "!.env*"], False), (["*.md", "!*.txt"], False),
                                  (["/*.md"], False), (["*.md", "config/**/.env"], True),
                                  (["/config/**/.env*"], True), (["config/**/*.md"], False),
                                  (["src/**/.env"], False), (["!*.md", "!config/**/.env"], True),
                                  # One entry is one filter here; Claude Code would split it.
                                  (["!*.md !.env"], True), (["!*.md,!.env"], True), (["*.md .env"], False)):
            with self.subTest(includes=includes):
                reason = project.call("grep_search", {"SearchPath": str(project.root), "Query": "x", "Includes": includes})
                self.denied(reason, SECRET_DENY) if blocked else self.assertIsNone(reason)
        project.setup("disable")
        self.assertIsNone(project.call("read_file", {"Path": env}))

    def test_antigravity_older_edit_names(self):
        project = self.project("antigravity")
        target = str(project.root / "a.sql")
        for tool, args in (
            ("write_to_file", lambda c: {"TargetFile": target, "CodeContent": c}),
            ("replace_file_content", lambda c: {"TargetFile": target, "ReplacementContent": c}),
            ("multi_replace_file_content", lambda c: {"TargetFile": target, "ReplacementChunks": [
                {"ReplacementContent": "ok"}, {"ReplacementContent": c}]}),
        ):
            with self.subTest(tool=tool):
                self.denied(project.call(tool, args(BAD)), WRITE_DENY)
                self.assertIsNone(project.call(tool, args("SELECT 1;")))


class Allowed(Base):
    def test_harmless_calls_and_other_tools(self):
        for project in self.both():
            self.assertIsNone(project.create("src/a.sql", "SELECT 1;"))
            self.assertIsNone(project.edit("src/a.sql", "SELECT 2;"))
            self.assertIsNone(project.shell("cat > a.sql <<'EOF'\nSELECT 1;\nEOF"))
            self.assertIsNone(project.shell("git status --short"))
            self.assertIsNone(project.call("some_other_tool", {"x": 1}))

    def test_exempt_path_and_reason(self):
        reason = "-- destructive-justified(cafe0123): approved, private backup verified\n" + BAD
        for project in self.both():
            self.assertIsNone(project.create("docs/runbook.sql", BAD))
            self.assertIsNone(project.shell(f"cat > docs/x.sql <<'EOF'\n{BAD}\nEOF"))
            self.assertIsNone(project.create("a.sql", reason))
            self.assertIsNone(project.shell(f"cat > a.sql <<'EOF'\n{reason}\nEOF"))
            self.denied(project.create("docs/../a.sql", BAD), WRITE_DENY)

    def test_heredoc_that_writes_no_file(self):
        for project in self.both():
            for command in (
                f"git commit -m \"$(cat <<'EOF'\nExplain why \"{BAD}\" is blocked\nEOF\n)\"",
                f"cat <<'EOF'\n{BAD}\nEOF",
                f"cat <<'EOF' >/dev/null 2>err.log\n{BAD}\nEOF",
                f"cat <<'EOF' >&2\n{BAD}\nEOF",
            ):
                with self.subTest(command=command):
                    self.assertIsNone(project.shell(command))


class ShellShapes(Base):
    def test_heredoc_file_writes(self):
        shapes = {
            "redirect after": "cat <<EOF > a.sql\n%s\nEOF",
            "append": "cat >> a.sql <<EOF\n%s\nEOF",
            "clobber": "cat >| a.sql <<EOF\n%s\nEOF",
            "tabs": "cat > a.sql <<-EOF\n\t%s\n\tEOF",
            "quoted name": "cat > \"my file.sql\" <<\"EOF\"\n%s\nEOF",
            "tee": "cat <<EOF | sudo tee -a a.sql >/dev/null\n%s\nEOF",
            "dd": "dd of=a.sql <<EOF\n%s\nEOF",
            "second heredoc": "cat > docs/a.md <<A\nok\nA\ncat > a.sql <<B\n%s\nB",
            "group": "{\ncat <<EOF\n%s\nEOF\n} > a.sql",
            "pipe to next line": "cat <<EOF |\n%s\nEOF\ntee a.sql",
            "after a comment": "# it's a note\ncat > a.sql <<EOF\n%s\nEOF",
            "after a commit message": "git commit -m \"$(cat <<'EOF'\nsay \"hi\nEOF\n)\"\ncat > a.sql <<EOF\n%s\nEOF",
            "no closing line": "cat > a.sql <<EOF\n%s",
            "nested shell": "bash -lc 'cat > a.sql <<EOF\n%s\nEOF'",
            "script on stdin": "bash <<'OUT'\ncat > a.sql <<EOF\n%s\nEOF\nOUT",
            "computed name": "cat > \"$(date +%%s)\" <<EOF\n%s\nEOF",
            "patch in shell": "apply_patch <<'P'\n*** Begin Patch\n*** Add File: a.sql\n+%s\n*** End Patch\nP",
        }
        for project in self.both():
            for name, shape in shapes.items():
                with self.subTest(shape=name):
                    self.denied(project.shell(shape % BAD), WRITE_DENY)

    def test_cd_cannot_borrow_an_exempt_folder(self):
        for project in self.both():
            docs = project.root / "docs"
            self.assertIsNone(project.shell(f"cat > a.sql <<E\n{BAD}\nE", docs))
            for prefix in ("cd .. && cat > a.sql", "cat > ~/a.sql", 'cat > "$HOME/a.sql"'):
                with self.subTest(prefix=prefix):
                    self.denied(project.shell(f"{prefix} <<E\n{BAD}\nE", docs), WRITE_DENY)

    def test_codex_patch_sections(self):
        project = self.project("codex")
        self.denied(project.patch(f"*** Add File: a.md\n+ok\n*** Add File: b.sql\n+{BAD}\n"), WRITE_DENY)
        self.denied(project.patch(f"*** Update File: docs/a.md\n*** Move to: a.sql\n@@\n+{BAD}\n"), WRITE_DENY)
        self.assertIsNone(project.patch(f"*** Update File: a.sql\n@@\n-{BAD}\n+SELECT 1;\n"))
        self.assertIsNone(project.patch("*** Delete File: a.sql\n"))
        self.denied(project.call("apply_patch", {"command": "a new patch format"}), "patch")


class Failures(Base):
    def everything_blocked(self, project, text):
        self.denied(project.create("a.txt", "harmless"), text)
        self.denied(project.shell("git status"), text)

    def test_missing_or_empty_files(self):
        for name, text in ((ADAPTER, "did not finish"), (CONFIG, "hooks.config"), (READER, "")):
            for state in ("missing", "empty"):
                for project in self.both():
                    with self.subTest(file=name, state=state):
                        path = project.root / name
                        path.unlink() if state == "missing" else path.write_text("")
                        if name == READER:  # only shell calls need its content
                            self.denied(project.shell("git status"), "AGF guard")
                        else:
                            self.everything_blocked(project, text)

    def test_missing_or_empty_guard(self):
        for state in ("missing", "empty"):
            for project in self.both():
                with self.subTest(state=state):
                    for name in (WRITE_GUARD, SECRET_GUARD):
                        path = project.root / name
                        path.unlink() if state == "missing" else path.write_text("")
                    self.everything_blocked(project, "guard script")

    def test_truncated_adapter_is_not_an_allow(self):
        for project in self.both():
            (project.root / ADAPTER).write_text("import sys\n")
            self.everything_blocked(project, "did not finish")

    def test_bad_config(self):
        bad = {
            "syntax": "\nif true\n", "early exit": "\nexit 0\n", "prints": "\necho hello\n",
            "warns": "\necho hello >&2\n", "no write patterns": "\nDESTRUCTIVE_PATTERNS=''\n",
            "no secret pattern": "\nENV_BLOCK_PATTERN=''\n", "bad write regex": "\nDESTRUCTIVE_PATTERNS='(a'\n",
            "bad secret regex": "\nENV_BLOCK_PATTERN='(a'\n", "bad exempt regex": "\nSCAN_EXEMPT_PATHS='(a'\n",
        }
        for project in self.both():
            path = project.root / CONFIG
            good = path.read_text()
            for name, line in bad.items():
                with self.subTest(config=name):
                    path.write_text(good + line)
                    self.everything_blocked(project, "hooks.config")
            path.write_text(good)
            self.assertIsNone(project.shell("git status"))

    def test_guard_errors(self):
        for body in ("echo warning >&2", "exit 1", "echo not-json", "echo '{}'"):
            for project in self.both():
                with self.subTest(body=body):
                    for name in (WRITE_GUARD, SECRET_GUARD):
                        (project.root / name).write_text(f"cat >/dev/null\n{body}\n")
                    self.everything_blocked(project, "guard script failed")

    def test_bad_input(self):
        for project in self.both():
            tool = "Bash" if project.harness == "codex" else "run_command"
            for text in ("", "not json", "[]", '{"tool_name":"Bash"}', '{"toolCall":{"name":"run_command"}}'):
                with self.subTest(text=text):
                    self.denied(project.raw(tool, text, project.hooks.parent), "AGF guard")


class Timeouts(Base):
    def test_slow_guard_is_blocked_and_its_children_stop(self):
        for project in self.both():
            project.set_command("--timeout 20", "--timeout 1", timeout=10)
            pid = project.root / "child.pid"
            for name in (WRITE_GUARD, SECRET_GUARD):
                (project.root / name).write_text(f"sleep 60 &\necho $! > '{pid}'\nwait\n")
            start = time.monotonic()
            self.denied(project.shell("git status"), "time limit")
            self.assertLess(time.monotonic() - start, 6)
            time.sleep(0.2)
            with self.assertRaises(ProcessLookupError):
                os.kill(int(pid.read_text()), 0)

    def test_whole_hook_hang_lets_the_call_run(self):
        """The known gap: no adapter code can answer once the hook itself is stuck."""
        for project in self.both():
            project.set_command("--timeout 20", "--timeout 20", timeout=1)
            (project.root / ADAPTER).write_text("import time\ntime.sleep(60)\n")
            self.assertIsNone(project.shell("cat .env"))


if __name__ == "__main__":
    unittest.main()
