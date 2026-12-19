---
name: refresh-research
description: Finds mutation testing papers and tools newer than docs/specs/research.md, verifies each by DOI, adds the ones that change how MutantKit should work, and carries their consequences into the spec and plan. Use when the user says "refresh research", "latest papers", "new research", or before a phase of the plan starts.
---

# Refresh Research 📚

The spec's decisions rest on [the research](../../../docs/specs/research.md). Keep it current, and keep it honest.

1. 🔎 **Find** what is newer than the latest year in the file: ICSE, FSE, ISSTA, ICST, ASE, Mutation workshop, TSE, TOSEM, EMSE and STVR proceedings; the [mutation-testing digest](https://mutating.tech/blog/); Crossref (`curl -sG https://api.crossref.org/works --data-urlencode "query.bibliographic=<title>"`); new releases of the [surveyed tools](../../../docs/specs/research.md#tools-surveyed-research-tools). Web search: `extended` mode for anything from the last year
2. ✅ **Verify** every candidate: its DOI resolves on `https://api.crossref.org/works/<doi>` and the authors, title, venue and year in the row match Crossref exactly. ❌ a paper you cannot resolve, ❌ a finding you have not read in the abstract or the paper itself. A preprint without a DOI goes in only with its arXiv ID and the word *preprint*
3. ⚖️ **Admit** only what changes, confirms or refutes a decision. Each row names the spec ID it drives; a row that drives nothing is not added
4. 📐 **Carry it through:** a finding that changes a decision updates the spec section that cites it, the model if data changes, and the plan if work changes, in the same commit. A finding that contradicts a decision is ❓ in the report until the spec is changed
5. 🧪 `make _lint`: every key cited resolves to a row
6. 📋 Report papers added, decisions changed, and candidates rejected with the reason
