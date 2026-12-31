#!/usr/bin/env python3
"""Run the two AGF Advanced guards from a Codex or Antigravity PreToolUse hook.

Opt-in. It holds no patterns of its own: it turns the native event into the
Read / Grep / Bash / Write events the guards already understand, runs the guard
scripts beside this file with ../hooks.config, and turns a "deny" back into the
native format. See hooks/native/README.md for what is and is not covered.

In Claude Code the guards warn and let the call through when their config is
missing. Here every such problem is a denial: guard output on stderr, a missing
or empty file, a bad config, an unknown input shape or the time limit.

Exit code 42 means "finished"; the hook command treats every other code as a
denial, so an empty, cut-off or crashed adapter does not read as an allow.
"""
import argparse
import importlib.util
import json
import os
import re
import signal
import subprocess
import sys

DONE = 42
HERE = os.path.dirname(os.path.realpath(__file__))
CONFIG = os.path.join(os.path.dirname(HERE), "hooks.config")
WRITE_GUARD = "pre-write-destructive-scan.sh"
SECRET_GUARD = "pre-read-env-rewrite.sh"

# Loaded by its full path: python3 -I keeps this folder off the import path.
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("shell_text", os.path.join(HERE, "native-shell-text.py"))
shell_text = importlib.util.module_from_spec(spec)
spec.loader.exec_module(shell_text)

# Loads the config the way the guards do, then checks what they need from it.
# grep exits above 1, and [[ =~ ]] returns 2, only for an invalid pattern.
CHECK_CONFIG = r'''
. "$1" || exit 3
[ -n "${DESTRUCTIVE_PATTERNS:-}" ] && [ -n "${ENV_BLOCK_PATTERN:-}" ] || exit 4
for p in "$DESTRUCTIVE_PATTERNS" "$ENV_BLOCK_PATTERN" "${SCAN_EXEMPT_PATHS:-x}"; do
  printf 'x\n' | grep -qE -- "$p"; [ $? -le 1 ] || exit 5
done
[[ x =~ $ENV_BLOCK_PATTERN ]]; [ $? -le 1 ] || exit 5
printf ok
'''


class Blocked(Exception):
    """The call must not run; the message is the reason."""


def text(args, key):
    value = args.get(key)
    if not isinstance(value, str):
        raise Blocked(f"AGF guard: the call has no text field {key!r}; input format not supported")
    return value


# --- native events -> guard events ------------------------------------------

def folder(value, base=""):
    path = os.path.join(base, value) if isinstance(value, str) else ""
    if not os.path.isabs(path):
        raise Blocked("AGF guard: the call names no absolute working folder")
    return os.path.normpath(path)


def absolute(path, cwd):
    if not path.strip():
        raise Blocked("AGF guard: the call has an empty path; input format not supported")
    return os.path.normpath(os.path.join(cwd, path))


def write(path, cwd, content):
    """One Write event with the real path; the guard decides what is exempt.

    An unknown place (a relative name with cwd None) is sent as "/?". That is
    outside every project, so the guard never exempts it.
    """
    if not path.strip():
        raise Blocked("AGF guard: the call has an empty path; input format not supported")
    shown = "/?"
    if cwd or os.path.isabs(path):
        shown = os.path.realpath(os.path.join(cwd or "/", path))
    return WRITE_GUARD, {"tool_name": "Write", "tool_input": {"file_path": shown, "content": content}}


def patch_events(patch, cwd, shell=False):
    """One Write per file in the patch, holding only the lines it adds."""
    files = []
    for line in patch.split("\n"):
        line = line.rstrip("\r")
        header = re.match(r"\s*\*\*\* (Add File|Update File|Delete File|Move to):(.*)", line)
        if shell and (header or files) and "\\n" in line and line[:1] not in ("+", "-", " "):
            raise Blocked("AGF guard: the patch has \\n instead of line ends; patch format not supported")
        if header and header[1] == "Move to" and files:
            files[-1][0] = header[2].strip()
        elif header:
            files.append([header[2].strip(), []])
        elif line.startswith("+") and files:
            files[-1][1].append(line[1:])
    if not files:
        raise Blocked("AGF guard: no file found in the patch; patch format not supported")
    return [write("?", None, "\n".join(lines)) if shell and shell_text.computed(path)
            else write(path, cwd, "\n".join(lines)) for path, lines in files if lines]


def shell_events(command, cwd):
    events = [(SECRET_GUARD, {"tool_name": "Bash", "tool_input": {"command": command}, "cwd": cwd})]
    writes, patch = {}, None
    for lines, moved, runs in shell_text.commands(command):
        base = None if moved else cwd
        for name, body in shell_text.heredoc_writes(lines):
            unknown = shell_text.computed(name)
            writes["?" if unknown else name, None if unknown else base, body] = True
        if runs and "*** Begin Patch" in command and shell_text.starts_patch(lines):
            patch = patch_events(command, base, shell=True)
    return events + [write(*key) for key in writes] + (patch or [])


def codex_events(event):
    tool = text(event, "tool_name")
    if tool not in ("Bash", "apply_patch"):
        return []
    args = event.get("tool_input")
    if not isinstance(args, dict):
        raise Blocked("AGF guard: tool_input is missing; input format not supported")
    command, cwd = text(args, "command"), folder(event.get("cwd"))
    return shell_events(command, cwd) if tool == "Bash" else patch_events(command, cwd)


