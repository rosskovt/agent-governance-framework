#!/usr/bin/env python3
"""Read shell text for native-guard-adapter.py. It never runs or expands it.

It finds here-documents that write a file and commands that start apply_patch.
Best effort: an agent that wants to hide a write can.
"""
import os
import re

OPERATORS = ("&>>", "<<<", "<<-", "<<", ">>", ">|", ">&", "&>", "&&", "||", "|&",
             "<", ">", "|", "&", ";", "(", ")")
WRITES = (">", ">>", ">|", ">&", "&>", "&>>")
CLOSERS = ("}", ")", "done", "fi", "esac")
KEYWORDS = ("if", "then", "elif", "else", "while", "until", "do", "time", "!", "{")
READERS = ("rg", "grep", "egrep", "fgrep", "echo", "printf", "cat", "ls", "which", "type", "man", "git")
SHELLS = ("sh", "bash", "zsh", "dash", "ksh", "eval")
MOVES = re.compile(r"\b(cd|chdir|pushd|popd)\b")


def read_body(src, start, end_word, strip_tabs):
    """Return (body, position after it). With no closing line it runs to the end."""
    lines = []
    while start < len(src):
        end = src.find("\n", start)
        end = len(src) if end < 0 else end
        line = src[start:end]
        start = end + 1
        if strip_tabs:
            line = line.lstrip("\t")
        if line == end_word:
            break
        lines.append(line)
    return "\n".join(lines), start


def shell_lines(src):
    """Yield (tokens, bodies) for each shell line, without expanding anything.

    Quotes and comments are read as the shell reads them, also inside "$( )".
    A token is (kind, value); the kind is "op", "word" or "fd" (the 2 in 2>).
    """
    pos, quote, nest = 0, "", []
    tokens, word = [], None

    def flush():
        nonlocal word
        if word is not None:
            tokens.append(("word", word))
        word = None

    while pos < len(src):
        char = src[pos]
        if quote == "'":
            if char == "'":
                quote = ""
            else:
                word += char
        elif quote == '"':
            if char == '"':
                quote = ""
            elif char == "\\" and pos + 1 < len(src):
                pos += 1
                word += src[pos]
            elif src.startswith("$(", pos):
                pos += 1
                word += "$"  # keeps a computed file name visible as computed
                flush()
                tokens.append(("op", "("))
                nest.append('"')
                quote = ""
            else:
                word += char
        elif char in "'\"":
            quote, word = char, word or ""
        elif char == "\\":
            pos += 1
            if src[pos:pos + 1] != "\n":
                word = (word or "") + src[pos:pos + 1]
        elif char == "#" and word is None:
            end = src.find("\n", pos)
            pos = len(src) if end < 0 else end
            continue
        elif char == "\n":
            flush()
            bodies = []
            for (kind, op), (after, end_word) in zip(tokens, tokens[1:]):
                if kind == "op" and op in ("<<", "<<-") and after == "word":
                    body, pos = read_body(src, pos + 1, end_word, op == "<<-")
                    pos -= 1  # stay on the line end; the next body starts after it
                    bodies.append(body)
            yield tokens, bodies
            tokens = []
        elif char in " \t\r":
            flush()
        else:
            op = next((o for o in OPERATORS if src.startswith(o, pos)), None)
            if op is None:
                word = (word or "") + char
            else:
                if op[0] in "<>" and word is not None and word.isdigit():
                    tokens.append(("fd", word))
                    word = None
                flush()
                tokens.append(("op", op))
                pos += len(op) - 1
                if op == "(":
                    nest.append("")
                elif op == ")" and nest:
                    quote = nest.pop()
                    word = "" if quote else None
        pos += 1
    flush()
    yield tokens, []


def output_files(tokens):
    """File names a shell line writes to: > file, tee file, dd of=file."""
    found, command, before = [], "", ("", "")
    for i, (kind, value) in enumerate(tokens):
        if kind == "op" and value in WRITES:
            after = tokens[i + 1] if i + 1 < len(tokens) else ("", "")
            is_output = before[0] != "fd" or before[1] == "1"  # not 2> file
            to_number = value == ">&" and re.fullmatch(r"\d+|-", after[1])
            if is_output and after[0] == "word" and not to_number:
                found.append(after[1])
        elif kind == "op" and value[0] != "<":
            command = ""
        elif kind == "word" and not (before[0] == "op" and (before[1] in WRITES or before[1][0] == "<")):
            name = value.rsplit("/", 1)[-1]
            if command == "tee" and not value.startswith("-"):
                found.append(value)
            elif command == "dd" and value.startswith("of="):
                found.append(value[3:])
            elif not command and name in ("tee", "dd"):
                command = name
        before = (kind, value)
    return [name for name in found if not name.startswith("/dev/")]


def commands(src, moved=False, runs=True):
    """Yield (lines, moved, runs) for the command and for each script inside it.

    moved: a cd may have changed the folder, so relative names are unknown.
    runs: this text is a command, not only a string such as an echo argument.
    """
    lines = list(shell_lines(src))
    moved = moved or any(kind == "word" and MOVES.search(value) for tokens, _ in lines for kind, value in tokens)
    yield lines, moved, runs
    for tokens, bodies in lines:
        words = [value for kind, value in tokens if kind == "word"]
        shell = runs and any(os.path.basename(word) in SHELLS for word in words)
        for i, script in enumerate(bodies + words):
            heredoc = "<<" in script and "\n" in script
            inside = shell or runs and i >= len(bodies) and "`" in script  # "`command`" runs too
            if len(script) < len(src) and (heredoc or inside and "apply_patch" in script):
                yield from commands(script, moved, inside)


def heredoc_writes(lines):
    """Yield (file name, content) for each here-document that may reach a file.

    It prefers a false alarm to a miss: every body on a line is paired with
    every output file on that line, also when a program reads the body.
    """
    earlier, piped = [], False
    for tokens, bodies in lines:
        # "} > file" and "cat <<E |" + "tee file" name the file after the body.
        closes = any(value in CLOSERS and (i == 0 or tokens[i - 1] == ("op", ";"))
                     for i, (_, value) in enumerate(tokens))
        for name in output_files(tokens):
            for body in bodies + (earlier if piped or closes else []):
                yield name, body
        earlier += bodies
        piped = bool(tokens) and tokens[-1] in (("op", "|"), ("op", "|&"))


def starts_patch(lines):
    """True when a command may run apply_patch, also through a wrapper.

    Any command that names it counts, unless its program only reads or prints.
    """
    for tokens, _ in lines:
        program, before = "", ("", "")
        for kind, value in tokens:
            if kind == "op" and value[0] not in "<>" and value != "&>":
                program = ""
            elif kind == "word" and not (before[0] == "op" and before[1][0] in "<>"):
                if value.startswith("`"):
                    program = ""
                name = os.path.basename(value.strip("`"))
                if name in ("apply_patch", "applypatch") and program not in READERS:
                    return True
                if not program and value not in KEYWORDS and not re.match(r"\w+=", value):
                    program = name
            before = (kind, value)
    return False


def computed(name):
    """True when the shell or printf still has to work out this file name."""
    return not name or name[0] == "~" or bool(re.search(r"[$`*?\[{'\"\\%]", name))
