---
name: upgrade-packages
description: Upgrades every pinned tool, action and dependency to its latest version, deletes unused ones, and fixes what breaks. Use when the user says "upgrade packages", "update dependencies", "bump versions", "update packages", or "upgrade deps".
argument-hint: "[--check-only] [--major] [package-name]"
---

# Upgrade Packages 📦

`--check-only` stops after listing; `--major` takes breaking bumps; a name upgrades just that one.

| Pinned in | List | Upgrade |
|---|---|---|
| `.github/workflows/*.yml` (actions by SHA) | `gh api repos/<owner>/<repo>/releases/latest` per action | New SHA with its version in a comment ([CI rule](../../rules/ci.md)) |
| `scripts/lint.sh` (`uvx` tools, `typediagram`) | `uvx pip index versions <tool>`, `npm view typediagram version` | Edit the pin |
| `scripts/osprey-version` | `/bump-osprey` | `/bump-osprey` |
| `src/toolchain/Cargo.toml` (once it exists) | `cargo update --dry-run --verbose` | `cargo update` (edit the requirement first for `--major`) |
| Osprey registry dependencies (once they exist) | the package manager's outdated listing | its upgrade command |

1. List outdated pins in every row first. `--check-only` → report and stop
2. Read each major bump's changelog or migration guide
3. Upgrade; ❌ hand-edited lockfiles, ❌ downgrades except to roll back a broken bump
4. Delete unused dependencies (`cargo machete`) and merge overlapping ones; ❌ adding one without need or with a vulnerability history
5. `make _lint` and the touched packages' build and tests; fix breaking changes in the code. ❌ `make _ci` here: it runs in `/submit-pr`
6. Commit with explicit paths. Report old → new versions, skipped ones and why, and the check results
