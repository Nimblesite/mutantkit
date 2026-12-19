---
name: ci-prep
description: Runs this repo's full CI suite locally alongside the PR's CI, fastest first, and fixes every failure at its root without holding a push. Use before pushing, while a PR's CI runs, when CI is red, or when the user says "fix ci". Pass --failing to start from the GitHub logs.
---
# CI Prep 🚦

1. 🔴 `--failing` → `gh run view <id> --log-failed` for EVERY failed job; list every failure
2. 📖 Re-read `.github/workflows/*.yml` and the `Makefile`. ❌ assume
3. ⚡ Fastest first: `make _lint`, then build, then tests shortest first, each under `time`. Over half its CI timeout = red: split it ([CI-PHASES])
4. 🔧 A red → run just it, fix the root cause, send the captain the SHA at once; keep going. ❌ suppressions, skips, dropped assertions, weaker gates, raised timeouts, reruns
5. 📋 Post on TMC: `<check> PASS|FAIL <SHA> <minutes>`
