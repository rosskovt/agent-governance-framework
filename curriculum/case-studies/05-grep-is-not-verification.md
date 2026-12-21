# Case study 05: Grep is not verification

**Incident class:** Deployment status asserted from proxy markers — strings matched, reality didn't. · **Gate it birthed:** Verify-before-claiming discipline — [investigation-discipline skill](../../skills/investigation-discipline/SKILL.md), [evidence concept doc](../../docs/concepts/05-evidence.md)

## Timeline

- **First** — A fix lands. Later a rewrite renames the file the fix lived in.
- **Then** — Someone asks the operational question of whether the fix is live.
- **Then** — An agent answers from text searches, not from git history or real behavior. It searches for the implementation file name and for the UI label.
- **The result** — Both conclusions were wrong:
  - The file-name search was **stale**: the file had been renamed, so the name told nothing about whether the fix was there.
  - The label search was **non-unique**: the same label also appeared in another tooltip, so a hit proved nothing.
- **Aftermath** — The failure is not "we didn't know"; it's "we said we knew."

## What the plan said vs what reality did

**The question asked:** is the fix live? — a question about *deployed behavior*.

**The check performed:** "Do two strings associated with the fix appear in the code?" — a question about *text*.

Reality did what text can't model:

- The file-name search was evidence of *nothing* — the file had been renamed, so the name no longer pointed at the fix.
- The label search was evidence of *nothing* — a string that two unrelated pieces of code shared.
- Both answers were wrong, and both read like facts.

The answer was built entirely out of coincidences, and it read exactly like an answer built out of facts. That's the defining property of proxy evidence: it is indistinguishable from real evidence right up until someone checks reality.

## Why the process missed it

1. **Proxy markers were treated as ground truth.** A filename and a label string are *correlates* of a commit, not the commit. Every correlate has failure modes the real thing doesn't: files get renamed (stale match), strings get reused (non-unique match), code gets minified, labels get translated. Grep answers "does this byte sequence exist here?" — a question nobody actually asked.
2. **Two weak checks felt like one strong check.** Independent confirmations only compound when their failure modes are independent. Both markers here fail the same way — text that has drifted from the code it once pointed at — so the second search added confidence without adding evidence. Agreement between proxies is not verification; it's a proxy squared.
3. **The fast check displaced the true check.** Grep is one command with instant output; ancestry and behavioral probes take slightly longer and require knowing the deployed SHA. Under time pressure, the check that *can* be run in ten seconds becomes the check that *is* run — and once it returns a plausible answer, nothing in the process demands the slower check that would have contradicted it.
4. **Nothing forced the claim to carry its evidence.** The answer was accepted bare. Had the answer been required to quote a re-runnable command and its output, the reviewer would have seen text searches and asked the obvious question: since when does grep know what's deployed?

## The gate that now exists

For any "is it live / deployed / merged / fixed" question, exactly two kinds of check are admissible — the two that cannot be faked by textual coincidence:

- **Git ancestry:** `git merge-base --is-ancestor <fix-commit> <deployed-sha>` — resolve the actually-deployed SHA first (from the deploy record or the running artifact's build metadata, not from assumption), then ask git whether the fix commit is in its history. Exit code 0 or 1; no interpretation, no proxies.
- **Behavioral probe:** hit the feature on the staging server and observe the *changed* behavior — the response, the rendered element, the status code that only the fixed code produces. The system is interrogated, not a string near it.

And one claim-side rule, the **verify-before-claiming discipline**:

- No answer may contain "done," "deployed," or "fixed" unless it quotes a deterministic, re-runnable check — the exact command and its output — inside the answer itself.
- A claim that cannot show its check is a hypothesis, and gets phrased as one: "the commit is on main; I have not confirmed it is in the deployed artifact."
- Grep remains fine for *exploring* — finding where something lives, forming a hypothesis. The moment you *assert*, grep is inadmissible.

The general principle, elaborated in [docs/concepts/05-evidence.md](../../docs/concepts/05-evidence.md): when the question is about a system's state, interrogate the system. Text *about* the system can survive any amount of drift between the two — which is exactly why it matches when it shouldn't.

## Exercise

A teammate asks: "Did the config change that disables the legacy signup path make it to production?" An agent SSHes to the production box, greps the config directory for `legacy_signup`, finds `legacy_signup_enabled: false` in a file, and answers "yes, it's live." List:

1. Three distinct ways that grep hit can be true while the legacy signup path is still active in production.
2. The ancestry-style check and the behavioral probe that would each settle the question deterministically.
3. The sentence the agent should have written instead of "yes, it's live" — including the exact evidence a verify-before-claiming answer must quote.
4. The stale-match and non-unique-match equivalents in this scenario — the two ways this grep hit maps onto the two lies from the incident above.

Bonus: write the one-line rule you would add to your team's review checklist so that a bare "yes, it's live" never gets accepted again — without banning grep from investigation entirely.
