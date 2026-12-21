---
name: code-dedup
description: Finds duplicated and dead code with deslop and merges or deletes the worst, with judgement. Use when the user says "deduplicate", "remove dead code", "DRY up" or "code dedup".
---
# Code Dedup 🧹

1. 📏 Measure with the deslop CLI; find with the deslop MCP (`duplicates`, `compare-pair` on exact ranges, `find-similar` before writing new code)
2. ⚖️ Merge real copy-paste (>10 shared lines or 3+ copies). Shared logic → generate it from the model. Rust is banned ([ARCH-OSPREY-ONLY]): duplicated logic in the legacy Rust is fixed by replacing it in Osprey and deleting the Rust, never by adding Rust. Leave data tables, operator tables, coincidental shapes. A wrong merge is worse than a duplicate
3. 🗑️ Delete dead code, unused imports, stale comments. No shims
4. 🟢 `make _lint` and touched tests green; then lower `max_duplication_percent` in `.deslop.toml` to the new figure. ❌ raise it
5. 🤖 Pis (`zai/glm-5.4`) only edit their assigned clusters: ❌ tests, builds, commits. You verify every line
