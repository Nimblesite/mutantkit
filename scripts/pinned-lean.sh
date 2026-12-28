#!/usr/bin/env bash
# [PROOF-ENGINE] Prints the path of the pinned Lean: the `lean` on PATH when it is that version, else the pinned
# release archive, checked against its SHA-256.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck disable=SC1091
. "$here/scripts/pins"

pinned_lean() {
  case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) platform=darwin_aarch64 want=$LEAN_SHA256_DARWIN_ARM64 ;;
    Linux-x86_64) platform=linux want=$LEAN_SHA256_LINUX_X64 ;;
    *) echo "no Lean pinned for $(uname -s)-$(uname -m)" >&2; exit 1 ;;
  esac
  cache=${MUTANTKIT_LEAN_CACHE:-$HOME/.cache/mutantkit/lean}
  "$here/scripts/fetch-pinned.sh" "https://github.com/leanprover/lean4/releases/download/v${LEAN_VERSION}/lean-${LEAN_VERSION}-${platform}.tar.zst" "$want" "$cache/$LEAN_VERSION"
  echo "$(cd "$cache" && pwd)/${LEAN_VERSION}/lean-${LEAN_VERSION}-${platform}/bin/lean"
}

lean=lean
case "$(lean --version 2> /dev/null || true)" in
  "Lean (version ${LEAN_VERSION},"*) ;;
  *) lean=$(pinned_lean) ;;
esac
echo "$lean"
