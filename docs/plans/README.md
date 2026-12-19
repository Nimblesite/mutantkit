# Plans

The backlog `/factory` reads ([PLAN-MAP]). A plan holds only what is left: tick an item `- [x]` with its SHA when it is done; `/release` deletes it once a release proves it, and deletes a plan whose last item went.

| Plan | What is left |
| --- | --- |
| [Framework](framework.md) | Everything: the gaps in Osprey, the model's generated code, the engine, the tree-sitter generator and Dart pack, the runners, the reporters, conformance, then moving dart_mutant and Osprey onto it |

## Order of attack

Workstreams in rank order. `hard` mode takes the highest one with unclaimed work, root issue first.

1. **Osprey gaps** ([Phase 0](framework.md#phase-0-what-osprey-must-have-first-depend-osprey)). Roots: [osprey#765](https://github.com/Nimblesite/osprey/issues/765) `killProcess` and [osprey#770](https://github.com/Nimblesite/osprey/issues/770) children dying with a killed parent. Nothing in the engine starts until both ship. Work them on the Osprey side.
2. **The contract** ([Phase 1](framework.md#phase-1-the-model-in-code-model-source)): in code since v0.1.0. Left: drop the model's own SHA-256 when [osprey#771](https://github.com/Nimblesite/osprey/issues/771) ships, and generate Osprey from the typeDiagram CLI with a tdbin codec when [typeDiagram#96](https://github.com/Nimblesite/typeDiagram/issues/96) ships.
3. **Walking skeleton** ([Phase 2](framework.md#phase-2-a-walking-skeleton-slow-and-correct)). Everything that starts no process is built: discovery, safety, workspace, splice, score, exit codes, `list`, `report`, the command runner's judgement, the red-baseline stop and the conformance fixture. Left, each waiting on Osprey: running commands (#765, #770), symlinks ([osprey#493](https://github.com/Nimblesite/osprey/issues/493)), `mutantkit.toml` ([osprey#774](https://github.com/Nimblesite/osprey/issues/774)), proofs ([osprey#775](https://github.com/Nimblesite/osprey/issues/775)); and a Windows agent.
4. **Tree-sitter generator and the Dart pack** ([Phase 3](framework.md#phase-3-the-tree-sitter-generator-and-the-dart-pack-generator-treesitter)). Done: Python and Dart packs as data, with conformance corpora.
5. **Fast, then reports, then migration** (Phases 4 to 7), in order.

## Quick wins

`easy` mode takes these first.

- A newer paper or tool release the research lacks (`/update-docs`)
- A spec section without a test plan item, or a plan item without a spec ID (`/update-docs`)
- A typeDiagram, tool or action pin behind its latest release
