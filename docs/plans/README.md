# Plans

The backlog `/factory` reads ([PLAN-MAP]). A plan holds only what is left: tick an item `- [x]` with its SHA when it is done; `/release` deletes it once a release proves it, and deletes a plan whose last item went.

| Plan | What is left |
| --- | --- |
| [Framework](framework.md) | Everything: the gaps in Osprey, the model's generated code, the engine, generators on each language's own parser, the runners, the reporters, conformance, then moving dart_mutant and Osprey onto it |

## Order of attack

Workstreams in rank order. `hard` mode takes the highest one with unclaimed work, root issue first.

0. **Remove Rust** ([Phase R](framework.md#phase-r-remove-rust-arch-osprey-only), [ARCH-OSPREY-ONLY]). Rust is banned; two legacy crates remain (`mutantkit-model` and `mutantkit-exec`; `mutantkit-ospreyast` was ported to `src/osprey/packages/generator-osprey`, and `mutantkit-treesitter` and `packs/` were deleted once `src/osprey/packages/generator-python` landed). Root: `mutantkit-exec` waits on osprey#786, #787 and #788, then `mutantkit-model` goes with it. Ranks above everything but a wrong verdict or an unsafe write.
1. **Osprey gaps** ([Phase 0](framework.md#phase-0-what-osprey-must-have-first-depend-osprey)). Roots: [osprey#765](https://github.com/Nimblesite/osprey/issues/765) `killProcess` and [osprey#770](https://github.com/Nimblesite/osprey/issues/770) children dying with a killed parent. Worked around by `mutantkit-exec` ([RUNNER-COMMAND-EXEC]); when both ship, delete the helper.
2. **The contract** ([Phase 1](framework.md#phase-1-the-model-in-code-model-source)): in code since v0.1.0. Left: drop the model's own SHA-256 when [osprey#771](https://github.com/Nimblesite/osprey/issues/771) ships, and generate Osprey from the typeDiagram CLI with a tdbin codec when [typeDiagram#96](https://github.com/Nimblesite/typeDiagram/issues/96) ships.
3. **Walking skeleton** ([Phase 2](framework.md#phase-2-a-walking-skeleton-slow-and-correct)). `mutantkit run` works end to end: discovery, safety, workspace, splice, the command runner, baseline, score, exit codes, `list`, `report`, the kill test and the conformance fixture. Links are refused as source files and kept as links in the copy. Left, each waiting on Osprey: `mutantkit.toml` ([osprey#774](https://github.com/Nimblesite/osprey/issues/774)), proofs ([osprey#775](https://github.com/Nimblesite/osprey/issues/775)); and a Windows agent.
4. **Generators on first-party parsers** ([Phase 3](framework.md#phase-3-generators-on-first-party-parsers-generator-parser)). The parser ladder is [GENERATOR-PARSER]: the language's own front end first, a hand-written parser when there is none, tree-sitter last and only with a written reason. Root: the shared generator library ([GENERATOR-SHARED]).
5. **Fast, then reports, then migration** (Phases 4 to 7), in order.

## Quick wins

`easy` mode takes these first.

- A newer paper or tool release the research lacks (`/update-docs`)
- A spec section without a test plan item, or a plan item without a spec ID (`/update-docs`)
- A typeDiagram, tool or action pin behind its latest release
