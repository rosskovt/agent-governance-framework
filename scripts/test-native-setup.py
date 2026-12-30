#!/usr/bin/env python3
"""Install, preserve and undo tests for scripts/native-guards.py.

Only disposable Git repositories. Usage: python3 scripts/test-native-setup.py
"""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
FILES = {"codex": ".codex/hooks.json", "antigravity": ".agents/hooks.json"}
USER_HOOKS = {
    "codex": {"description": "mine", "hooks": {
        "PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "true"}]}],
        "Stop": [{"hooks": [{"type": "command", "command": "true"}]}]}},
    "antigravity": {"my-hook": {"enabled": False, "PreToolUse": [
        {"matcher": "run_command", "hooks": [{"command": "true"}]}]}},
}


class Base(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="agf setup ")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve() / "repo"
        self.root.mkdir()
        self.env = {k: v for k, v in os.environ.items()
                    if not k.startswith("GIT_") and k != "CLAUDE_PROJECT_DIR"}
        self.run_ok("git", "init", "-q")
        (self.root / ".claude").mkdir()
        self.config = self.root / ".claude/hooks.config"
        self.config.write_bytes((ROOT / "hooks/hooks.config.example").read_bytes())

    def run_any(self, *args, cwd=None):
        return subprocess.run([str(a) for a in args], cwd=cwd or self.root, env=self.env,
                              capture_output=True, text=True)

    def run_ok(self, *args, cwd=None):
        done = self.run_any(*args, cwd=cwd)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        return done.stdout

    def tool(self, action, harness, cwd=None):
        return self.run_any("python3", "-I", ROOT / "scripts/native-guards.py", action,
                            "--harness", harness, cwd=cwd)

    def ok(self, action, harness):
        done = self.tool(action, harness)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        return done.stdout

    def stopped(self, harness, message):
        """check and enable both refuse, and the project stays as it was."""
        before = self.tree()
        for action in ("check", "enable"):
            done = self.tool(action, harness)
            self.assertNotEqual(done.returncode, 0, done.stdout)
            self.assertIn(message, done.stderr)
            self.assertEqual(self.tree(), before)

    def tree(self):
        return {str(p.relative_to(self.root)): (p.is_symlink(), p.read_bytes() if p.is_file() else None)
                for p in self.root.rglob("*")}


