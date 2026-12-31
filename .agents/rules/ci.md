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
- 📦 [RELEASE-PACKAGE] A release carries `mutantkit` and its Python, Osprey and AnTT generators for macOS arm64, Linux x64 and Windows x64 (`scripts/package.sh`; Windows builds in MSYS2 UCRT64, ships its `libwinpthread-1.dll` and is run once with no MSYS2 on PATH), and the Lean check for macOS and Linux ([PROVER-BINARY]). Each archive is unpacked and tried before upload, has build provenance, and is named in a cosign-signed `SHA256SUMS`. `shipwright.json` lists the programs
- 🍺 [RELEASE-HOMEBREW] After the release, `release.yml` checks the cosign bundle of its `SHA256SUMS`, writes `scripts/package-manifest.sh homebrew` to `Formula/mutantkit.rb` in [Nimblesite/homebrew-tap](https://github.com/Nimblesite/homebrew-tap) and pushes it with the org secret `BREW_SCOOP_PAT`; a missing token fails the release
- 🪣 [RELEASE-SCOOP] `scripts/package-manifest.sh scoop` prints the manifest of the win32-x64 archive for [Nimblesite/scoop-bucket](https://github.com/Nimblesite/scoop-bucket); `release.yml` pushes it to `bucket/mutantkit.json` just as it pushes the formula
- 🖱️ [RELEASE-DISPATCH] A manual start of `release.yml` on `main` with a new tag refuses a tag that exists, tags the commit (`scripts/tag-release.sh`) and releases it. Pushing a tag does the same as ever
- 🚫🦀 Rust is banned ([ARCH-OSPREY-ONLY]). The Rust jobs, `Cargo.toml` and the Rust coverage floor exist only until the legacy crates are replaced in Osprey and deleted; ❌ a new Rust job, crate or dependency. The version then moves to the Osprey package manifest
- Maintenance targets start with `_` and carry a `##` line for `make _help`
