---
trigger: glob
description: "CI, scripts and make targets"
globs: ".github/**, Makefile, scripts/**"
paths:
  - ".github/**"
  - "Makefile"
  - "scripts/**"
---

# CI, scripts and make targets

- ⏱️ [CI-PHASES] Phase 1 Build + Analyze + Cache → Phase 2 every suite in parallel with coverage, ≤ 15 min each → Phase 3 coverage gate. Whole run ≤ 20 min or investigate. `CI` is the one required check and needs every job
- 🔐 Pin each action to a commit SHA with its version in a comment. Pull requests get `contents: read` only
- Pin tools in one place, each download verified against its SHA-256
- A gate is worth having only if it fails: each gate has failing cases in its tests
- 🏷️ [RELEASE-VERSION] One version: the package version in `src/osprey/packages/engine/osprey.toml`, which every build reports. A release bumps it in its PR, and `release.yml` refuses a tag that is not `v` plus it. A release carries the Lean check ready built, with its SHA-256 ([PROVER-BINARY])
- 🖱️ [RELEASE-DISPATCH] A manual start of `release.yml` on `main` with a new tag refuses a tag that exists, tags the commit (`scripts/tag-release.sh`) and releases it. Pushing a tag does the same as ever
- 🚫🦀 Rust is banned ([ARCH-OSPREY-ONLY]). The Rust jobs, `Cargo.toml` and the Rust coverage floor exist only until the legacy crates are replaced in Osprey and deleted; ❌ a new Rust job, crate or dependency. The version then moves to the Osprey package manifest
- Maintenance targets start with `_` and carry a `##` line for `make _help`
