#!/usr/bin/env bash
# [RELEASE-VERSION] A release tag is `v` plus the one version every build reports: the package version in
# src/osprey/packages/engine/osprey.toml. Usage: release-version.sh <tag> [osprey.toml]
set -euo pipefail
cd "$(dirname "$0")/.."
manifest=${2:-src/osprey/packages/engine/osprey.toml}
version=$(sed -n 's/^version = "\([^"]*\)"$/\1/p' "$manifest" | head -n 1)
[ -n "$version" ] && [ "$1" = "v$version" ] || { echo "tag $1 is not v$version, the version in $manifest [RELEASE-VERSION]"; exit 1; }
