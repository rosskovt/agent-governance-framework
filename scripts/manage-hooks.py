#!/usr/bin/env python3
"""Activate reviewed AGF hooks and undo only changes recorded by this checkout."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

FRAMEWORK = Path(__file__).resolve().parents[1]
SETTINGS = Path(".claude/settings.json")


def git(*args, missing=False):
    result = subprocess.run(["git", *args], stdout=subprocess.PIPE, text=True)
    if missing and result.returncode == 1:
        return None
    result.check_returncode()
    return result.stdout.rstrip("\n")


def load(path):
    if path.is_symlink():
        raise ValueError(f"refusing symbolic link {path}")
    if not path.exists():
        return {}
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError(f"expected a JSON object in {path}")
    return data


def save(path, data):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False, mode="w",
                                     encoding="utf-8") as file:
        tmp = Path(file.name)
        try:
            json.dump(data, file, indent=2, ensure_ascii=False)
            file.write("\n")
            file.close()
            if path.exists():
                tmp.chmod(path.stat().st_mode & 0o777)
            os.replace(tmp, path)
        finally:
            if tmp.exists():
                tmp.unlink()


def check_file(target, source):
    if (target.is_symlink() or not target.is_file() or not os.access(target, os.X_OK)
            or target.read_bytes() != source.read_bytes()):
        raise ValueError(f"{target} is missing, modified or not executable. Review it manually.")


def merge(settings, state):
    if Path(".claude/hooks").is_symlink():
        raise ValueError("refusing linked hooks directory")
    expected = load(FRAMEWORK / "hooks/settings.snippet.json")["hooks"]
    for script in (FRAMEWORK / "hooks").glob("*.sh"):
        check_file(Path(".claude/hooks") / script.name, script)
    state.setdefault("created_settings", not SETTINGS.exists())
    state.setdefault("created_hooks", "hooks" not in settings)
    added = state.setdefault("added", {})
    hooks = settings.setdefault("hooks", {})
    if not isinstance(hooks, dict):
        raise ValueError("settings.hooks must be an object")
    for event, entries in expected.items():
        if event not in hooks:
            created = state.setdefault("created_events", [])
            if event not in created:
                created.append(event)
        existing = hooks.setdefault(event, [])
        if not isinstance(existing, list):
            raise ValueError(f"hooks.{event} must be a list")
        for entry in entries:
            if entry not in existing:
                existing.append(entry)
                owned = added.setdefault(event, [])
                if entry not in owned:
                    owned.append(entry)


def remove(settings, state):
    hooks = settings.get("hooks", {})
    if not isinstance(hooks, dict):
        raise ValueError("settings.hooks must be an object")
    for event, entries in state["added"].items():
        existing = hooks.get(event, [])
        if not isinstance(existing, list):
            raise ValueError(f"hooks.{event} must be a list")
        for entry in entries:
            if entry in existing:
                existing.remove(entry)
        if not existing and event in state.get("created_events", []):
            hooks.pop(event, None)
    if not hooks and state.get("created_hooks"):
        settings.pop("hooks", None)
    if not settings and state.get("created_settings"):
        SETTINGS.unlink()
    else:
        save(SETTINGS, settings)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("action", choices=("enable", "disable"))
    cli.add_argument("--advanced", action="store_true")
    args = cli.parse_args()
    if Path(git("rev-parse", "--show-toplevel")).resolve() != Path.cwd():
        raise ValueError("run at the Git project root")
    gitdir = Path(git("rev-parse", "--absolute-git-dir"))
    if gitdir != Path(git("rev-parse", "--git-common-dir")).resolve():
        raise ValueError("manage shared Git hook settings from the main checkout")
    if Path(".claude").is_symlink():
        raise ValueError("refusing linked .claude directory")
    receipt = gitdir / "agf-hooks-v1.json"
    state = load(receipt)
    current = git("config", "--get", "core.hooksPath", missing=True)
    if args.action == "disable":
        if not state:
            print("No local receipt. Nothing changed.")
            return
        if "added" in state:
            settings = load(SETTINGS)
            if SETTINGS.exists():
                remove(settings, state)
        if state.get("git") and current == ".githooks":
            if git("config", "--local", "--get", "core.hooksPath", missing=True) == current:
                git("config", "--local", "--unset", "core.hooksPath")
        receipt.unlink()
        print("Removed recorded integrations. Kept project files and unrelated settings.")
        return

    config = Path(".claude/hooks.config")
    if config.is_symlink() or not config.is_file():
        raise ValueError("review a regular .claude/hooks.config before activation")
    default_hooks = gitdir / "hooks"
    existing = default_hooks.exists() and any(
        not p.name.endswith(".sample") for p in default_hooks.iterdir())
    activate = current is None and not existing
    if activate:
        directory = Path(".githooks")
        if directory.is_symlink() or {p.name for p in directory.iterdir()} != {"pre-commit", "pre-push"}:
            raise ValueError("unexpected .githooks contents. Review the integration manually.")
        for name in ("pre-commit", "pre-push"):
            check_file(directory / name, FRAMEWORK / "hooks" / name)
        state["git"] = True
    if args.advanced:
        settings = load(SETTINGS)
        merge(settings, state)
    # Write ownership first so an interrupted activation can be undone.
    if state:
        save(receipt, state)
    if args.advanced:
        save(SETTINGS, settings)
    if activate:
        git("config", "--local", "core.hooksPath", ".githooks")
        print("Enabled .githooks in local Git config.")
    else:
        print("Preserved existing Git hook configuration. Check integration separately.")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"Hook setup stopped: {error}")
