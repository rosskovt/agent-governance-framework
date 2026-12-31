#!/usr/bin/env python3
"""Compare the secret-file guard with what searches really read. Made-up data only.

    python3 docs/evidence/claude-grep-probe.py [GUARD.sh ...]

1. Claude Code's own Grep tool. A fake API on 127.0.0.1 answers instead of a
   model and asks for fixed Grep calls. Claude Code runs with an empty home
   folder and a dummy key, so no account, setting or model is used.
2. Shell "rg" commands, with the ripgrep inside Claude Code and, if RG is set,
   with that ripgrep binary too.

Each guard gets the same calls. "missed": a secret was read, the guard allowed.
"extra": no secret was read, the guard blocked.
"""
import itertools, json, os, shlex, subprocess, sys, tempfile, threading
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

CLAUDE = os.path.realpath(os.environ.get("CLAUDE") or Path.home() / ".local/bin/claude")
GUARDS = sys.argv[1:] or ["hooks/pre-read-env-rewrite.sh"]
SECRETS = (".env", "config/.env", "config/in/.env", "config/in/deep/.env")
# name: ignore files of the project
LAYOUTS = {
    "nothing ignored": {}, "root .env": {".gitignore": ".env\n"}, "root config/*": {".gitignore": "config/*\n"},
    "root /config/.env": {".gitignore": "/config/.env\n"}, "root in/": {".gitignore": "in/\n"},
    "root config/": {".gitignore": "config/\n"}, "info/exclude": {".git/info/exclude": ".env\n"},
    "config .env": {"config/.gitignore": ".env\n"}, "root and config": {".gitignore": ".env\n", "config/.gitignore": ".env\n"},
    "config takes back": {".gitignore": ".env\n", "config/.gitignore": "!.env\n"},
    ".ignore takes back": {".gitignore": ".env\n", ".ignore": "!.env\n"}, "in .env": {"config/in/.gitignore": ".env\n"},
}
FILTERS = ("", "!*.md", "*.md", "!.env", "*.md .env", "* !.env", "config/**", "/config/**", "*.{ts,md}", "in/**")
PATHS = ("", ".", "src", "config", "config/in", "config/in/deep")
SHELL_FILTERS = ("", "config/**", "/config/**", "config/*", "config/**/.en*", "config/in/**", ".e*", "*", "**/*", "*.ts", "*.{ts,md}",
                 "src/**", "config/*.md", "config", "!*.md", "!.env*", "/.e*", "in/**", "CONFIG/**", "*.EN*", "!.ENV*")


def project(ignore, secrets=SECRETS):
    root = Path(tempfile.mkdtemp(prefix="agf-probe-")).resolve()
    subprocess.run(["git", "init", "-q", root], check=True)
    files = {f: "FAKE\n" for f in (*secrets, "a.md", "src/a.ts", "config/c.md", "config/in/e.md", "config/in/deep/f.md")}
    for name, text in {**files, **ignore, ".claude/hooks.config": "ENV_BLOCK_PATTERN='\\.env$'\n"}.items():
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        (root / name).write_text(text)
    return root


def reads_secret(output):
    return any(line.endswith(".env") for line in output.splitlines())


def blocked(guard, root, tool, args):
    env = {**os.environ, "CLAUDE_PROJECT_DIR": str(root), "HOOKS_CONFIG": str(root / ".claude/hooks.config")}
    out = subprocess.run(["bash", os.path.abspath(guard)], cwd=root, env=env, capture_output=True, text=True,
                         input=json.dumps({"tool_name": tool, "cwd": str(root), "tool_input": args}))
    assert not out.stderr, out.stderr
    return '"deny"' in out.stdout


