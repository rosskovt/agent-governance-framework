# Case study 09: Fixed the shapes, not the class

**Incident class:** A corrective path scoped by an allowlist of known bad output shapes — the next unseen shape hard-fails. · **Gate it birthed:** error-class fixes and the plan pre-mortem — [workflow concept doc](../../docs/concepts/02-workflow.md), [draft-plan template](../../templates/sprints/draft-plan.md.template)

## Timeline

- **Earlier** — A controller loop asks a model for structured answers. An invalid answer gets a corrective turn only if it matches an allowlist of four known bad shapes. Each new shape the model invents becomes a new outage.
- **The fix** — One of those four shapes had been added to the allowlist the day before. The list is longer; the class is not smaller.
- **Then** — A live staging test gives a new wrong shape on turn 2 of 4. It hard-fails with two correction turns still unused.
- **Aftermath** — The durable fix stops matching shapes. Any invalid answer gets one bounded correction turn while turns remain. Host, provider, and budget failures stay hard failures. The allowlist goes away; the error class becomes the test.

## What the fix said vs what reality did

**The fix said:** the known bad shapes are now covered. True, for the shapes on the list.

**Reality did:** the failure class is "the model's answer is invalid". The allowlist was a sample of that class at one moment. A shape invented tomorrow is inside the class and outside the list, and the list cannot tell that the error is correctable — only that it has not seen the shape before.

The unused correction turns are the proof. The machinery to recover was there and already budgeted. The gate refused to use it because the error arrived in an unfamiliar shape.

## Why the process missed it

1. **The fix was written against examples, not the class.** Every previous outage contributed a shape, and adding a shape makes that outage impossible while leaving the next one open.
2. **Each fix looked like progress.** The list grew, the known incidents stayed closed, and the change was small and easy to review.
3. **No pre-mortem asked the next question.** "After this ships, what fails next and why?" would have produced the answer in one line: a shape nobody has seen yet.
4. **Nobody asked for the class.** A process that stops at the shape never asks which class the error is.

## The gate that now exists

- **Judge by error class, not shape.** Any "the model's answer is invalid" error gets one bounded correction turn while turns remain. Host, provider, and budget failures stay hard failures. No allowlist of correctable shapes.
- **Every fix plan carries a 3-line pre-mortem.** "After this ships, what fails next and why?" — answered before dispatch, not after the incident.
- **Cover the whole class or name the open risk.** A partial fix is allowed when the plan says which part it leaves uncovered and why that part can wait.
- **Name the cause, not the shape.** When a plan is challenged, state the class of the cause and the fix. Agreement is not analysis.

The class-level rule is plan discipline: [02-workflow](../../docs/concepts/02-workflow.md), with the pre-mortem sitting next to the state simulation and decision rules in the [draft-plan template](../../templates/sprints/draft-plan.md.template).

## Exercise

Your service calls a model that returns JSON. Validation rejects an answer that fails a schema check, and a corrective turn is offered only for the two error messages your team has seen.

1. Write the error-class rule this service should use, including which failures remain hard.
2. Name three invalid answers that pass today's list and would still hard-fail.
3. Write the 3-line pre-mortem for the fix you just described.
4. A reviewer says the failure was predictable. What should the reply contain: the cause, the class, and the fix?
