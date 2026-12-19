---
name: update-docs
description: Brings MutantKit's docs (README and the website once it exists, then docs/specs, the model, research and plans) in line with the code and with each other. Fixes wrong and stale facts first, runs every documented step, checks spec IDs, the model and citations, and cuts fluff. Use when the user says "update docs", "fix the docs", "check specs" or "spec audit", after a feature lands, and from /submit-pr before every push.
---
# Update Docs 📝

🎯 Accuracy first: wrong docs are bugs. Fluff second, style last. 📣 Read [Osprey's messaging brief](https://github.com/Nimblesite/osprey/blob/main/docs/messaging/osprey.md) first (MutantKit has none of its own); every word follows it. Scope: the branch's diff (`git diff origin/main...HEAD --stat`); standalone, everything since the docs last changed.

1. 🔎 **User-facing docs first** (README; the website when the plan adds one): each claim matches the code, never memory: CLI flags from `mutantkit --help`, statuses from [the model](../../../docs/models/mutation.td), versions from `gh release view`. Not shipped → `🚧 not released yet` or remove
2. ✅ **Run every step** exactly as written, on the released build. A failing step is a doc bug or a `/fix-bug`
3. 🧱 **Each page:** the concept in 1–3 sentences, then real examples with real output, then rules. ✂️ Cut filler ("seamlessly", "robust", "powerful", "leverage", "simply", "comprehensive"), hedges, repetition
4. 🔗 **Specs agree:** `python3 scripts/check-spec-ids.py`, `typediagram verify docs/models/mutation.td`, `python3 scripts/check-links.py`. Per spec ID, the spec, model, [plan](../../../docs/plans/framework.md), code and tests agree; fix the wrong side (bad code → `/fix-bug`, stale tick → untick, a language or test tool in the engine or model → a pack, generator or runner). Unclear → ❓
5. 📚 **Research:** each design claim cites [the research](../../../docs/specs/research.md) and the paper says it; a newer paper that changes a decision goes in, DOI checked on Crossref
6. 📋 Commit; report facts fixed, steps run, ❓ items with options
