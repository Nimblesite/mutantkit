---
name: choose-work-item
description: Picks and claims the next MutantKit work item from docs/plans and GitHub issues. `easy` takes low-hanging fruit (nearly finished plan phases, small community issues, docs); `hard` takes the highest-impact fundamental work others wait on (the Osprey blockers, the model, the engine, conformance). Use when the user says "choose work item", "what next", "pick an issue", "next task", or from the factory skill.
argument-hint: "easy | hard"
---

# Choose work item 🎯

`/choose-work-item easy` or `/choose-work-item hard`; default `hard`.

🛑 **Choose, don't ask.** Pick one item, claim it, report it in one line. ❌ shortlists for the user.

## 0. One branch first

🛑 All work goes on ONE feature branch, merged before you choose. Skip if a factory run did this already this session.

1. **Find loose work:** `git status --short`, `git stash list`, `git branch --no-merged HEAD`, `git branch -r --no-merged HEAD`, `gh pr list --author @me`.
2. **Pick the branch:** the current feature branch; on `main`, `git switch -c <topic>`.
3. **Merge it in:** commit uncommitted files (explicit paths; another agent's files only after its TMC owner commits them or ignores a 10-minute deadline), pop and commit each stash, `git merge` each unmerged branch keeping both sides' intent; `make _lint` after each merge.
4. **Prune:** the captain pushes ([CI-PUSH-LOCK]), then delete every branch now merged (local and remote) and close superseded PRs naming the branch that carries them.

## 1. Gather candidates

🗺️ **Read the backlog, [`docs/plans/README.md`](../../../docs/plans/README.md), first ([PLAN-MAP]).** It ranks the workstreams and names each one's root issue. Take the highest workstream with unclaimed work; inside it, a root comes before what it blocks.

```sh
gh issue list --repo Nimblesite/mutantkit --state open --limit 200 \
  --json number,title,labels,author,createdAt,comments,reactionGroups,body
gh issue view 765 --repo Nimblesite/osprey --json state,title   # and every other issue in [DEPEND-OSPREY]
grep -c '^\s*- \[ \]' docs/plans/*.md                           # open items per plan
```

An open issue the map does not list is new: add it to its workstream before you choose. Drop anything another agent has locked or named on Too Many Cooks (`status`). Candidates also come from [the factory's quality goal](../factory/SKILL.md#-goal-higher-software-quality).

## 2. Filters

- **Safety first:** an open security issue, anything that could write to a user's tree ([SAFETY-SOURCE-UNTOUCHED]), leak a process ([SAFETY-CLEANUP]) or count a tooling failure as a kill ([SCORE-HONEST]), or a `critical` label, beats everything.
- **Phase order:** the [plan](../../../docs/plans/framework.md)'s phases run in order. ❌ an item from a phase whose predecessor has open items, unless it unblocks that predecessor.
- **Generic or it is wrong:** ❌ an item that names a language or a test tool in the engine or the model. It belongs in a pack, a generator or a runner.
- ❌ items that need another repository (osprey, dart_mutant, typeDiagram) to change first: file the issue there with a repro, list it in [DEPEND-OSPREY] or the plan, and message that repository's agent on TMC.
- ❌ items already done: check HEAD first. Done but open → comment the evidence, leave it for `verify-release`.

## 3. Score

**`easy`**, highest first: the map's quick wins; plan phases with ≤ 3 small open items; community issues (author not `MelbourneDeveloper` or a bot) with a clear request and a local change under ~200 lines; a wrong, stale or unclear spec or README (`/spec-check`); a newer paper the research lacks (`/refresh-research`). Tie-break: oldest community issue, then most 👍.

**`hard`**, highest first:

1. **Blockers:** the root issue of the highest workstream, or anything other items, agents or users wait on. Today that is Phase 0: [osprey#765](https://github.com/Nimblesite/osprey/issues/765) (`killProcess`) and the other [DEPEND-OSPREY] gaps. Drive them on the Osprey side: a repro, a spec, a test, a TMC request to Osprey's captain.
2. **The contract:** the model ([MODEL-SOURCE]), its generated code and round-trip tests, the plugin protocol, the conformance suite ([CONFORM-SUITE]). Everything else is built on these.
3. **The proofs and the honest score:** [PROOF-ENGINE], [SCORE-HONEST], [SAFETY-SOURCE-UNTOUCHED].
4. **Reach:** what moves dart_mutant or Osprey onto MutantKit ([MIGRATE-DART-MUTANT], [MIGRATE-OSPREY]).

Tie-break: the item that unblocks the most others, then the most 👍 and comments.

## 4. Claim

- Issue: `gh issue edit <n> --add-assignee @me` and comment "Working on this."
- Plan item: append `(in progress)` and commit.
- TMC: `lock` the files you expect to touch and message every active agent: "Taking <item>."

## 5. Report and start

One line: the item, the mode, why it won. Bugs go through `/fix-bug`; the rest straight to work. Mid-item, run only its own test or repro; when done, run the tests for the touched code once. ❌ `make _ci` or whole suites mid-item: they run in `/submit-pr`. Done = tested and committed: ✅ tick the plan item `- [x]` with the SHA in that commit (❌ deleting it: `verify-release` does that) and comment the SHA on the issue. ❌ closing issues: only `verify-release` closes them.
