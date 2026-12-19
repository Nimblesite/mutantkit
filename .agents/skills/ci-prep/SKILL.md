---
name: ci-prep
description: Runs this repo's full CI suite locally, split across agents and timed, alongside the PR's CI, fastest checks first, and fixes every failure at its root without ever holding a push. Use before pushing, while a PR's CI runs (/submit-pr), when CI is red, or when the user says "fix ci". Pass --failing to start from the GitHub logs.
---
# CI Prep 🚦

🔄 **[TMC-SYNC](../../../AGENTS.md):** read TMC every 5 minutes in a loop; joining mid-way → read the captain's plan, claim an `open:` job, start now; report each step to the captain, move only on its `GO`.

🛑 **Run it all, block nothing.** Every CI job's `make` target runs locally alongside the PR's CI. ❌ holding a push until it finishes: a found fix goes to the captain at once.

1. 🔴 `--failing` → `gh run view <id> --log-failed` for EVERY failed job; list every failure (check, file, line, error). Fix them all, not just the first
2. 📖 Re-read `.github/workflows/*.yml` and the [`Makefile`](../../../Makefile) every time. ❌ assume the steps
3. ⚡ **Fastest first:** `make _lint` (links, spec IDs and research keys, the typeDiagram model and its tdbin check, shell, Python, workflows, pinned actions); then format, analysis and compile of the touched packages; then the tests, shortest suite first, each under `time`. A target over half its CI `timeout-minutes` is red: split it ([CI-PHASES])
4. 🔧 A red → run just that check, fix the root cause, rerun it, send the captain the SHA at once; the suite keeps running. ❌ suppressions, skipped tests, dropped assertions, weaker gates, raised timeouts, reruns
5. 🪟 A platform this machine can't run (Windows, Linux-only jobs) → the nearest equivalent, and read its CI log first
6. 📋 Post: "<check> PASS|FAIL <SHA> <minutes>"
7. 🤖 Pi: ALWAYS `zai/glm-5.4`. You launched it, you own its output: review every line and fix whatever it breaks
