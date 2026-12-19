---
name: code-dedup
description: Finds duplicated and dead code with deslop, then merges or deletes the worst of it with judgement. Use when the user says "deduplicate", "find duplicates", "remove dead code", "DRY up", or "code dedup".
---
# Code Dedup 🧹

Find with deslop, decide with judgement. A wrong merge is worse than a duplicate.

1. 📏 **Baseline:** `target/bin/deslop . --nohtml --nojson --output target/deslop-report --log-to-console --log-level error --no-color` (installed by `make _lint` once code lands); record the percentage
2. 🔎 **Gather:** the deslop MCP first (`duplicates` worst-first by mass, `cluster-by-id`, `compare-pair` on the exact ranges you intend to merge, `find-similar` before writing anything new). Rank files by `metrics.per_file[].duplicated_loc` from the JSON report, never the text report's overlapping spans
3. ⚖️ **Merge** real copy-paste: blocks differing only in a symbol or literal, 3+ near-identical call sites, one algorithm in two modules. Shared logic between the Osprey engine and the Rust generator is a model or protocol concern: generate it from [the model](../../../docs/models/mutation.td), don't copy it. **Leave** data (operator tables, pack queries), structural coincidence, already-factored wrappers, and merges that need a new bool parameter
4. 🗑️ **Delete** dead code, unused imports, stale comments and generated code nobody regenerates. No back-compat shims
5. 🟢 **Verify:** `make _lint`, the tests of the touched code; coverage never drops. Then **lower** `max_duplication_percent` in `.deslop.toml` to the new measurement and extend its history comment. ❌ ever raising it: over the ceiling means you added duplication
6. 📋 Report what merged, what you left and why, and duplication before and after

## 🤖 Pis deduplicate. They never test.

A pi gets its files and its clusters (path:start-end, largest first) and may only read, edit those files, use read-only git and `deslop`. ❌ tests, builds, commits, suppressions, weakened assertions. Watch its process tree and kill any build or test it starts. You review every line and run the tests yourself. ALWAYS `zai/glm-5.4`.
