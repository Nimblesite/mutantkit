---
name: spec-check
description: Finds disagreements between specs, the model, plans, code, tests, research and READMEs, then brings them into line. Use when the user says "check specs", "spec audit" or "verify specs".
argument-hint: "[optional spec ID or path filter]"
---

# Spec check 📐

`$ARGUMENTS`: a spec ID (`RUNNER-TIMEOUT`) or a path fragment. Empty = everything.

1. 🧾 `python3 scripts/check-spec-ids.py`: every `[GROUP-TOPIC]` and research key cited anywhere resolves, and each ID is defined once in `docs/specs/`. Fix bad IDs as you go: no numbers, no single words, one group's IDs adjacent
2. 🔗 For each section: the spec, [the model](../../../docs/models/mutation.td), [the plan](../../../docs/plans/framework.md), the code citing the ID, its tests and the READMEs. Every model type cites a spec ID and every spec ID that defines data has a model type. `typediagram verify` passes
3. 📚 Every design claim cites [the research](../../../docs/specs/research.md) by key, and the cited paper says what the spec says it does
4. ⚖️ Decide which side is wrong:
   - **Not built yet:** keep the spec; the gap is a plan item
   - **Spec is wrong:** asks for what won't work or nobody needs → change the spec
   - **Code is wrong:** contradicts a sound spec → fix the code, failing test first (`/fix-bug`)
   - **Tests, docs or plans stale:** fix them. A ticked item whose test is gone is unticked
   - **Missing links:** add the ID to the implementing code and its tests
   - **Generic or it is wrong:** a language or test tool named in the engine or model spec moves to a pack, generator or runner section
   - **Osprey-side:** a spec about the compiler or runtime goes to [osprey](https://github.com/Nimblesite/osprey/tree/main/docs/specs) as an issue
   - **Unclear:** change nothing; flag it ❓
5. ✂️ Keep specs tight: behaviour, not implementation trivia. Delete stale, duplicated or speculative text
6. 📋 Report each mismatch and its fix; ❓ items last, each with its options
