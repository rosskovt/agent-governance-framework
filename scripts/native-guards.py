#!/usr/bin/env python3
"""Turn the AGF guards on or off for Codex or Antigravity in one project.

usage: python3 -I "$FW/scripts/native-guards.py" {check|enable|disable} --harness {codex|antigravity}

Run it at the root of the main checkout.
  check    changes nothing in the project. It names what enable would do and
           tries the guards with your config in a temporary folder.
  enable   the same check, then copies up to 4 scripts to .claude/hooks/ and
           adds one entry to .codex/hooks.json or .agents/hooks.json.
  disable  removes that entry only. The scripts and your config stay.

It never overwrites a file, changes another hook, touches your home folder or
marks anything as trusted. check and enable run .claude/hooks.config in a shell,
as the guards do, so read that file first.
"""
import argparse
import importlib.util
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

FRAMEWORK = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("manage_hooks", FRAMEWORK / "scripts/manage-hooks.py")
shared = importlib.util.module_from_spec(spec)
sys.dont_write_bytecode = True
spec.loader.exec_module(shared)

CONFIG = Path(".claude/hooks.config")
SCRIPTS = ("native/native-guard-adapter.py", "native/native-shell-text.py",
           "pre-write-destructive-scan.sh", "pre-read-env-rewrite.sh")
HOOK_FILES = {"codex": Path(".codex/hooks.json"), "antigravity": Path(".agents/hooks.json")}
NAME = "agf-native-guards"
TRUST = {
    "codex": "Start Codex in this checkout, open /hooks, read the new hook and trust it. Until then Codex skips it.",
    "antigravity": "Trust the workspace, then look for agf-native-guards in the active hooks (/hooks in the CLI).",
}


def installed(script):
    return Path(".claude/hooks") / Path(script).name


def example(harness):
    """Return the AGF entry for this harness from the framework's example file."""
    data = shared.load(FRAMEWORK / f"hooks/native/{harness}-hooks.example.json")
    return data[NAME] if harness == "antigravity" else data["hooks"]["PreToolUse"][0]


def add(harness, data, entry):
    """Add the entry to the hook file data. Return False if it is there."""
    if harness == "antigravity":
        if NAME in data and data[NAME] != entry:
            raise ValueError(f"{HOOK_FILES[harness]} has a different {NAME} entry. Review it manually.")
        fresh = NAME not in data
        data[NAME] = entry
        return fresh
    hooks = data.setdefault("hooks", {})
    groups = hooks.setdefault("PreToolUse", []) if isinstance(hooks, dict) else None
    if not isinstance(groups, list):
        raise ValueError("hooks.PreToolUse in .codex/hooks.json must be a list")
    if entry in groups:
        return False
    if "native-guard-adapter.py" in json.dumps(groups):
        raise ValueError(".codex/hooks.json has a different AGF entry. Review it manually.")
    groups.append(entry)
    return True


def remove(harness, data, entry):
    """Remove the recorded entry. Return False if it is gone or was changed."""
    if harness == "antigravity":
        if data.get(NAME) != entry:
            return False
        del data[NAME]
        return True
    hooks = data.get("hooks")
    groups = hooks.get("PreToolUse") if isinstance(hooks, dict) else None
    if not isinstance(groups, list) or entry not in groups:
        return False
    groups.remove(entry)
    if not groups:
        del hooks["PreToolUse"]
    if not hooks:
        del data["hooks"]
    return True


def ask(adapter, harness, root, kind, content):
    """Send one made-up call to the adapter; nothing runs. Return the denial or None."""
    path = "scripts/agf-check.sql"
    if kind == "a file-tool write":
        call = (("apply_patch", {"command": f"*** Begin Patch\n*** Add File: {path}\n+{content}\n*** End Patch\n"})
                if harness == "codex" else ("write_file", {"Path": f"{root}/{path}", "Content": content}))
    else:
        command = content if kind == "a shell read" else f"cat > {path} <<'EOF'\n{content}\nEOF"
        call = (("Bash", {"command": command}) if harness == "codex"
                else ("run_command", {"CommandLine": command}))
    event = ({"tool_name": call[0], "tool_input": call[1], "cwd": str(root)} if harness == "codex"
             else {"cwd": str(root), "toolCall": {"name": call[0], "args": call[1]}})
    done = subprocess.run([sys.executable, "-I", str(adapter), "--harness", harness],
                          input=json.dumps(event), stdout=subprocess.PIPE, text=True)
    if done.returncode != 42:
        raise ValueError("the adapter did not finish")
    answer = json.loads(done.stdout or "{}")
    return answer.get("reason") or answer.get("hookSpecificOutput", {}).get("permissionDecisionReason")


