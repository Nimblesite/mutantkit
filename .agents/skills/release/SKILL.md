---
name: release
description: Drives the branch to a live, verified MutantKit release: /submit-pr to green, squash merge, /release-review, loop until SAFE, tag, then test each touched issue against the released build and close only those that pass. Use when the user says "release", "ship a release", "verify the release" or "close fixed issues".
---
# Release 🚢

🛑 Don't stop until it is live and verified. ❌ a release with a known regression, or whose review was skipped or ran on another commit. Only the `captain:mutantkit` holder pushes; FREEZE holds until the tag.

1. **`/submit-pr`** to green.
2. **Merge:** `gh pr merge <pr> --squash --delete-branch`; `git checkout main && git pull`. ❌ red, pending or skipped checks.
3. **`/release-review`** of `main` HEAD. BLOCK → branch, fix with a pinning test, back to 1.
4. **Tag** on SAFE: the next version after `gh release view --json tagName -q .tagName` (minor for features or a model version change, patch for fixes); nothing in the source is bumped ([RELEASE-VERSION]); `git tag vX.Y.Z && git push origin vX.Y.Z` (no way to push tags: `gh api -X POST repos/Nimblesite/mutantkit/actions/workflows/release.yml/dispatches -f ref=main -f 'inputs[tag]=vX.Y.Z'`, which tags `main` HEAD and releases it [RELEASE-DISPATCH]); watch `release.yml` to green. Every channel listed in `release.yml` must ship. Then Homebrew: download `SHA256SUMS` and its bundle, `cosign verify-blob`, write `scripts/homebrew-formula.sh vX.Y.Z SHA256SUMS` to `Formula/mutantkit.rb` in `Nimblesite/homebrew-tap` with `gh api`, and prove it with `brew install nimblesite/tap/mutantkit && brew test mutantkit` ([RELEASE-HOMEBREW]).
5. **Unlock:** release `captain:mutantkit`; broadcast "vX.Y.Z live, pushes open."
6. **Verify:** for each open issue touched since the last tag, reproduce its steps against the **released** build only (download it; prove the version), run its pinning test from the tag, then comment the evidence: version, steps, inputs, observed, verdict. ✅ all passed → `gh issue close`; 🔴 → keep open, label `regression`. ❌ closing on a dev build or via PR keywords. Then delete the verified `- [x]` plan items.

Report: PR, merge commit, review verdict, tag, release URL, issues closed and still open.