# Names in the current Antigravity hook docs first, then the older ones.
READS = {"read_file": "Path", "view_file": "AbsolutePath"}
EDITS = {"write_file": ("Path", "Content"), "edit_file": ("Path", "Replacement"),
         "write_to_file": ("TargetFile", "CodeContent"),
         "replace_file_content": ("TargetFile", "ReplacementContent")}


def antigravity_events(event):
    call = event.get("toolCall")
    if not isinstance(call, dict):
        raise Blocked("AGF guard: toolCall is missing; input format not supported")
    tool, args = text(call, "name"), call.get("args")
    if tool not in {*READS, *EDITS, "run_command", "multi_replace_file_content", "grep_search"}:
        return []
    if not isinstance(args, dict):
        raise Blocked("AGF guard: toolCall.args is missing; input format not supported")
    cwd = folder(event.get("cwd"))
    if tool == "run_command":
        return shell_events(text(args, "CommandLine"), folder(args.get("Cwd") or cwd, cwd))
    if tool in READS:
        path = absolute(text(args, READS[tool]), cwd)
        return [(SECRET_GUARD, {"tool_name": "Read", "tool_input": {"file_path": path}, "cwd": cwd})]
    if tool in EDITS:
        path, content = EDITS[tool]
        return [write(text(args, path), cwd, text(args, content))]
    if tool == "multi_replace_file_content":
        chunks = args.get("ReplacementChunks")
        if not isinstance(chunks, list) or not all(isinstance(c, dict) for c in chunks):
            raise Blocked("AGF guard: ReplacementChunks is not a list; input format not supported")
        content = "\n".join(text(chunk, "ReplacementContent") for chunk in chunks)
        return [write(text(args, "TargetFile"), cwd, content)]
    root, globs = absolute(text(args, "SearchPath"), cwd), args.get("Includes") or [""]
    if not isinstance(globs, list) or not all(isinstance(g, str) for g in globs):
        raise Blocked("AGF guard: Includes is not a list of names; input format not supported")
    return [(SECRET_GUARD, {"tool_name": "Grep", "tool_input": {"path": root, "glob": g, "literal": "1"}, "cwd": cwd})
            for g in together(globs)]


def together(globs):
    """Filters of one search as single globs; the guard blocks if any reads a secret.

    With a plain name in the list only named files are read, so "!x" can be left
    out. A list of "!x" only is joined to "!{x,y}", or a lone "!x" would block a
    search that another one keeps safe.
    """
    named = [g for g in globs if not g.startswith("!")]
    if named or len(globs) < 2 or any(c in g for g in globs for c in "{},"):
        return named or globs
    return ["!{" + ",".join(g[1:] for g in globs) + "}"]


# --- running the guards -----------------------------------------------------

def bash(args, data=b""):
    """Run bash in its own process group, so a timeout also stops its children."""
    env = {k: v for k, v in os.environ.items() if k not in ("CLAUDE_PROJECT_DIR", "BASH_ENV")}
    env["HOOKS_CONFIG"] = CONFIG
    proc = subprocess.Popen(["bash", *args], cwd=HERE, env=env, stdin=subprocess.PIPE,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
    try:
        out, err = proc.communicate(data)
        return proc.returncode, out.decode("utf-8", "replace"), err
    finally:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass


def usable(path):
    return os.path.isfile(path) and os.path.getsize(path) > 0


def run_guards(events):
    if not usable(CONFIG) or bash(["-c", CHECK_CONFIG, "check", CONFIG]) != (0, "ok", b""):
        raise Blocked("AGF guard: .claude/hooks.config is missing, empty or not valid, so nothing was "
                      "checked. A person must fix it or turn the AGF hook off.")
    for name, event in events:
        path = os.path.join(HERE, name)
        if not usable(path):
            raise Blocked(f"AGF guard: guard script {name} is missing or empty")
        code, out, err = bash([path], json.dumps(event).encode())
        if (code, out, err) == (0, "", b""):
            continue
        try:
            answer = json.loads(out)["hookSpecificOutput"]
            reason = answer["permissionDecisionReason"] if answer["permissionDecision"] == "deny" else ""
        except (ValueError, KeyError, TypeError):
            reason = ""
        if code or err or not reason:
            reason = f"AGF guard: guard script failed ({name}), so the call was not checked"
        raise Blocked(reason)


def on_alarm(_signum, _frame):
    raise Blocked("AGF guard: time limit reached before the check finished")


def main():
    cli = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    cli.add_argument("--harness", required=True, choices=("codex", "antigravity"))
    cli.add_argument("--timeout", type=int, default=20,
                     help="seconds for the whole check; keep it below the hook timeout")
    args = cli.parse_args()
    if args.timeout < 1:
        cli.error("--timeout must be 1 or more")
    reason = None
    try:
        signal.signal(signal.SIGALRM, on_alarm)
        signal.alarm(args.timeout)
        event = json.loads(sys.stdin.buffer.read())
        if not isinstance(event, dict):
            raise ValueError
        events = codex_events(event) if args.harness == "codex" else antigravity_events(event)
        if events:
            run_guards(events)
        signal.alarm(0)
    except Blocked as blocked:
        reason = str(blocked)
    except ValueError:
        reason = "AGF guard: the hook input is not valid JSON"
    except Exception as error:  # a bug here must block, not allow
        reason = f"AGF guard: internal error ({type(error).__name__})"
    signal.alarm(0)
    if args.harness == "antigravity":
        print(json.dumps({"decision": "deny", "reason": reason} if reason else {}))
    elif reason:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
                                                 "permissionDecision": "deny",
                                                 "permissionDecisionReason": reason}}))
    sys.stdout.flush()
    return DONE


if __name__ == "__main__":
    sys.exit(main())