class Setup(Base):
    def test_check_changes_nothing_and_undo_restores(self):
        for harness, name in FILES.items():
            with self.subTest(harness=harness):
                before = self.tree()
                self.assertIn("Nothing in the project was changed", self.ok("check", harness))
                self.assertEqual(self.tree(), before)
                self.assertIn("not yet proven", self.ok("enable", harness))
                first = self.tree()
                self.ok("enable", harness)
                self.assertEqual(self.tree(), first, "a second enable must change nothing")
                self.ok("disable", harness)
                self.assertFalse((self.root / name).exists())
                self.assertFalse((self.root / ".git/agf-native-guards-v1.json").exists())
                self.assertIn("Nothing changed", self.ok("disable", harness))

    def test_other_hooks_survive(self):
        for harness, name in FILES.items():
            with self.subTest(harness=harness):
                path = self.root / name
                path.parent.mkdir()
                path.write_text(json.dumps(USER_HOOKS[harness]))
                self.ok("enable", harness)
                merged = json.loads(path.read_text())
                self.assertIn("native-guard-adapter.py", json.dumps(merged))
                if harness == "codex":
                    self.assertEqual(merged["hooks"]["PreToolUse"][0], USER_HOOKS[harness]["hooks"]["PreToolUse"][0])
                # A hook added later must survive the removal as well.
                later = {"hooks": [{"type": "command", "command": "echo later"}]}
                if harness == "codex":
                    merged["hooks"]["PreToolUse"].append(later)
                else:
                    merged["later"] = {"Stop": later["hooks"]}
                path.write_text(json.dumps(merged))
                self.ok("disable", harness)
                left = json.loads(path.read_text())
                self.assertNotIn("native-guard-adapter.py", json.dumps(left))
                if harness == "codex":
                    self.assertEqual(left["hooks"]["PreToolUse"].pop(), later)
                else:
                    self.assertEqual(left.pop("later"), {"Stop": later["hooks"]})
                self.assertEqual(left, USER_HOOKS[harness])

    def test_one_harness_does_not_touch_the_other(self):
        self.ok("enable", "codex")
        self.assertFalse((self.root / ".agents").exists())
        self.ok("enable", "antigravity")
        codex = (self.root / FILES["codex"]).read_bytes()
        self.ok("disable", "antigravity")
        self.assertEqual((self.root / FILES["codex"]).read_bytes(), codex)
        self.ok("disable", "codex")

    def test_changed_entry_is_left_for_review(self):
        for harness, name in FILES.items():
            with self.subTest(harness=harness):
                self.ok("enable", harness)
                path = self.root / name
                path.write_text(path.read_text().replace("--timeout 20", "--timeout 9"))
                changed = path.read_bytes()
                self.assertNotEqual(self.tool("enable", harness).returncode, 0)
                self.assertIn("review it manually", self.ok("disable", harness))
                self.assertEqual(path.read_bytes(), changed)

    def test_refusals(self):
        for harness, name in FILES.items():
            with self.subTest(harness=harness):
                good = self.config.read_bytes()
                self.config.unlink()
                self.stopped(harness, "hooks.config is missing")
                self.config.write_bytes(b"")
                self.stopped(harness, "that is harmless was blocked")
                self.config.write_bytes(good)

                guard = self.root / ".claude/hooks/pre-read-env-rewrite.sh"
                guard.parent.mkdir()
                guard.write_text("# my own version\n")
                self.stopped(harness, "missing, modified or not executable")
                guard.unlink()
                guard.parent.rmdir()

                path = self.root / name
                path.parent.mkdir()
                path.write_text("not json")
                self.stopped(harness, "Guard setup stopped")
                path.unlink()
                path.symlink_to(self.config)
                self.stopped(harness, "symbolic link")
                path.unlink()
                path.parent.rmdir()
                path.parent.symlink_to(self.root / ".claude")
                self.stopped(harness, "must be a normal folder")
                path.parent.unlink()

    def test_linked_worktree_and_subfolder_are_refused(self):
        self.run_ok("git", "-c", "user.name=t", "-c", "user.email=t@example.com",
                    "commit", "-q", "--allow-empty", "-m", "start")
        self.run_ok("git", "worktree", "add", "-q", "../lane")
        self.assertIn("main checkout", self.tool("enable", "codex", self.root.parent / "lane").stderr)
        self.assertIn("project root", self.tool("enable", "codex", self.root / ".claude").stderr)

    def test_patterns_that_miss_the_sample_are_reported(self):
        with self.config.open("a") as file:
            file.write("DESTRUCTIVE_PATTERNS='DROP TABLE'\n")
        self.assertIn("UNVERIFIED", self.ok("check", "codex"))


class ClaudeCompatibility(Base):
    """Default installs do not get the adapter, and Claude Code installs keep working."""

    def test_default_install_stays_off_and_advanced_still_verifies(self):
        self.config.unlink()
        for level in "0123":
            self.run_ok("bash", ROOT / "scripts/install.sh", "--level", level, "--target", self.root)
        self.run_ok("python3", "-I", ROOT / "scripts/manage-hooks.py", "enable", "--advanced")
        for name in (".codex", ".agents", ".claude/hooks/native-guard-adapter.py"):
            self.assertFalse((self.root / name).exists(), name)
        settings = self.root / ".claude/settings.json"
        before = settings.read_bytes()
        verify = ("bash", ROOT / "scripts/verify-install.sh", "--level", "advanced", "--target", self.root)
        baseline = self.run_any(*verify)
        for harness in FILES:
            self.ok("enable", harness)
        self.assertEqual(settings.read_bytes(), before)
        after = self.run_any(*verify)
        self.assertEqual((after.returncode, after.stdout), (baseline.returncode, baseline.stdout))
        # Rerunning or removing the Claude Code setup leaves the native entries alone.
        self.run_ok("python3", "-I", ROOT / "scripts/manage-hooks.py", "enable", "--advanced")
        self.run_ok("python3", "-I", ROOT / "scripts/manage-hooks.py", "disable")
        for name in FILES.values():
            self.assertIn("native-guard-adapter.py", (self.root / name).read_text())


if __name__ == "__main__":
    unittest.main()
