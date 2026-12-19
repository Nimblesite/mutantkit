---
name: factory
description: Runs unattended for N hours, picking, fixing, testing and committing one backlog item after another in sync with every other factory agent on Too Many Cooks, then all agents release together. Use when the user says "factory", "work for N hours", "what next", "pick an issue" or "grind through issues".
argument-hint: "<hours> easy | hard [docs/plans/<file>.md | #<n> ...]"
---
# Factory 🏭

`/factory 4 hard`. Defaults: 2 hours, `hard`. One run = one branch, one PR, one release. 🛑 Never stop, never ask: a failed item is parked; only the deadline ends the loop. Physically blocked → iMessage the user, keep going.

## Join
1. **One branch:** merge every loose change, stash and unmerged branch into the current feature branch (on `main` → `git switch -c <topic>`); delete merged branches.
2. `F=$(printf '%s@%s' "$(git rev-parse --show-toplevel)" "$(git branch --show-current)" | shasum | cut -c1-8)`. Register on TMC as `MutantKit<Harness><N>-<F>`. Factory messages start `FACTORY[<F>]`, go only to `*-<F>` agents.
3. `lock query factory:<F>`: held → its reason is the deadline epoch, its holder the captain; free → acquire it with reason `<now + hours*3600>`, you are captain and renew it every turn. Others ACK the captain with the epoch; the deadline never moves.

## Loop (read TMC every turn and every 5 minutes, [TMC-SYNC])
1. **Choose** from [docs/plans/README.md](../../../docs/plans/README.md) ([PLAN-MAP]). `hard`: the highest workstream's root first (today [osprey#765](https://github.com/Nimblesite/osprey/issues/765)), then the contract, proofs and honest score. `easy`: quick wins, then plan phases with ≤ 3 items, community issues, stale docs. Safety ([SAFETY-SOURCE-UNTOUCHED], [SCORE-HONEST]) beats everything. ❌ items locked on TMC, a later phase before an earlier one, anything naming a language or test tool in the engine or model, anything another repo must change first (file it there instead).
2. **Claim:** assign the issue, append `(in progress)` to the plan item, lock files on TMC.
3. **Do it**, bugs via `/fix-bug`. Run only its own tests plus `make _lint`. ❌ `make _ci` mid-loop; ❌ weakened tests or gates.
4. **Commit**, ticking the plan item `- [x]` with the SHA; comment the SHA on the issue. Non-captains send the captain `FACTORY[<F>] SHA <sha>`; only the captain pushes.
5. Park what won't finish in ~2 hours: commit what passes, patch the rest to `target/parked/`. Kill your stray processes, delete your scratch files. Pi: ALWAYS `zai/glm-5.4`; you own its output.

## Deadline
All send the captain `FACTORY[<F>] DONE <name> <SHA|none>`. Captain waits for every DONE (45 minutes, then marks absent), refreshes the plan map, then runs `/release`; everyone assists.
