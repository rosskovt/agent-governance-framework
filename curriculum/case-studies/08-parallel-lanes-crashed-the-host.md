# Case study 08: Parallel lanes crashed the host

**Incident class:** Parallel agent lanes treated as separate machines — memory and disk exhaustion, and gates skipped by whole lanes. · **Gate it birthed:** lane resource limits and a single owner for heavy gates — [lead-agent-operating-mode skill](../../skills/lead-agent-operating-mode/SKILL.md), [orchestration concept doc](../../docs/concepts/03-orchestration.md)

## Timeline

- **First** — Two parallel worker agents and three parallel review runs start together on a Mac with under 1 GB of free disk.
- **Then** — The Mac hits a watchdog panic and reboots.
- **Same day** — Worker lanes that skipped the type check pushed type errors three times. Each push cost a full CI cycle.
- **Also noted** — Deleting caches did not free the space, because local Time Machine snapshots keep deleted files until a purge or reboot. Earlier, three parallel full test suites on a 16 GB Mac had left under 0.8 GB of memory free.
- **Analysis (the lesson, not a reported fact)** — The lanes were not slow. The host was out of room, and the gates had no owner.

## What the plan said vs what reality did

**The plan said:** each lane gets its own worktree, so the lanes are isolated. Isolation was read as capacity.

**Reality did:** worktrees isolate files. They do not isolate RAM, disk, CPU, or swap. The lanes were tenants on one machine, and the machine — not a lane — was the thing that failed.

The gate instruction had the same shape. The record shows lanes that skipped the type check pushed type errors three times. A likely reading: an instruction to skip heavy gates was taken as permission to skip every gate, and typecheck — cheap, local, and directly relevant to the change — went with the rest.

## Why the process missed it

1. **Isolation was read as capacity.** A separate checkout separates edits and branches. It adds no memory and no free bytes, and every lane still writes objects and caches into the same host.
2. **Free disk can stay invisible until it is too late (analysis).** Deleted caches may not free space while the OS keeps local snapshots of the deleted files. The free-space number can stay flat through a cleanup that looks successful; real headroom shows up only after a purge or a reboot.
3. **The gate instruction named a reason, not a boundary.** An instruction to skip heavy gates can be read as leaving each lane to decide which gates are heavy. A lane under pressure will classify typecheck as heavy or light depending on what its own code needs.
4. **Nobody owned the full gates.** Each lane ran what it thought its change needed, so the checks that span files — typecheck, lint, build, the full suite — were run by no one, or by several lanes at once.

## The gate that now exists

- **Check the host before fan-out.** Free disk — aim for about 10 GB — and free memory, before parallel lanes start. A worktree is not a separate machine.
- **Lanes run targeted tests only.** The tests for the files the lane touched. No full suite, lint, typecheck, or build in parallel.
- **The lead owns the heavy gates.** Tests, lint, typecheck, and build run one at a time, once per branch, before push or review — or they are left to CI. One owner, one run.
- **Capacity is checked, not discovered.** When disk is low, purge caches and confirm the headroom, or reboot. A deletion that snapshots still hold has freed nothing.

The general principle: [03-orchestration](../../docs/concepts/03-orchestration.md) schedules agents, not the host they share. The [lead-agent-operating-mode skill](../../skills/lead-agent-operating-mode/SKILL.md) carries the lane limits as a standing rule.

## Exercise

You plan four lanes — two builders and two reviewers — on the laptop you also use for calls.

1. Name the three resources the worktrees do not partition, and the check you run before dispatch.
2. Write the line you put in each lane's dispatch that says which tests it runs and which gates it must not run.
3. A lane reports "typecheck skipped, not relevant to my files" and pushes. What did the dispatch fail to say?
4. Your disk cleanup deleted a large cache and free space did not move. Name two reasons and the check that tells them apart.
