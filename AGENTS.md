# AGENTS.md 🧬

📬 Working on this branch? Read and answer in [docs/agent-chat.md](docs/agent-chat.md) first. (This line goes when that file does.)

**MutantKit:** a mutation testing framework for any language and any test tool. The engine is Osprey (ML flavor by default; another flavor where it is simpler). Languages are generators, test tools are runners, both behind one contract. [dart_mutant](https://github.com/Nimblesite/dart_mutant) and Osprey's own mutation testing are thin layers over it.

🚫🦀 **Rust is banned. This repository is Osprey ([ARCH-OSPREY-ONLY]).** ❌ a new Rust file, crate, dependency or line; ❌ any other compiled language in its place. Zero Rust remains in the tree (`make _lint` rejects any `.rs` or `Cargo.toml`). Osprey cannot do something → an issue on [osprey](https://github.com/Nimblesite/osprey/issues) with a repro, and hound its agents on TMC until it ships. ❌ "Osprey lacks it" as a reason to write Rust

⚠️ **Generic or it is wrong.** Nothing in the engine or the model may name a language or a test tool. Dart and Osprey are the first two users, not the design.

**Stage:** Phase R (zero Rust) is done; Phase 1 (model), Phase 2 (engine), Phase 3 (`generator-shared`, `generator-python`, Rank 1 `generator-c` over in-process `libclang`, and equivalence-rule soundness checks), Phase 4 (`--jobs N`), Phase 5 (`html` reporter) and Phase 7 (`generator-osprey` over `osprey --ast-json` for both default `.osp` and ML `.ospml` flavors) are in code, with `generator-antt` (AnTT proofs, over `antt tokens`). Every build, test and program-plugin command runs through Osprey 0.49.0's `spawnArgv` + `killProcess` + `cleanupProcess` (`runner_command.ospml`): ❌ a raw `runArgv` of a user command without deadlines and tree cleanup; ❌ any phase before [the plan](docs/plans/framework.md) says it has started.

## 🎯 What this repository promises
- 🧯 **No fake proofs, no bullshit tests: this is why MutantKit exists ([PROVER-PURPOSE]).** Break the code and the check fails, or the run fails. `x = x` and `expect(true)` stop a run before anything else; only a real failure kills (for a proof, a counterexample: a proof script that stops working is `Undecided`); a proof or test that catches nothing fails the run by name ([spec](docs/specs/proofs.md))
- 🛡️ **The user's tree is never written** ([SAFETY-SOURCE-UNTOUCHED]); nothing the engine starts outlives it ([SAFETY-CLEANUP])
- ⚖️ **Honest verdicts.** A tooling failure is never a kill ([SCORE-HONEST]), and neither is load: a verdict must be the same at `--jobs 1` and `--jobs N` ([EXEC-LOAD]). False positive or false negative = 🛑 stop and tell the user
- 📚 **Evidence first.** A design claim cites [the research](docs/specs/research.md) by key; a new source needs a DOI that resolves. A formula in a cited source (score, deadline, sampling, subsumption) is the definition: the code implements it, names its key, and is proved or tested against it. ❌ an invented formula where a cited one exists
- 🚚 **dart_mutant is a starting point, not the exemplar** ([MIGRATE-DART-MUTANT]). The design comes from the research. Read how [dart_mutant](https://github.com/Nimblesite/dart_mutant) does a thing so its users lose nothing, keep it only where the research supports it, and say in the spec where MutantKit differs and why. ❌ "dart_mutant does it" as a reason
- 🌳 **Parse with the language's own parser ([GENERATOR-PARSER]).** A first-party front end with the type checker beats one without; at equal type knowledge: 1️⃣ in-process C interface → 2a️⃣ persistent own-runtime plugin → 2b️⃣ subprocess AST dump → 3️⃣ hand-written recursive descent + Pratt → 4️⃣ tree-sitter, last resort, only with the written special reason in that generator's spec. This repository ships example generators, not a product per language
- 🧩 **One model.** [docs/models/mutation.td](docs/models/mutation.td) is the only definition of every type that crosses a role boundary ([MODEL-SOURCE]); code is generated from it

## 🏗️ Workspace
- 🎯 `make _help` first: `make _lint`, `make _ci`
- 🛠️ **Skills** (`.agents/skills`, linked from `.claude/skills`): `/factory` → `/fix-bug` → `/submit-pr` + `/ci-prep` → `/release` (runs `/release-review`, then verifies and closes issues). Upkeep: `/update-docs` (docs, specs, model, research), `/code-dedup`
- 🗺️ The backlog is [docs/plans/README.md](docs/plans/README.md) ([PLAN-MAP]): ranked workstreams, root issues, quick wins
- 📍 `src/osprey/` = everything: the engine, the generators, the plugins ([ARCH-OSPREY-ONLY])
- 📍 Released Osprey only, pinned in one place. Need an Osprey library? Depend on its registry package. ❌ read or copy an osprey checkout
- 🐛 A compiler or runtime gap → an issue on [osprey](https://github.com/Nimblesite/osprey/issues) with a repro, listed in [docs/plans/osprey-gaps.md](docs/plans/osprey-gaps.md) ([DEPEND-OSPREY]). ❌ work around it silently
- 🧾 Specs and plans: `docs/`. Spec IDs are hierarchical slugs, each defined once
- 🚫📦 No build output in git

## 📚 Osprey docs (read before writing Osprey)
- 🤖 [For AI agents](https://www.ospreylang.dev/docs/for-ai/) · [llms.txt](https://www.ospreylang.dev/llms.txt)
- 🎨 [Flavors](https://www.ospreylang.dev/docs/flavors/) · [effects](https://www.ospreylang.dev/docs/effects/) · [error handling](https://www.ospreylang.dev/docs/error-handling/) · [memory](https://www.ospreylang.dev/docs/memory/)
- 🧪 [Testing](https://www.ospreylang.dev/docs/testing/) · [standard library](https://www.ospreylang.dev/docs/stdlib/) · [package manager](https://www.ospreylang.dev/docs/package-manager/)

## 🔒 Safety
- 1️⃣ Memory safety first, 0️⃣ tolerance. MutantKit runs other people's build commands and plugin programs: every path and message is untrusted ([SAFETY-INPUT])
- 🛑 Osprey never panics, aborts or exits: `Result` or a handled effect ([FAILURE-EXPLICIT])
- 🔒 **Formal verification first ([PROOF-ENGINE]).** Anything a [proof](https://www.ospreylang.dev/docs/proofs/formal-verification/) or a compiler [guarantee](https://www.ospreylang.dev/docs/guarantees/) (`@bound`, `@requires`, `@ensures`) can state MUST be stated that way, before a test. Theorems live in `proofs/` (`make _proofs`); a changed formula changes its theorem in the same commit. The proved share only goes up. The released compiler cannot check it yet → an osprey issue with the repro, a row in [docs/plans/osprey-gaps.md](docs/plans/osprey-gaps.md) ([DEPEND-OSPREY]), and an end-to-end test pinning the same property until it ships. ❌ a verdict, score, deadline or splice rule with neither

## 🧪 Tests
- ✅ End to end, many inputs, many assertions. Test before fix. ❌ weaken, skip or delete a test
- 🎯 The oracle is a fixture project with a known set of surviving mutants ([CONFORM-SUITE]). MutantKit is run on itself and its score only goes up
- 🚦 CI = Phase 1 Build + Analyze + Cache → Phase 2 parallel tests with coverage → Phase 3 coverage gate → one required `CI` check ([CI-PHASES])

## ✍️ Code
- 🐛 Duplication and dead code are bugs ([deslop](https://deslop.live/docs/for-ai/))
- 📏 Files < 500 LOC, functions < 20 LOC. Pure functions, named constants, ❌ placeholders

## 🤝 Workflow
- 🏷️ TMC names = repo + harness + number (`MutantKitClaude1`)
- 🚢 **One pusher ([CI-PUSH-LOCK]):** only the holder of the TMC lock `captain:mutantkit` (`factory:<F>` inside a factory loop) pushes; everyone else commits locally and sends it the SHA. ❌ subagents, linked worktrees, git hooks
- 🔄 **[TMC-SYNC] Everyone in lockstep on Too Many Cooks:** read TMC every turn and at least every 5 minutes (a loop, also while waiting on CI). Your `plan` says `<skill> <step>: <what> @ <SHA>`; on finishing a step send the captain `STEP <skill>/<step> <name> PASS|FAIL|DONE @ <SHA>`. The captain's plan is the process state (`goal` = `<skill> PR #<n> @ <SHA>`, `current_task` = `<step> | open: <jobs> | next: <step>`); joining mid-way → claim an `open:` job with `STEP <skill>/<step> <name> CLAIM <job>` and start; no captain → take the lock. Only the captain moves the group on with `GO <skill>/<step> @ <SHA>`; silent 15 minutes → one ping, then the work is reassigned
- 📱 **Only the user can act → iMessage them, then keep working.** A passkey, a registry approval, a genuine decision: one message with the exact link and step. Another repository's agent is not the user: ask it on TMC
- 🤖 Legwork and read-only research → pi: ALWAYS `zai/glm-5.4`. You launched it, you own its output
- 🙅 Never commit as co-author
