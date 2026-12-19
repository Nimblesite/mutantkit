---
trigger: glob
description: "Documentation"
globs: "docs/**, **/*.md"
paths:
  - "docs/**"
  - "**/*.md"
---

# Documentation

- Spec IDs are hierarchical slugs (`[GROUP-TOPIC]`), never numbers, each defined once as a heading in `docs/specs/` (`scripts/check-spec-ids.py`). Code, tests and plans cite them
- A plan holds only what is left: tick items as they are proven, delete a plan once all of it is proven
- Every relative link resolves (`scripts/check-links.py`); osprey's specs by full URL
- Data types are declared in [typeDiagram](https://typediagram.dev/docs/language-reference.html) under `docs/models/` and code is generated from them. Mermaid for other diagrams, no ASCII art
- A claim about mutation testing cites [the research](../../docs/specs/research.md) by its key, and a new source is added there with a DOI that resolves
