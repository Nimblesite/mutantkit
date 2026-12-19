---
name: release
description: Drives the current branch to a live MutantKit release — one captain, PR, local CI racing remote CI, root-cause fixes, squash merge, adversarial release review — looping until the review finds no regressions, then tags and verifies the published release. Use when the user says "release", "ship a release", "get a release live", or "cut a release".
---

# Release 🚢

```
/submit-pr (captain, FREEZE, push, PR, race CI to green) → squash merge
   → /release-review → BLOCK? → fix → back to /submit-pr
                     → SAFE?  → tag → /verify-release
```

🛑 **Don't stop until the release is live and verified.** Red CI, a failed review or a broken publish is the next fix.

🛑 **ILLEGAL release:** one shipping a known regression, or whose `/release-review` against the previous tag was skipped, partial, or run on any commit but the one tagged.

## 🛑 Hard rules (broken → fix it at once, keep going, list it in the report)

1. **ONE captain:** whoever holds the TMC lock `captain:mutantkit` (`/submit-pr` step 0). ❌ claiming captain by message.
2. **ONLY the captain pushes, and FREEZE** holds until the tag is out, not just until the PR is green.
3. **[CI-PHASES] first** ([CI rule](../../rules/ci.md)): a broken phase or a run over 20 minutes is fixed before anything else.
4. **[TMC-SYNC](../../../AGENTS.md):** read TMC every 5 minutes in a loop; joining mid-way → read the captain's plan, claim an `open:` job, start now; report each step to the captain, move only on its `GO`.

## 1. `/submit-pr`

Captaincy, freeze, push, PR and local CI racing remote CI to green. The captain keeps `captain:mutantkit` through step 5.

## 2. Squash merge on green

`gh pr merge <pr> --squash --delete-branch`, then `git checkout main && git pull`. ❌ red, pending or skipped checks; ❌ admin overrides.

## 3. `/release-review`

Hostile review of `main` HEAD against the last tag. Split the files across agents; the captain reviews the riskiest itself. Each confirmed regression blocks the tag.

## 4. Loop or tag

- **BLOCK:** branch off `main`, fix each finding with a pinning test, back to step 1.
- **SAFE on the exact HEAD:** bump from `gh release view --json tagName -q .tagName` (`v0.1.0` if none): minor for features or a model version change ([PROTOCOL-VERSION]), patch for fixes. `git tag vX.Y.Z && git push origin vX.Y.Z`. Watch `release.yml`; fix reds at the root as in `/submit-pr`.
- 📦 **Every channel ships or the release failed.** Today that is the GitHub Release (tagged source and notes; [REPO-NO-ARTIFACTS]). When the plan adds binaries, Homebrew, Scoop or registry packages, each is proved from its public endpoint by `release.yml`, and this list grows in the same change. A new registry package waits for the owner's approval: iMessage the receipts once, together.

## 5. Unlock

Release green → release `captain:mutantkit`; broadcast "RELEASE[<branch>] vX.Y.Z live. Pushes open, branch off main."

## 6. `/verify-release`

## Rules

- One branch, one worktree. Commit every step; only the captain pushes. ❌ kill VS Code processes.
- Pi: ALWAYS `zai/glm-5.4`. You launched it, you own its output: review every line and fix whatever it breaks.
- Report: captain, PR, pushes (count, why), merge commit, review verdict, tag, release URL, issues verified.
