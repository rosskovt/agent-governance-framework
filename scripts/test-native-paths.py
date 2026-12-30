#!/usr/bin/env python3
"""Exempt paths count inside the project only, and a mention is not a patch.

Uses the simulated harness of test-native-guards.py; no real agent is started.
Usage: python3 scripts/test-native-paths.py
"""
import importlib.util
from pathlib import Path
import sys
import unittest

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("guards", Path(__file__).with_name("test-native-guards.py"))
guards = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guards)
BAD, WRITE_DENY = guards.BAD, guards.WRITE_DENY
PARENTS = ("plain", "docs", "memory", "notes.md")  # "plain" is the control


def heredoc(path, content=BAD):
    return f"cat > {path} <<'EOF'\n{content}\nEOF"


class Base(guards.Base):
    def under(self, harness, parent, enable=True):
        """A project whose parent folder has this name, moved there before enable."""
        project = self.project(harness, enable=False)
        root = project.root.parent / parent / "project"
        root.parent.mkdir()
        project.root.rename(root)
        project.hooks = root / project.hooks.relative_to(project.root)
        project.root = root
        if enable:
            project.output = project.setup("enable").stdout
        return project

    def everywhere(self, parents=PARENTS):
        for harness in guards.HARNESSES:
            for parent in parents:
                with self.subTest(harness=harness, parent=parent):
                    yield self.under(harness, parent)


class ProjectRoot(Base):
    def test_parent_folder_does_not_exempt_the_project(self):
        for p in self.everywhere():
            self.assertEqual(p.output.count("  blocked: "), 6)
            self.assertNotIn("UNVERIFIED", p.output)
            self.denied(p.create("scripts/x.sql", BAD), WRITE_DENY)
            self.denied(p.create(p.root / "scripts/x.sql", BAD), WRITE_DENY)
            self.denied(p.edit("scripts/x.sql", BAD), WRITE_DENY)
            self.denied(p.shell(heredoc("scripts/x.sql")), WRITE_DENY)
            self.denied(p.shell(heredoc(f"'{p.root}/scripts/x.sql'")), WRITE_DENY)
            nested = p.root / "scripts"
            nested.mkdir()
            self.denied(p.shell(heredoc("x.sql"), nested), WRITE_DENY)
            self.denied(p.shell(heredoc("../x.sql"), p.root / "docs"), WRITE_DENY)

    def test_exempt_paths_inside_the_project_still_work(self):
        for p in self.everywhere():
            for path in ("docs/x.sql", "memory/x.sql", "src/notes.md", p.root / "docs/x.sql"):
                with self.subTest(path=path):
                    self.assertIsNone(p.create(path, BAD))
                    self.assertIsNone(p.edit(path, BAD))
                    self.assertIsNone(p.shell(heredoc(f"'{path}'")))
            self.assertIsNone(p.shell(heredoc("x.sql"), p.root / "docs"))
            # "cd" inside the written text is not a change of folder.
            self.assertIsNone(p.shell(heredoc("docs/x.sql", f"cd app\n{BAD}")))

    def test_outside_and_unresolved_targets_are_never_exempt(self):
        for p in self.everywhere(("plain", "docs")):
            outside = p.root.parent / "docs"
            outside.mkdir()
            for target in (outside / "x.sql", outside / "x.md", "../docs/x.md"):
                with self.subTest(target=target):
                    self.denied(p.create(target, BAD), WRITE_DENY)
                    self.denied(p.shell(heredoc(f"'{target}'")), WRITE_DENY)
            self.denied(p.shell(heredoc("x.sql"), outside), WRITE_DENY)
            for command in (heredoc('"$DIR/docs/x.sql"'), heredoc('"docs/$NAME.md"'), heredoc("~/docs/x.md"),
                            heredoc('"docs/$(cat name).md"'), heredoc("docs/`cat name`.md"),
                            "cd ..\n" + heredoc("docs/x.md"), "eval 'cd ..'; " + heredoc("docs/x.md")):
                with self.subTest(command=command):
                    self.denied(p.shell(command), WRITE_DENY)

    def test_links_count_by_where_they_lead(self):
        for p in self.everywhere(("plain",)):
            alias = p.root.parent / "alias"
            alias.symlink_to(p.root)
            self.assertIsNone(p.create(alias / "docs/x.sql", BAD))
            self.denied(p.create(alias / "x.sql", BAD), WRITE_DENY)
            (p.root / "docs/out").symlink_to(p.root.parent)
            self.denied(p.create("docs/out/x.sql", BAD), WRITE_DENY)

    def test_preflight_tells_the_truth(self):
        for harness in guards.HARNESSES:
            with self.subTest(harness=harness):
                p = self.under(harness, "docs", enable=False)
                config = p.root / guards.CONFIG
                good = config.read_text()
                config.write_text(good + "SCAN_EXEMPT_PATHS='scripts/'\n")
                out = p.setup("check").stdout
                self.assertIn("UNVERIFIED: a file-tool write", out)
                self.assertIn("UNVERIFIED: a shell write", out)
                config.write_text(good + "ENV_BASH_GUARD='off'\n")
                out = p.setup("check").stdout
                self.assertIn("UNVERIFIED: a shell read", out)
                self.assertNotIn("UNVERIFIED: a shell write", out)


