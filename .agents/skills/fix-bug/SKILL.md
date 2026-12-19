---
name: fix-bug
description: Fixes a bug test-first. Use when the user reports a bug, unexpected behaviour or something broken.
---
# Fix Bug 🐛

1. 🔍 Reproduce: state input → wrong output; find the root cause. A wrong verdict, a wrong score or a touched user file is a 🛑 accuracy bug: say so first
2. 🧪 Extend the nearest end-to-end test with the failing case (many inputs, many assertions): a conformance fixture with its known survivors ([CONFORM-SUITE]), or the plugin's conformance run. A gate script → its failing cases. ❌ new test files when one fits
3. 🔴 Run only that test; it must fail because of the bug
4. 🔧 Fix the root cause, smallest diff. ❌ change the test to pass. A bug in Osprey → an issue on [osprey](https://github.com/Nimblesite/osprey/issues) with the repro, listed in [DEPEND-OSPREY]; ❌ silent workarounds
5. 🟢 Rerun it, then the tests covering the code you touched. ❌ `make _ci` or whole suites mid-item: they run in `/submit-pr`, alongside CI
6. 📋 Report cause, fix and test. Can't write a test → say why, fix anyway with a repro
