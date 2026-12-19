---
name: submit-pr
description: Takes the push captaincy, pushes the branch, opens or updates its PR, then races the PR's CI with /ci-prep and fixes every red at its root until green. Use when the user asks to submit, create or open a PR, and from /release.
---
# Submit PR 🚀

1. 🔒 `lock query captain:mutantkit`. Held → ACK the holder, take its assignments, ❌ push. Free → acquire, renew every 5 minutes, tell every agent "PR[<branch>] captain <name>. FREEZE. Only I push."
2. 📝 `/update-docs` on the branch's diff; commit its fixes before every push. A behaviour change without its doc is not ready
3. 🚀 Never from `main`. `git push`; `gh pr create --body-file` from [the template](../../../.github/pull_request_template.md), sourced only from `git diff origin/main...HEAD`: what, spec IDs, each test and what it asserts, any model version change. ❌ closing keywords
4. 🏁 Run `/ci-prep` locally WHILE CI runs, split across agents. Every red, not the first: one agent per failure; push the moment every known red is fixed
5. 🎲 Flake → remove the nondeterminism. ❌ reruns, skips, `continue-on-error`, raised timeouts
6. 🟢 All checks green → done. ❌ merge here. Outside a release, release the lock
