---
name: bump-osprey
description: Moves MutantKit to a newer released Osprey compiler or registry package, ticks the Osprey gaps the release closed, and fixes what changed. Use when the user says "bump osprey", "update the compiler", or a new Osprey release is out.
---

# Bump Osprey ⬆️

1. 🏷️ `gh release view --repo Nimblesite/osprey`; read the notes for breaking changes and for the issues in [DEPEND-OSPREY] (first of all [osprey#765](https://github.com/Nimblesite/osprey/issues/765), `killProcess`)
2. 📌 Set `scripts/osprey-version` and replace the digests in `scripts/osprey-version.sha256` with the release's own `.sha256` values (no pin yet → create both, as [osprey-flutter](https://github.com/Nimblesite/osprey-flutter/tree/main/scripts) does). Same for each Osprey registry package the lock file pins
3. 🔁 For each [DEPEND-OSPREY] row the release claims to fix: run its probe from [Phase 0 of the plan](../../../docs/plans/framework.md) on the **released** compiler. Passes → tick the item with the evidence and update the table's state. Fails → comment the evidence on the Osprey issue and keep the row open
4. 🧪 `make _ci`. Red = a language change (fix the code) or a compiler bug (file it on [osprey](https://github.com/Nimblesite/osprey/issues) with a small repro, add it to [DEPEND-OSPREY], stay on the old version)
5. ❌ never change a conformance fixture's known survivors, a golden or a threshold to suit the new compiler
6. 📋 Report versions, gaps closed, what broke, what you fixed and any issue filed
