---
name: release-review
description: Hostile review of main HEAD against the last release tag, hunting wrong verdicts, unsafe file or process handling, regressions and weakened gates, ending in SAFE or BLOCK. Use when the user says "release review", "adversarial review" or "regression review", and in every /release.
---
# Release Review 🕵️

Assume it is broken and prove where. `T=$(gh release view --json tagName -q .tagName)`; HEAD = `origin/main`, clean tree, its PR green. Read **every** file in `git diff $T..HEAD` beside `git show $T:<path>`, riskiest first. ❌ sampling.

1. ⚖️ **Wrong verdicts:** a tooling or build failure counted as a kill, a score outside [SCORE-DEFINITION], a mutant missing from the report ([SCORE-HONEST])
2. 🛡️ **Safety:** writes outside scratch and report folders ([SAFETY-SOURCE-UNTOUCHED]); a process that can outlive the engine ([SAFETY-CLEANUP]); untrusted paths, plugin replies or config used unchecked ([SAFETY-INPUT]); memory safety; panics ([FAILURE-EXPLICIT])
3. 📐 **Contract:** a model change without a version bump ([PROTOCOL-VERSION]); a changed mutant id or reused operator id; a language or test tool named in the engine or model
4. 🧪 **Weakened proof:** deleted or skipped tests, dropped assertions, changed known survivors, lowered floors or a raised `.deslop.toml` ceiling, new `if:` skips, raised timeouts, lint `allow`s, unpinned actions
5. ⚔️ **Attack** each behaviour change with a repro (empty, huge, unicode paths, hanging test, crashing runner, malformed frame, off by one). One targeted test at a time; ❌ full CI

**Verdict:** confirmed = mechanism + command showing input → wrong output. Any confirmed finding → **BLOCK**; else **SAFE** with the version bump. A bug already in `$T` → `gh issue create --label bug`; one new since `$T` blocks and goes through `/fix-bug`. Pi (`zai/glm-5.4`) output is leads only. Reply: verdict, findings by severity, files reviewed.
