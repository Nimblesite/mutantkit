# Plans

The backlog `/factory` reads ([PLAN-MAP]). A plan holds only what is left: tick an item `- [x]` with its SHA when it is done; `/release` deletes it once a release proves it, and deletes a plan whose last item went.

| Plan | What is left |
| --- | --- |
| [Framework](framework.md) | Everything: the gaps in Osprey, the model's generated code, the engine, generators on each language's own parser, the runners, the reporters, conformance, then moving dart_mutant and Osprey onto it |
| [Osprey gaps](osprey-gaps.md) | Open 0.47.0 compiler/runtime gaps, upstream issue links, temporary workarounds, and the two legacy Rust crates waiting on them ([DEPEND-OSPREY], [ARCH-OSPREY-ONLY]) |

## Order of attack

Workstreams in rank order. `hard` mode takes the highest one with unclaimed work, root issue first.

0. **Remove Rust** ([Phase R](framework.md#phase-r-remove-rust-arch-osprey-only), [ARCH-OSPREY-ONLY]). Rust is banned; one legacy crate remains (`mutantkit-exec`; `mutantkit-model` was deleted once nothing but tests used it, `mutantkit-ospreyast` was replaced by `src/osprey/packages/generator-osprey`, and `mutantkit-treesitter` and `packs/` were deleted once `src/osprey/packages/generator-python` landed). Root: `mutantkit-exec` waits on [osprey#786](https://github.com/Nimblesite/osprey/issues/786), [#787](https://github.com/Nimblesite/osprey/issues/787) and [#788](https://github.com/Nimblesite/osprey/issues/788). Ranks above everything but a wrong verdict or an unsafe write.
1. **Osprey gaps** ([Phase 0](framework.md#phase-0-what-osprey-must-have-first-depend-osprey), [osprey-gaps.md](osprey-gaps.md)). Process roots: [osprey#786](https://github.com/Nimblesite/osprey/issues/786), [#787](https://github.com/Nimblesite/osprey/issues/787) and [#788](https://github.com/Nimblesite/osprey/issues/788) (0.47.0 shipped `#765`/`#770`; when all three ship, delete `mutantkit-exec`). C-FFI roots for Rank 1 generators: [osprey#795](https://github.com/Nimblesite/osprey/issues/795), [#796](https://github.com/Nimblesite/osprey/issues/796) and [#798](https://github.com/Nimblesite/osprey/issues/798).
2. **The contract** ([Phase 1](framework.md#phase-1-the-model-in-code-model-source)): in code since v0.1.0. Left: drop the model's own SHA-256 when [osprey#771](https://github.com/Nimblesite/osprey/issues/771) ships, and generate Osprey from the typeDiagram CLI with a tdbin codec when [typeDiagram#96](https://github.com/Nimblesite/typeDiagram/issues/96) ships.
3. **Walking skeleton** ([Phase 2](framework.md#phase-2-a-walking-skeleton-slow-and-correct)). `mutantkit run` works end to end: discovery, safety, workspace, splice, the command runner, baseline, score, exit codes, `list`, `report`, the kill test and the conformance fixture. Links are refused as source files and kept as links in the copy. Left, each waiting on Osprey: `mutantkit.toml` ([osprey#774](https://github.com/Nimblesite/osprey/issues/774)), proofs ([osprey#775](https://github.com/Nimblesite/osprey/issues/775)); and a Windows agent.
4. **Generators on first-party parsers** ([Phase 3](framework.md#phase-3-generators-on-first-party-parsers-generator-parser)). The parser ladder is [GENERATOR-PARSER]: the language's own front end first, a hand-written parser when there is none, tree-sitter last and only with a written reason. Done: shared generator library (`@mutantkit/generator-shared`) and `python` example generator. Next roots: Rank 1 C-interface example generator (waits on [osprey#795](https://github.com/Nimblesite/osprey/issues/795), [#796](https://github.com/Nimblesite/osprey/issues/796), [#798](https://github.com/Nimblesite/osprey/issues/798)) and per-generator non-compiling-share conformance.
5. **Fast, then reports, then migration** (Phases 4 to 7), in order.

## Quick wins

`easy` mode takes these first.

- A newer paper or tool release the research lacks (`/update-docs`)
- A spec section without a test plan item, or a plan item without a spec ID (`/update-docs`)
- A typeDiagram, tool or action pin behind its latest release
