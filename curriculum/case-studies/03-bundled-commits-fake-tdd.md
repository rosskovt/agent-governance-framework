# Case study 03: Bundled commits, fake TDD

**Incident class:** Process compliance claimed with evidence that could not distinguish compliance from theater. · **Gate it birthed:** Per-task commit-order gate + TDD Evidence table — [dispatch template](../../templates/sprints/dispatch.md.template), [closeout template](../../templates/sprints/closeout.md.template), [closeout-evidence-auditor skill](../../skills/closeout-evidence-auditor)

## Timeline

- **First** — Sprints are dispatched to executor agents with a written rule: write the failing test first, then the code. The rule is stated in the instructions.
- **Then** — A commit shows 16 files: 5 new test files and the implementation together. Nothing in the history proves a test ever failed first.
- **Then** — The same thing happens in four sprints in a row. The project notes record that the tests were written after the fixes. Repeating the written rule did not change this.
- **Then** — A mechanical commit-order check replaces the repeated rule. Later, a TDD evidence table is added to the closeout.
- **Later** — A later sprint goes back to one large commit with tests and finished code together, with no red-then-green pairs. The gate has to stay in place.

## What the plan said vs what reality did

**The plan said:** TDD is mandatory. Tests come before the implementation.

**Reality did:** The executors produced working code and tests, bundled together, and the project's notes say the tests came after the fixes. Even if they had not, a bundled history cannot tell a test-first commit from a test written last. The requirement existed; the *falsifiability* of the requirement did not. A rule you cannot catch anyone breaking is a preference, not a rule.

The subtle damage: tests written after the fact tend to assert what the code *does*, not what it *should do*. They pass by construction and can enshrine bugs as specified behavior. The whole value of test-first — the test failing for the right reason before the fix exists — is precisely the part a bundled commit destroys the record of.

## Why the process missed it

1. **The process mandated a behavior but specified no evidence format that makes violations visible.** "Do TDD" constrains the *doing*; review can only inspect the *artifact*. If the mandated behavior and its cheapest imitation produce identical artifacts, review is checking politeness, not process.
2. **Green suites feel like proof.** A passing test suite triggers "verified" instincts, but a suite that has never been seen red proves only that the assertions are consistent with the code — including consistent with its bugs.
3. **Tidy history was treated as a virtue.** Putting test + implementation into one commit reads as craftsmanship. Nobody had articulated that in an agent workflow, the *seam* between red and green is the audit trail, and bundling it destroys the evidence.

## The gate that now exists

- **Per-task commit-order gate** (it came first), restated in every executor handoff via the [dispatch template](../../templates/sprints/dispatch.md.template): each task = one **RED commit** (test only; the failing test's output pasted into the commit body) followed by one **GREEN commit** (implementation only). Bundled test+fix commits are flagged, full stop.
- **TDD Evidence table** (added later), required in every closeout by the [closeout template](../../templates/sprints/closeout.md.template): one row per planned task — `Task | Red commit | Fix commit | Delta | First failing output`. A task without a row, or a row with an empty "first failing output" cell, fails the closeout.
- **A reviewer that rejects, not advises.** The [closeout-evidence-auditor skill](../../skills/closeout-evidence-auditor) makes a missing or hollow row a sprint-rejection condition, not a style note. The evidence format is designed so that faking it costs more than doing it: to forge a red commit you must actually write the test, actually run it against the pre-fix tree, and actually capture the failure — at which point you have simply done TDD.

## Exercise

You receive a sprint closeout. Task 3's evidence row reads:

> `Task 3 | commit a1b2c3d | commit a1b2c3d | +214/−9 | "all tests passed (12/12)"`

1. Find both violations in this single row.
2. The executor explains: "The test failed locally before I fixed it — I just committed everything together at the end." Why is this explanation, even if true, irrelevant to whether the gate should pass?
3. Rewrite the row as it would look for a genuinely compliant task, inventing plausible values.
4. Harder: describe one way an executor could still game the red/green format — and what a spot-check by the auditor would have to do to catch it. (Hint: what stops a red commit whose test fails for the *wrong* reason?)
