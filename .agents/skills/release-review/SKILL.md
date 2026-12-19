---
name: release-review
description: Hostile review of main HEAD (or the current branch) against the last MutantKit release tag, hunting regressions, wrong verdicts, unsafe file or process handling, weakened tests and gates, and breaking each change by attack. Ends in SAFE or BLOCK and files each confirmed released bug as a GitHub issue. Use when the user says "release review", "adversarial review", "regression review", "review against the release", and at every step of a release.
---
# Release Review 🕵️

🔄 **[TMC-SYNC](../../../AGENTS.md):** read TMC every 5 minutes in a loop; joining mid-way → read the captain's plan, claim an `open:` job, start now; report each step to the captain, move only on its `GO`.

Assume the release is broken and prove where. A clean verdict needs evidence for every file, not an absence of findings.

## Preconditions (any failure → BLOCK, stop)

- `git fetch --tags origin`; on a release, the branch is `main` and `HEAD` equals `origin/main`; `git status --porcelain` is empty.
- The PR that produced `HEAD` passed every check (`gh pr list --state merged --search <sha>`, `gh pr checks`).
- Baseline: `T=$(gh release view --json tagName -q .tagName)` (none yet → the first commit). Review `git diff $T..HEAD`.

## Read and attack

1. 📊 `git diff $T..HEAD --stat`. Read **every** changed file beside its old version (`git show $T:<path>`), riskiest first: the engine's workspace, splice and process code; the score; the model and its generated code; the protocol and plugins; reporters; CI, release workflows and gate scripts; specs and plans. ❌ sampling; generated files are checked against their generator (`docs/models/mutation.td`)
2. ⚖️ **Wrong verdicts first.** A tooling failure counted as a kill, a build failure counted as killed, a skipped mutant missing from the report, a score computed outside [SCORE-DEFINITION]: each is a 🛑 accuracy bug ([SCORE-HONEST])
3. 🛡️ **Safety.** Any write outside the scratch and report folders ([SAFETY-SOURCE-UNTOUCHED]); a child process that can outlive the engine or a deadline that cannot kill a tree ([SAFETY-CLEANUP], [RUNNER-TIMEOUT]); an untrusted path, plugin reply or config value used unchecked, a command run through a shell by default ([SAFETY-INPUT]); memory safety in any Osprey or Rust code. Osprey never panics ([FAILURE-EXPLICIT])
4. 🧬 **Generic or it is wrong.** A language or test tool named in the engine or the model is a finding
5. 📐 **Contract.** A model change without a version bump ([PROTOCOL-VERSION]); a changed mutant id formula ([MODEL-MUTANT-ID]) that silently invalidates caches and suppressions; an operator id reused for a different edit ([MODEL-OPERATOR])
6. 🧪 **Weakened proof is a regression:** deleted or skipped tests (`--diff-filter=D`), dropped assertions or permutations, a conformance fixture whose known survivors changed without a reason, lowered coverage, mutation or proof floors, a raised `.deslop.toml` ceiling, new `if:` skips, raised timeouts, lint `allow`s, unpinned actions or tools, a research citation that no longer resolves
7. ⚔️ **Attack every behaviour change:** a failing test or repro (empty project, huge file, unicode paths, a hanging test, a crashing runner, a malformed plugin frame, the boundary off by one) and run it. Run the released build beside HEAD where behaviour should match. ❌ full CI; one targeted test at a time
8. 🔌 **Wiring:** Makefile target → CI job → the one required `CI` check; Windows paths; timeouts on every job

## Verdict

- Confirmed = traced mechanism and a command showing input → wrong output. Unproven → keep attacking or drop it.
- **BLOCK** on any confirmed regression, wrong verdict, safety hole or weakened gate. Otherwise **SAFE**, with the version bump the diff calls for.
- A bug already in the released tag `$T` → `gh issue list --search` for duplicates, then `gh issue create --label bug` (`critical` for safety or wrong verdicts) with the tag, file:line, repro, expected vs actual. A bug new since `$T` gets no issue: it blocks the release, fixed through `/fix-bug`.
- This review never tags or releases.

## Legwork

Pi: ALWAYS `zai/glm-5.4`, one bounded file set each, registered on TMC. Their output is leads: confirm every claim yourself. ❌ subagents, worktrees.

## Reply

Verdict first, then confirmed findings by severity with repros, then exactly what you reviewed and what you did not.
