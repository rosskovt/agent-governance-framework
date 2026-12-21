# ADR-0002: Ship working generic scripts, not pseudocode specs

- **Status:** Accepted (2026-07-06)
- **Incident/need that motivated this:** The source project's closeout verifier checked markdown *format*, not git *reachability*. After a rebase rewrote commit SHAs, the verifier still passed — a false green on the exact evidence it existed to protect. A pseudocode spec would reproduce this class of bug in every adopter's reimplementation.

## Context

Verification scripts (`verify-closeout.sh`, `verify-framework.sh`, `install.sh`) could ship as (a) pseudocode specs each adopter implements in their stack, or (b) working generic bash requiring only git + coreutils.

## Decision

Working bash. The closeout verifier performs real git checks per evidence row: SHA exists (`git cat-file -e`), SHA reachable from HEAD (`git merge-base --is-ancestor`), red commit is an ancestor of green, red ≠ green.

## Consequences

- (+) The false-green trap is fixed once, centrally, and provably (self-test rebases a scratch repo and asserts the verifier FAILS).
- (+) Zero-dependency bash runs on macOS/Linux regardless of project stack.
- (−) Windows needs WSL/git-bash. Accepted; the scripts are small enough to port.
- (−) Bash is less pleasant to extend than a typed language. Accepted for portability; projects can wrap it.
