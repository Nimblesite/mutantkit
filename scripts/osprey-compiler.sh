#!/usr/bin/env bash
# [DEPEND-OSPREY-PIN] Install and cache the released Osprey compiler named by scripts/pins,
# checking the downloaded archive against its pinned SHA-256 before unpacking. Prints the binary path.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck disable=SC1091
. "$here/scripts/pins"

case "$(uname -s)-$(uname -m)" in
  Darwin-arm64)
    platform=darwin-arm64
    want=$OSPREY_SHA256_DARWIN_ARM64
    exe=osprey
    ;;
  Linux-x86_64)
    platform=linux-x64
    want=$OSPREY_SHA256_LINUX_X64
    exe=osprey
    ;;
  MINGW*-x86_64 | MSYS*-x86_64 | CYGWIN*-x86_64)
    platform=win32-x64
    want=$OSPREY_SHA256_WIN32_X64
    exe=osprey.exe
    ;;
  *)
    echo "no released Osprey compiler pinned for $(uname -s)-$(uname -m)" >&2
    exit 1
    ;;
esac

cache=${1:-${MUTANTKIT_OSPREY_CACHE:-$HOME/.cache/mutantkit/osprey}}
archive="osprey-${OSPREY_VERSION}-${platform}.tar.gz"
"$here/scripts/fetch-pinned.sh" "https://github.com/Nimblesite/osprey/releases/download/v${OSPREY_VERSION}/${archive}" "$want" "$cache/$OSPREY_VERSION"
# Absolute, so a caller that changes folder (cargo test) still finds it.
bin="$(cd "$cache" && pwd)/${OSPREY_VERSION}/osprey-${OSPREY_VERSION}-${platform}/${exe}"

actual=$("$bin" --version | sed -n 1p | tr -d '\r')
[ "$actual" = "osprey ${OSPREY_VERSION}" ] || { echo "$bin reported '$actual', expected 'osprey ${OSPREY_VERSION}'" >&2; exit 1; }
echo "$bin"
