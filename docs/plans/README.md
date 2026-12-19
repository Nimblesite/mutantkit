# Plans

The backlog `/factory` reads ([PLAN-MAP]). A plan holds only what is left: tick an item `- [x]` with its SHA when it is done; `/release` deletes it once a release proves it, and deletes a plan whose last item went.

| Plan | What is left |
| --- | --- |
| [Framework](framework.md) | Everything: the gaps in Osprey, the model's generated code, the engine, the tree-sitter generator and Dart pack, the runners, the reporters, conformance, then moving dart_mutant and Osprey onto it |

## Order of attack

Workstreams in rank order. `hard` mode takes the highest one with unclaimed work, root issue first.

1. **Osprey gaps** ([Phase 0](framework.md#phase-0-what-osprey-must-have-first-depend-osprey)). Root: [osprey#765](https://github.com/Nimblesite/osprey/issues/765) `killProcess`. Nothing in the engine starts until it ships. Work it on the Osprey side. The probes are run; what failed is filed: [osprey#770](https://github.com/Nimblesite/osprey/issues/770) (children outlive a killed parent, also blocks the engine's first release), [#771](https://github.com/Nimblesite/osprey/issues/771) SHA-256, [#772](https://github.com/Nimblesite/osprey/issues/772) per-test coverage.
2. **The contract** ([Phase 1](framework.md#phase-1-the-model-in-code-model-source)): generated Osprey and Rust code from the model, mutant ids, round-trip tests. Can start before #765 ships; Osprey types come from typediagram-core, the Osprey tdbin codec waits on [typeDiagram#96](https://github.com/Nimblesite/typeDiagram/issues/96).
3. **Walking skeleton** ([Phase 2](framework.md#phase-2-a-walking-skeleton-slow-and-correct)). Blocked by 1.
4. **Tree-sitter generator and the Dart pack** ([Phase 3](framework.md#phase-3-the-tree-sitter-generator-and-the-dart-pack-generator-treesitter)). The Rust side can start after 2.
5. **Fast, then reports, then migration** (Phases 4 to 7), in order.

## Quick wins

`easy` mode takes these first.

- A newer paper or tool release the research lacks (`/update-docs`)
- A spec section without a test plan item, or a plan item without a spec ID (`/update-docs`)
- A typeDiagram, tool or action pin behind its latest release
