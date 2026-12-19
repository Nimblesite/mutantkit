---
name: verify-release
description: After a MutantKit release, tests every open issue the release may have fixed against the RELEASED build, logs the evidence on each issue, and closes only the ones that pass. Use after a release goes live, or when the user says "verify the release", "close fixed issues", or "check tickets against the release".
---

# Verify Release ✅

Issues close only on evidence from the **released** MutantKit. A dev build, a local `target/` binary or a working-tree checkout proves nothing: its evidence is void and the issue stays open.

## 1. Get the release

```
V=$(gh release view --repo Nimblesite/mutantkit --json tagName -q .tagName | sed 's/^v//')
D=$(mktemp -d) && gh release download v$V --repo Nimblesite/mutantkit --archive tar.gz --dir "$D"
```

Every channel the release lists, installed from its public endpoint: the GitHub Release today; Homebrew, Scoop and registry packages once the plan adds them, each checked against its published SHA-256. **Prove what you're testing:** `mutantkit --version` (once there is a binary) or the tag's commit must report `$V`; use absolute paths, never a build from this checkout or a bare name from `PATH`. On a mismatch, 🛑 stop and report.

## 2. Collect candidates

Open issues touched since the previous tag: those referenced in PRs or commits between the two tags (`git log v<prev>..v$V`, `gh pr list --state merged --search "merged:>=<prev-date>"`), plus any open issue whose area the diff touched. Skip nothing because it looks unrelated.

## 3. Test each issue against the release

- Reproduce using the issue's own **Steps To Reproduce** and acceptance criteria, exactly, with the released build. A spec or docs issue is checked against the tagged files.
- Run the pinning test named in the fix PR and confirm it exists on the release tag (`git show v$V:<path>`). No pinning test → the fix isn't verified: write one, land it through `/release`, leave the issue open.
- Repeat with permutations: other languages, runners, platforms and edge inputs where the issue allows. A verdict issue is checked on a conformance fixture with known survivors.

## 4. Log evidence on the issue (always, pass or fail)

`gh issue comment <n> --body-file <file>` with: **Version tested** (the pasted proof from step 1, OS, channel), **Steps** (exact commands), **Inputs** (fixture or repo and its commit), **Observed** (actual output, not "works"), **Verdict** (✅ fixed in X.Y.Z / 🔴 still reproduces in X.Y.Z).

## 5. Close or keep

- ✅ Close only when every step passed on the released version: `gh issue close <n> --reason completed`.
- 🔴 Keep it open, add `regression` if it was said to be fixed, and feed it into the next `/release`.
- ❌ Closing via PR keywords, without a version-stamped evidence comment, or on a dev build's result.
- 🧹 **Then clear the plans:** delete each `- [x]` item this release verified, and a plan whose last item went; drop the closed issue from `docs/plans/README.md`. An item that failed here is unticked, not deleted.

Pi agents may run repros; their evidence counts only after you rerun it yourself on the released build.

Report: version tested, issues closed, issues still open with the reason.
