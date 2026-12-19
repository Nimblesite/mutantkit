#!/usr/bin/env bash
# [RELEASE-VERSION] A release tag is `v` plus the one version every build reports: the workspace version in
# src/toolchain/Cargo.toml. Usage: release-version.sh <tag> [Cargo.toml]
set -euo pipefail
cd "$(dirname "$0")/.."
manifest=${2:-src/toolchain/Cargo.toml}
version=$(sed -n 's/^version = "\([^"]*\)"$/\1/p' "$manifest" | head -n 1)
[ -n "$version" ] && [ "$1" = "v$version" ] || { echo "tag $1 is not v$version, the version in $manifest [RELEASE-VERSION]"; exit 1; }
