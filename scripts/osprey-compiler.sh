#!/usr/bin/env bash
# [DEPEND-OSPREY-PIN] Install and cache the released Osprey compiler named by scripts/osprey-version,
# checking the downloaded archive against its pinned SHA-256 before unpacking. Prints the binary path.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck disable=SC1091
. "$here/scripts/osprey-version"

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
bin="${cache}/${OSPREY_VERSION}/osprey-${OSPREY_VERSION}-${platform}/${exe}"

if [ ! -x "$bin" ]; then
  fetch=$(mktemp -d)
  trap 'rm -rf "$fetch"' EXIT
  curl -fsSL -o "$fetch/$archive" \
    "https://github.com/Nimblesite/osprey/releases/download/v${OSPREY_VERSION}/${archive}"
  if command -v sha256sum >/dev/null; then
    got=$(sha256sum "$fetch/$archive" | cut -d' ' -f1)
  else
    got=$(shasum -a 256 "$fetch/$archive" | cut -d' ' -f1)
  fi
  [ "$got" = "$want" ] || { echo "$archive SHA-256 is $got, expected $want" >&2; exit 1; }
  mkdir -p "$cache/${OSPREY_VERSION}.part"
  tar -xzf "$fetch/$archive" -C "$cache/${OSPREY_VERSION}.part"
  rm -rf "${cache:?}/${OSPREY_VERSION:?}"
  mv "$cache/${OSPREY_VERSION}.part" "$cache/${OSPREY_VERSION}"
fi

actual=$("$bin" --version | sed -n 1p | tr -d '\r')
[ "$actual" = "osprey ${OSPREY_VERSION}" ] || { echo "$bin reported '$actual', expected 'osprey ${OSPREY_VERSION}'" >&2; exit 1; }
echo "$bin"