def real_grep(root, calls):
    """Run each Grep call in the real Claude Code; returns the tool's answers."""
    answers = {}

    class Api(BaseHTTPRequestHandler):
        def log_message(self, *_): pass

        def do_POST(self):
            body = json.loads(self.rfile.read(int(self.headers.get("content-length", 0))) or b"{}")
            blocks = [b for m in body.get("messages", []) if isinstance(m["content"], list) for b in m["content"]]
            for b in blocks:
                if b.get("type") == "tool_result":
                    text = b["content"]
                    answers[b["tool_use_id"]] = text if isinstance(text, str) else "".join(x.get("text", "") for x in text)
            ask = not answers and any(t.get("name") == "Grep" for t in body.get("tools", []))
            events = [("message_start", {"message": {"id": "m", "type": "message", "role": "assistant", "model": body.get("model"),
                       "content": [], "stop_reason": None, "stop_sequence": None, "usage": {"input_tokens": 1, "output_tokens": 1}}})]
            for i, call in enumerate(calls if ask else [None]):
                start = {"type": "text", "text": ""} if call is None else {"type": "tool_use", "id": f"toolu_{i}", "name": "Grep", "input": {}}
                delta = {"type": "text_delta", "text": "ok"} if call is None else {"type": "input_json_delta", "partial_json": json.dumps(call)}
                events += [("content_block_start", {"index": i, "content_block": start}),
                           ("content_block_delta", {"index": i, "delta": delta}), ("content_block_stop", {"index": i})]
            events += [("message_delta", {"delta": {"stop_reason": "tool_use" if ask else "end_turn", "stop_sequence": None},
                        "usage": {"output_tokens": 1}}), ("message_stop", {})]
            self.send_response(200)
            self.send_header("content-type", "text/event-stream")
            self.end_headers()
            for name, data in events:
                self.wfile.write(f"event: {name}\ndata: {json.dumps({'type': name, **data})}\n\n".encode())

    api = ThreadingHTTPServer(("127.0.0.1", 0), Api)
    threading.Thread(target=api.serve_forever, daemon=True).start()
    home = tempfile.mkdtemp(prefix="agf-probe-home-")
    env = {"PATH": "/usr/bin:/bin", "HOME": home, "CLAUDE_CONFIG_DIR": home, "ANTHROPIC_API_KEY": "dummy",
           "ANTHROPIC_BASE_URL": f"http://127.0.0.1:{api.server_port}", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
           "DISABLE_AUTOUPDATER": "1"}
    subprocess.run([CLAUDE, "-p", "x", "--tools", "Grep", "--allowedTools", "Grep", "--strict-mcp-config",
                    "--no-session-persistence"], cwd=root, env=env, stdin=subprocess.DEVNULL, capture_output=True, timeout=100)
    api.shutdown()
    assert len(answers) == len(calls), f"{len(answers)} answers for {len(calls)} calls"
    return [answers[f"toolu_{i}"] for i in range(len(calls))]


def score(title, cases, pool):
    print(f"\n{title}: {len(cases)} calls, a secret was read in {sum(c[4] for c in cases)}")
    before = None
    for guard in GUARDS:
        verdicts = list(pool.map(lambda c: blocked(guard, *c[1:4]), cases))
        missed = [c[0] for c, v in zip(cases, verdicts) if c[4] and not v]
        extra = [c[0] for c, v in zip(cases, verdicts) if v and not c[4]]
        print(f"  {guard}: missed {len(missed)}, extra {len(extra)}")
        lists = [("missed", missed), ("extra", extra)]
        if before is not None:  # a second guard: also what changed
            lists = [("missed", missed), ("new extra", [e for e in extra if e not in before])]
            print(f"    against the first guard: {len(lists[1][1])} new extra, {len([e for e in before if e not in extra])} extra gone")
        before = extra if before is None else before
        for word, names in lists:
            for name in names[:int(os.environ.get("SHOW", "6"))]:
                print(f"    {word}: {name}")


def grep_cases(item):
    name, ignore = item
    # one secret for each project, or one block could hide another miss
    cases = []
    for secret in SECRETS:
        root = project(ignore, (secret,))
        calls = [{"pattern": "FAKE", "output_mode": "files_with_matches", **({"glob": g} if g else {}), **({"path": p} if p else {})}
                 for g, p in itertools.product(FILTERS, PATHS)]
        for call, answer in zip(calls, real_grep(root, calls)):
            assert answer.startswith(("Found", "No files")), answer
            cases.append((f"[{name}; {secret}] path={call.get('path', '-')} glob={call.get('glob', '-')}", root, "Grep", call, reads_secret(answer)))
    return cases


def shell_cases(root, secret):
    cases, tools = [], [f"exec -a rg {shlex.quote(CLAUDE)}"] + ([shlex.quote(os.environ["RG"])] if os.environ.get("RG") else [])
    forms = [("-g {}", ""), ("-g {}", " -g '!.env*'"), ("-g {}", " -g '*.ts'"), ("-ng {}", ""), ("-g{}", ""), ("--iglob {}", ""),
             ("--iglob={}", " -g '!.env*'"), ("-g {}", " --iglob '!.env*'"), ("--hidden --glob={}", ""), ("--hidden --iglob {}", " -g '!*.ts'")]
    for g, (form, extra), path in itertools.product(SHELL_FILTERS, forms, ("", " config")):
        args = f"{form.format(shlex.quote(g)) if g else ''}{extra} FAKE{path}"
        read = False
        for tool in tools:
            out = subprocess.run(["bash", "-c", f"{tool} --no-config -l {args}{'' if path else ' ./'}"], cwd=root, capture_output=True, text=True)
            read = read or reads_secret(out.stdout)
        cases.append((f"[{secret}] rg {args}", root, "Bash", {"command": f"rg {args}"}, read))
    return cases


if __name__ == "__main__":
    print(subprocess.run([CLAUDE, "--version"], capture_output=True, text=True).stdout.strip())
    with ThreadPoolExecutor(6) as pool, ThreadPoolExecutor(8) as guards:
        found = list(pool.map(grep_cases, LAYOUTS.items()))
        score("Claude Code Grep", [c for cases in found for c in cases], guards)
        shells = pool.map(lambda s: shell_cases(project({".gitignore": ".env\n"}, (s,)), s), (*SECRETS, "prod.env", "config/in/prod.env"))
        score("Shell rg with a filter, with and without --hidden", [c for cases in shells for c in cases], guards)
