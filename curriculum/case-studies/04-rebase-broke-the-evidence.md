# Case study 04: The rebase that broke the evidence

**Incident class:** Automated verification passed on evidence that no longer existed — format checked, truth not. · **Gate it birthed:** SHA-truth verification — [verify-closeout.sh](../../scripts/verify-closeout.sh), [evidence concept doc](../../docs/concepts/05-evidence.md)

## Timeline

- **First** — A sprint runs by the book. A closeout ledger cites commit hashes as evidence, in the spirit of the gate from [case study 03](03-bundled-commits-fake-tdd.md).
- **Then** — Before the push, the branch is rebased. The rebase rewrites every commit on the branch — same diffs, new parents, therefore **new SHAs for every single commit**.
- **Then** — The closeout document still cites the *old* SHAs. Every row of the evidence table now points at commits that are no longer part of the branch.
- **The false green** — The automated closeout checker runs and **passes**. It only checks that each SHA cell holds something shaped like a SHA. Shape: perfect. Referents: dead.
- **The catch** — A stronger review model catches the problem before the push. No human saw an error message; the automated gate had already said "pass".

## What the plan said vs what reality did

**The plan (and the gate) said:** the closeout ledger must cite commit hashes, and the checker verifies the closeout before the sprint is accepted.

**Reality did:** The checker verified the *document*, not the *claims in it*. A rebase — the most ordinary git operation there is — invalidated every claim while leaving the document byte-for-byte untouched. The gate built to guarantee evidence integrity green-lit a closeout whose evidence was 100% dangling. It failed on exactly the axis it existed to protect: the difference between "the ledger says a commit exists" and "the commit exists."

## Why the process missed it

1. **The checker validated the artifact's shape instead of the claim's truth.** "Is there a table with SHA-looking strings in the right columns?" is a question about formatting. "Do these commits exist, are they reachable, and is red an ancestor of green?" is a question about reality. The first is easy to implement and feels like verification; it is actually lint. Format checks false-green precisely when it matters most — when the format is intact and the substance is gone.
2. **Nobody modeled rebase as a destructive operation against evidence.** Rebase doesn't touch files, so it doesn't pattern-match to "data loss." But any system that stores *references* to commits (a closeout, an audit log, a review verdict) has just had its foreign keys mass-invalidated. History rewriting is a mass mutation of the commit namespace; the closeout was an un-migrated consumer.
3. **Passing checker ≈ verified, in everyone's head.** Once an automated gate exists, humans stop doing the check it automates. That's the point of automation — and it means a gate that checks the wrong thing is strictly worse than no gate, because it replaces human suspicion with false confidence.

## The gate that now exists

[verify-closeout.sh](../../scripts/verify-closeout.sh) checks reality, not the report about reality. Per cited commit:

- **Commit exists:** `git cat-file -e <sha>` for both red and green.
- **Reachable from HEAD:** `git merge-base --is-ancestor <sha> HEAD` — a SHA that exists but isn't in the branch's history proves nothing about this branch.
- **Optional extra ideas (not part of the real fix):** check that red is an ancestor of green, and that red ≠ green, which would catch the bundled-commit dodge from case study 03.

Plus one procedural rule: **after any rebase, the evidence table is dead — regenerate it from the rewritten history and re-run the verifier.** The general principle, elaborated in [docs/concepts/05-evidence.md](../../docs/concepts/05-evidence.md): when a check can be answered by either inspecting a document or interrogating the system the document describes, interrogate the system. Format checks false-green; ask git, not the markdown.

## Exercise

Your team's deploy pipeline requires a "rollback verified" section in every release doc, containing the SHA of the last-known-good release and the output of a rollback dry run. The automated release gate checks that the section exists and is non-empty. List:

1. Three distinct ways this section can be simultaneously well-formed and false.
2. For each, the reality-interrogating check (a command, not a regex) that would catch it.
3. The rebase-equivalent event in this scenario — the routine operation that silently invalidates the section without editing it.