def try_guards(root, harness):
    """Try the guards installed under root. Return one report line per sample."""
    adapter, report = root / installed(SCRIPTS[0]), []
    for kind, harmless, bad in (
        ("a file-tool write", "SELECT 1;", "DELETE FROM agf_check;"),
        ("a shell write", "SELECT 1;", "DELETE FROM agf_check;"),
        ("a shell read", "git status", "cat .env"),
    ):
        reason = ask(adapter, harness, root, kind, harmless)
        if reason:
            raise ValueError(f"{kind} that is harmless was blocked: {reason}")
        reason = ask(adapter, harness, root, kind, bad)
        if reason and reason.startswith("AGF guard:"):
            raise ValueError(f"{kind} could not be checked: {reason}")
        what = f"{kind} ({bad}" + (")" if bad == "cat .env" else " in scripts/agf-check.sql)")
        report.append(f"  blocked: {what}" if reason else f"  UNVERIFIED: {what} is not blocked by your settings")
    return report


def preflight(harness):
    """Stop on anything enable could not do safely. Return the scripts to copy."""
    for path in (Path(".claude"), Path(".claude/hooks"), HOOK_FILES[harness].parent):
        if path.is_symlink() or (path.exists() and not path.is_dir()):
            raise ValueError(f"{path} must be a normal folder")
    if CONFIG.is_symlink() or not CONFIG.is_file():
        raise ValueError(f"{CONFIG} is missing. Install the Intermediate level, or copy "
                         "hooks/hooks.config.example there, and review it first.")
    missing = []
    for script in SCRIPTS:
        target = installed(script)
        if target.exists() or target.is_symlink():
            shared.check_file(target, FRAMEWORK / "hooks" / script)
            print(f"  same as the framework copy: {target}")
        else:
            missing.append(script)
            print(f"  to add: {target}")
    with tempfile.TemporaryDirectory(prefix="agf-native-") as tmp:
        # Below the same parent folder names as this project, so that a parent
        # called docs or memory has the same effect here as after enable.
        root = Path(tmp).resolve() / Path.cwd().relative_to("/")
        hooks = root / ".claude/hooks"
        hooks.mkdir(parents=True)
        for script in SCRIPTS:
            shutil.copy2(FRAMEWORK / "hooks" / script, hooks)
        shutil.copyfile(CONFIG, hooks.parent / "hooks.config")
        print("  simulated calls with your config, in a temporary copy of the guards:")
        print("\n".join(try_guards(root, harness)))
    inline = Path(".codex/config.toml")
    if harness == "codex" and inline.is_file() and "hooks" in inline.read_text(encoding="utf-8"):
        print("  NOTE: .codex/config.toml mentions hooks. Codex runs hooks from both files; check that none are off or doubled.")
    return missing


def disable(harness, path, data, receipt, state):
    if harness not in state:
        print("No local receipt. Nothing changed.")
        return
    record = state.pop(harness)
    if remove(harness, data, record["entry"]):
        if not data and record["created"]:
            path.unlink()
        else:
            shared.save(path, data)
        print(f"Removed the AGF entry from {path}. Scripts in .claude/hooks/ and your config stay.")
    else:
        print(f"The AGF entry in {path} is gone or was changed. Nothing removed; review it manually.")
    if state:
        shared.save(receipt, state)
    else:
        receipt.unlink()


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("action", choices=("check", "enable", "disable"))
    cli.add_argument("--harness", required=True, choices=tuple(HOOK_FILES))
    args = cli.parse_args()
    if Path(shared.git("rev-parse", "--show-toplevel")).resolve() != Path.cwd():
        raise ValueError("run at the Git project root")
    gitdir = Path(shared.git("rev-parse", "--absolute-git-dir"))
    if gitdir != Path(shared.git("rev-parse", "--git-common-dir")).resolve():
        raise ValueError("run in the main checkout, not in a linked worktree")
    path = HOOK_FILES[args.harness]
    if path.parent.is_symlink():
        raise ValueError(f"{path.parent} must be a normal folder")
    receipt = gitdir / "agf-native-guards-v1.json"
    state, data = shared.load(receipt), shared.load(path)
    if args.action == "disable":
        disable(args.harness, path, data, receipt, state)
        return

    created, entry = not path.exists(), example(args.harness)
    missing = preflight(args.harness)
    fresh = add(args.harness, data, entry)
    print(f"  {'to add' if fresh else 'already there'}: the AGF entry in {path}")
    if args.action == "check":
        print("Check passed. Nothing in the project was changed.")
        return
    Path(".claude/hooks").mkdir(exist_ok=True)
    for script in missing:
        shutil.copy2(FRAMEWORK / "hooks" / script, installed(script))
    try:
        report = try_guards(Path.cwd(), args.harness)
    except Exception:
        for script in missing:
            installed(script).unlink()
        raise
    print("  the same simulated calls with the installed guards:")
    print("\n".join(report))
    if fresh:
        # Ownership first, so an interrupted run can still be undone.
        state[args.harness] = {"entry": entry, "created": created}
        shared.save(receipt, state)
        path.parent.mkdir(exist_ok=True)
        shared.save(path, data)
    print(f"Installed, not yet proven. {TRUST[args.harness]}")
    print("Then run the ON/OFF check in hooks/native/README.md of the framework.")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"Guard setup stopped: {error}")
