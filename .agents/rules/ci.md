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
- 🏷️ [RELEASE-VERSION] The tag is the version. The source says `0.0.0-dev` in every place that names a version; `release.yml` stamps the tag into its own tree (`scripts/stamp-version.py`) and never into git. ❌ a version bump in a PR
- 📦 [RELEASE-PACKAGE] A release carries `mutantkit` and its Python, Osprey and AnTT generators for macOS arm64 and Linux x64 (`scripts/package.sh`), and the Lean check for Linux ([PROVER-BINARY]). Each archive is unpacked and tried before upload, has build provenance, and is named in a cosign-signed `SHA256SUMS`. `shipwright.json` lists the programs
- 🍺 [RELEASE-HOMEBREW] `scripts/homebrew-formula.sh` prints the formula of a release for [Nimblesite/homebrew-tap](https://github.com/Nimblesite/homebrew-tap). No Scoop until MutantKit is tested on Windows
- 🖱️ [RELEASE-DISPATCH] A manual start of `release.yml` on `main` with a new tag refuses a tag that exists, tags the commit (`scripts/tag-release.sh`) and releases it. Pushing a tag does the same as ever
- 🚫🦀 Rust is banned ([ARCH-OSPREY-ONLY]). The Rust jobs, `Cargo.toml` and the Rust coverage floor exist only until the legacy crates are replaced in Osprey and deleted; ❌ a new Rust job, crate or dependency. The version then moves to the Osprey package manifest
- Maintenance targets start with `_` and carry a `##` line for `make _help`