class PatchText(Base):
    def test_a_mention_is_not_a_patch(self):
        for p in self.both():
            for command in ("rg -F '*** Begin Patch' scripts", "echo '*** Begin Patch'",
                            "rg apply_patch . && echo '*** Begin Patch'",
                            f"echo 'apply_patch\n*** Begin Patch\n*** Add File: a.sql\n+{BAD}'",
                            f"printf '*** Begin Patch\n*** Add File: a.sql\n+{BAD}\n'"):
                with self.subTest(command=command):
                    self.assertIsNone(p.shell(command))

    def test_a_shell_patch_is_checked(self):
        patch = f"*** Begin Patch\n*** Add File: %s\n+{BAD}\n*** End Patch"
        sql, doc = patch % "a.sql", patch % "docs/a.sql"
        for p in self.both():
            for command in (f"apply_patch <<'P'\n{sql}\nP", f"apply_patch '{sql}'",
                            f"cat <<'P' | apply_patch\n{sql}\nP", f"X=1 /opt/bin/apply_patch <<'P'\n{sql}\nP",
                            f"<<'P' timeout 9 apply_patch\n{sql}\nP",
                            f"T='{sql}'\napply_patch \"$T\"", f"if true; then apply_patch <<'P'\n{sql}\nP\nfi",
                            f"bash -lc \"apply_patch '{sql}'\"", f"cd .. && apply_patch <<'P'\n{doc}\nP"):
                with self.subTest(command=command):
                    self.denied(p.shell(command), WRITE_DENY)
            self.assertIsNone(p.shell(f"apply_patch <<'P'\n{doc}\nP"))
        for body in ("*** Begin Patch\n*** End Patch", "*** Begin Patch\n*** New Thing: a\n+x"):
            self.denied(self.project("codex").call("apply_patch", {"command": body}), "patch")

    def test_a_shell_patch_that_cannot_be_read_is_blocked(self):
        flat = "*** Begin Patch\\n*** Add File: a.sql\\n+" + BAD + "\\n*** End Patch"
        for p in self.both():
            for command in (f"printf '{flat}' | apply_patch", f"apply_patch $'{flat}'",
                            f"printf '*** Begin Patch\n*** Add File: a.sql\\n+{BAD}\\n' | apply_patch",
                            f"printf '*** Begin Patch\n*** Update File: a.sql\n@@\\n+{BAD}\\n' | apply_patch"):
                with self.subTest(command=command):
                    self.denied(p.shell(command), "patch format not supported")
            self.assertIsNone(p.shell("cat > docs/a.md <<'E'\napply_patch '*** Begin Patch'\nE"))

    def test_computed_names_in_a_shell_patch_are_never_exempt(self):
        for p in self.both():
            for name in ("docs/$D/a.sql", "docs/`cat d`/a.sql", "docs/$(cat d).md", "docs/'..'/a.sql", "docs/%s/a.sql"):
                with self.subTest(name=name):
                    self.denied(p.shell(f"apply_patch <<P\n*** Begin Patch\n*** Add File: {name}\n+{BAD}\nP"), WRITE_DENY)
        # The native tool expands nothing, so there the name is literal.
        self.assertIsNone(self.project("codex").patch(f"*** Add File: docs/$D/a.sql\n+{BAD}\n"))

    def test_wrapped_patch_commands_are_checked(self):
        patch = f"*** Begin Patch\n*** Add File: a.sql\n+{BAD}\n*** End Patch"
        for p in self.both():
            for start in ("/usr/bin/env apply_patch", "sudo -u me apply_patch", "timeout -k 5 1.5m apply_patch",
                          "until apply_patch", "elif apply_patch", "xargs -0 apply_patch", "stdbuf -o L apply_patch", "echo `apply_patch", "echo \"`apply_patch"):
                with self.subTest(start=start):
                    self.denied(p.shell(f"{start} <<'P'\n{patch}\nP"), WRITE_DENY)
            for command in ("if rg -q apply_patch src; then echo '*** Begin Patch'; fi",
                            "git log --grep apply_patch && git log --grep '*** Begin Patch'"):
                with self.subTest(command=command):
                    self.assertIsNone(p.shell(command))


if __name__ == "__main__":
    unittest.main()
