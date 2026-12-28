# Plans

The backlog `/factory` reads ([PLAN-MAP]). A plan holds only what is left: tick an item `- [x]` with its SHA when it is done; `/release` deletes it once a release proves it, and deletes a plan whose last item went.

| Plan | What is left |
| --- | --- |
| [Framework](framework.md) | Everything: the gaps in Osprey, the model's generated code, the engine, generators on each language's own parser, the runners, the reporters, conformance, then moving dart_mutant and Osprey onto it |
| [Proofs](proofs.md) | **User priority.** MutantKit stops fake proofs and tests that cannot fail: the engine's `Undecided`, `--refute` and `--empty-check`, the Lean generator and verifier, then Osprey's score tool on top of it ([PROVER-PURPOSE]) |
| [Osprey gaps](osprey-gaps.md) | Open 0.49.0 compiler/runtime gaps, upstream issue links and temporary workarounds; zero legacy Rust crates remain ([DEPEND-OSPREY], [ARCH-OSPREY-ONLY]) |

## Order of attack

Workstreams in rank order. `hard` mode takes the highest one with unclaimed work, root issue first.

0. **Proofs** ([proofs.md](proofs.md), [PROVER-PURPOSE]). User priority, ahead of everything below: the engine items first, then Lean, then Osprey.
0. **Remove Rust** ([Phase R](framework.md#phase-r-remove-rust-arch-osprey-only), [ARCH-OSPREY-ONLY]). **Done (`596477b`).** Zero Rust remains in the tree (`mutantkit-exec`, `mutantkit-model`, `mutantkit-ospreyast`, `mutantkit-treesitter`, `Cargo.toml`, and Rust CI jobs deleted); `make _lint` rejects any `.rs` or `Cargo.toml`.
1. **Osprey gaps** ([Phase 0](framework.md#phase-0-what-osprey-must-have-first-depend-osprey), [osprey-gaps.md](osprey-gaps.md)). Process builtins (`#786`/`#787`/`#788`) and C-FFI (`#795`/`#796`/`#798`) shipped in `0.48.0`/`0.49.0`; remaining gaps tracked in [osprey-gaps.md](osprey-gaps.md) (including [osprey#818](https://github.com/Nimblesite/osprey/issues/818) and [osprey#790](https://github.com/Nimblesite/osprey/issues/790)).
2. **The contract** ([Phase 1](framework.md#phase-1-the-model-in-code-model-source)): in code since v0.1.0. Left: drop the model's own SHA-256 when [osprey#771](https://github.com/Nimblesite/osprey/issues/771) ships, and generate Osprey from the typeDiagram CLI with a tdbin codec when [typeDiagram#96](https://github.com/Nimblesite/typeDiagram/issues/96) ships.
3. **Walking skeleton** ([Phase 2](framework.md#phase-2-a-walking-skeleton-slow-and-correct)). `mutantkit run` works end to end: discovery, safety, workspace, splice, the command runner, baseline, score, exit codes, `list`, `report`, the kill test and the conformance fixtures (Python, Osprey ML, Osprey default). Links are refused as source files and kept as links in the copy. Left, each waiting on Osprey: `mutantkit.toml` ([osprey#774](https://github.com/Nimblesite/osprey/issues/774)), proofs ([osprey#775](https://github.com/Nimblesite/osprey/issues/775)); and a Windows agent.
4. **Generators on first-party parsers** ([Phase 3](framework.md#phase-3-generators-on-first-party-parsers-generator-parser)). The parser ladder is [GENERATOR-PARSER]: the language's own front end first, a hand-written parser when there is none, tree-sitter last and only with a written reason. Done: shared generator library (`@mutantkit/generator-shared`), `c` (`mutantkit-c`, Rank 1 in-process `libclang` with type guards, [generator-c.md](../specs/generator-c.md)), `osprey` (`--ast-json`, both default and ML flavors), `python` (`python3 -I ast`), and equivalence-rule soundness conformance checks. Next root: `mutantkit.suppress.toml` (waits on [osprey#774](https://github.com/Nimblesite/osprey/issues/774)) and Phase 4 runners (`dart-test`, `osprey-test`, selection, coverage).
5. **Fast, then reports, then migration** (Phases 4 to 7), in order.

## Quick wins

`easy` mode takes these first.

- A newer paper or tool release the research lacks (`/update-docs`)
- A spec section without a test plan item, or a plan item without a spec ID (`/update-docs`)
- A typeDiagram, tool or action pin behind its latest release
