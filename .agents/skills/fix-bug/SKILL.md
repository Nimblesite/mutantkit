---
name: fix-bug
description: Fixes a bug test-first. Use when the user reports a bug, unexpected behaviour or something broken.
---
# Fix Bug 🐛

1. 🔍 Reproduce: input → wrong output; find the root cause. A wrong verdict or a touched user file is a 🛑 accuracy bug: say so first
2. 🧪 Extend the nearest end-to-end test (a conformance fixture with known survivors, [CONFORM-SUITE]) with the failing case, many inputs and assertions
3. 🔴 Run only that test: it must fail
4. 🔧 Fix the root cause, smallest diff. State the fixed rule as a proof or a compiler guarantee if either can ([PROOF-ENGINE]). ❌ edit the test to pass. An Osprey bug → an issue on [osprey](https://github.com/Nimblesite/osprey/issues) with the repro, listed in [DEPEND-OSPREY]
5. 🟢 Rerun it and the tests for the touched code. ❌ `make _ci` here
6. 📋 Report cause, fix, test
