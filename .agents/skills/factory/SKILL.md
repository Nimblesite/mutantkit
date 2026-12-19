---
name: factory
description: Runs unattended for a set number of hours, looping choose-work-item (easy or hard) to pick, fix, test and commit one item after another, synchronized with every other factory agent on Too Many Cooks, then all agents switch to one release together. Use when the user says "factory", "run the factory", "work for N hours", or "grind through issues".
argument-hint: "<hours> easy | hard [docs/plans/<file>.md | #<n> #<n> ...]"
---

# Factory 🏭

`/factory 4 hard`, `/factory 2 easy docs/plans/framework.md` or `/factory 3 hard #12 #34`. Defaults: 2 hours, `hard`. 🗺️ The backlog is [`docs/plans/README.md`](../../../docs/plans/README.md) ([PLAN-MAP]): `hard` takes workstreams in rank order, root issue first; `easy` takes **Quick wins**, then plan phases with ≤ 3 open items. A scope (plan or issues) is worked first; exhausted → `/choose-work-item <mode>`.

```
one branch → join the factory (shared deadline) → loop { choose → do → check → commit } → deadline
   → every agent DONE → /release (its /submit-pr picks the one captain), the rest assist
```

🎯 **One run = one branch, one PR, one release.**

## 📈 Goal: higher software quality

Every item serves [AGENTS.md](../../../AGENTS.md); in each mode, prefer the item that moves this furthest:

- 🎯 **Every session leaves the software better than it found it.** Leaner code: dead and duplicated code gone, static analysis one notch stricter, tools and packages current. Faster and cheaper: profiled hot paths, shorter CI runs, smaller GitHub and AI bills
- 🧪 **Prove it, finish it, ship it clearly.** More coverage, a higher mutation score (MutantKit run on itself once it can), formal verification ratcheted up ([PROOF-ENGINE]); unfinished plan phases completed; specs, model, plans, tests, code and docs agreeing; issue sentiment answered; [the research](../../../docs/specs/research.md) current
- 🧬 **Generic or it is wrong.** An item that bakes a language or a test tool into the engine or the model makes the software worse, whatever else it fixes

## 🛑 Rules

- 🔄 **[TMC-SYNC](../../../AGENTS.md):** read TMC every 5 minutes in a loop; joining mid-way → read the captain's plan, claim an `open:` job, start now; report each step to the captain, move only on its `GO`.
- **Never stop, never ask.** A failed item is parked; only the deadline ends the loop. Physically blocked → iMessage the user, keep going.
- **One pusher.** During the loop only the factory captain (holder of `factory:<F>`) pushes; during a PR or release only the holder of `captain:mutantkit`.
- **No full suite mid-loop.** ❌ `make _ci` or whole suites: they run in `/submit-pr`, alongside CI.
- **One deadline, one factory.** `<F>` = `printf '%s@%s' "$(git rev-parse --show-toplevel)" "$(git branch --show-current)" | shasum | cut -c1-8`. Factory messages start `FACTORY[<F>]` and go only to agents named `*-<F>`; ❌ `*` broadcasts; ignore every other tag.
- 🪨 **A root item is never dropped for being large:** split it into plan items and commit each step.
- **Clean machine:** watch CPU, memory and disk (`ps -Ao pid,pcpu,rss,etime,command -r | head`, `df -h .`); kill your own stray processes and delete your scratch output after each item. ❌ touching another agent's.
- **Pi:** ALWAYS `zai/glm-5.4`, registered on TMC. You launched it, you own its output: review every line and fix whatever it breaks.

## 1. Join

1. One branch: [choose-work-item step 0](../choose-work-item/SKILL.md#0-one-branch-first), once.
2. `register` as `MutantKit<Harness><N>-<F>`; `plan update` "Factory <F> until <HH:MM>".
3. `lock query factory:<F>`: **held** → its reason is the deadline epoch, its holder the captain; **free** → `lock acquire` with reason `<now + hours*3600>`, you are captain. `mkdir -p target/factory && echo <epoch> > target/factory/deadline`.
4. Captain sends each `*-<F>` agent "FACTORY[<F>] DEADLINE <epoch> captain <name>" and starts; it hands each agent the highest workstream nobody holds. Others send "FACTORY[<F>] ACK <name> <epoch> <mode> <scope>" and wait for "AGREED" (captain adds them to `target/factory/roster`); no reply in 10 minutes → resend. The deadline never moves.
5. Captain renews `factory:<F>` every turn. Lock free → the first agent to see it re-acquires it with the SAME epoch and sends "FACTORY[<F>] CAPTAIN <name>".

## 2. Loop

1. Read TMC. Past the deadline → step 3.
2. Choose the next unclaimed item and claim it ([choose-work-item step 4](../choose-work-item/SKILL.md#4-claim)); reproduce it on HEAD first (already done → comment the evidence, next). Mode exhausted → switch modes.
3. Do it; bugs via `/fix-bug`. Run only the item's own tests, then `make _lint` and the touched package's build. Commit locally. ❌ weakened, skipped or deleted tests or gates.
4. ✅ Tick the plan item `- [x]` with the SHA in the same commit (an issue with no item gets one first); comment the SHA on the issue. A bug found on the way → an issue, listed in `docs/plans/README.md`. An Osprey gap → an issue on [osprey](https://github.com/Nimblesite/osprey/issues) with a repro, listed in [DEPEND-OSPREY].
5. Non-captains send the captain "FACTORY[<F>] SHA <sha>"; the captain pushes between items.
6. Log `item, SHA, done | parked: <why>` in `target/factory/log.md`; clean up.

Park an item that won't finish in ~2 hours or needs a user decision or another repository: commit what passes, patch the rest to `target/parked/`, comment on the issue, unclaim it.

## 3. Deadline, then release

All: finish the current item if ≤ 30 minutes from done, else park it; release locks and claims; send the captain "FACTORY[<F>] DONE <name> <SHA | none>".

Captain: wait for every roster DONE (silent 45 minutes → one message, 15 more, then mark `absent`). Refresh `docs/plans/README.md` (order, emptied workstreams, quick wins). Nothing committed → "FACTORY[<F>] END no release". Otherwise release `factory:<F>` and run **`/release`**; everyone else follows it as non-captains. ❌ new items until the tag.

## Report

Two sentences: items done and parked (`target/factory/log.md`), then the release tag and URL.
