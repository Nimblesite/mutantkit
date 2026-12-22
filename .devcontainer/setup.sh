#!/usr/bin/env bash
# Installs what this repo's checks need. Run by the cloud environments of Claude Code (environment and
# SessionStart hook), Google Antigravity (.agents/environment.json) and Codex, so it must be safe to rerun.
# Every tool lands in /usr/local/bin, so no shell needs its PATH changed.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
export DEBIAN_FRONTEND=noninteractive

as_root() { if [ "$(id -u)" = 0 ]; then "$@"; else sudo --preserve-env=DEBIAN_FRONTEND "$@"; fi; }

apt_packages() {
  local package missing=()
  for package in "$@"; do dpkg -s "$package" >/dev/null 2>&1 || missing+=("$package"); done
  [ "${#missing[@]}" -gt 0 ] || return 0
  as_root apt-get update -qq
  as_root apt-get install -y -qq --no-install-recommends "${missing[@]}" >/dev/null
}

# <url> <sha256>: installs every program in a release archive into /usr/local/bin.
release() {
  local tmp
  tmp=$(mktemp -d)
  curl -fsSL --retry 3 -o "$tmp/archive" "$1"
  echo "$2  $tmp/archive" | sha256sum --check --quiet
  mkdir "$tmp/out"
  tar -xf "$tmp/archive" -C "$tmp/out"
  find "$tmp/out" -type f -perm -u+x -print0 | as_root xargs -0 install -m 755 -t /usr/local/bin
  rm -rf "$tmp"
}

[ "$(uname -m)" = x86_64 ] || { echo "Only x86_64 Linux is supported, as in CI" >&2; exit 1; }

apt_packages build-essential curl libclang-dev python3 xz-utils zstd

# The linters run through uvx.
command -v uvx >/dev/null || release https://github.com/astral-sh/uv/releases/download/0.14.0/uv-x86_64-unknown-linux-gnu.tar.gz \
  5ef099434875a9c9178db4c6d058b829f9b0619aaf9258ee38dec848acc216b9

# Osprey, Lean and typeDiagram install themselves at the versions in scripts/pins.
pids=()
scripts/osprey-compiler.sh >/dev/null & pids+=("$!")
scripts/check-proofs.sh >/dev/null & pids+=("$!")
scripts/models.sh --check >/dev/null & pids+=("$!")
for pid in "${pids[@]}"; do wait "$pid"; done
