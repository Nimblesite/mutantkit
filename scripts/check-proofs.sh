#!/usr/bin/env bash
# [PROOF-ENGINE] Check every theorem in proofs/ with the pinned Lean, and prove the gate fails: a false theorem
# must be refused. Uses a `lean` on PATH when it is the pinned version, else the pinned release archive.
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

for proof in "$here"/proofs/*.lean; do
  "$lean" "$proof"
  echo "proved: ${proof#"$here"/}"
done

false_proof=$(mktemp -d)/False.lean
trap 'rm -rf "$(dirname "$false_proof")"' EXIT
echo 'theorem every_mutant_is_killed : 1 = 2 := rfl' > "$false_proof"
! "$lean" "$false_proof" > /dev/null 2>&1 || { echo "Lean accepted a false theorem: the proof gate proves nothing"; exit 1; }
