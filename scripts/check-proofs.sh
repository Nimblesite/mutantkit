#!/usr/bin/env bash
# [PROOF-ENGINE] Check every theorem in proofs/ with the pinned Lean, and prove the gate fails: a false theorem
# must be refused. Uses a `lean` on PATH when it is the pinned version, else the pinned release archive.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck disable=SC1091
. "$here/scripts/pins"

lean=$("$here/scripts/pinned-lean.sh")

for proof in "$here"/proofs/*.lean; do
  "$lean" "$proof"
  echo "proved: ${proof#"$here"/}"
done

false_proof=$(mktemp -d)/False.lean
trap 'rm -rf "$(dirname "$false_proof")"' EXIT
echo 'theorem every_mutant_is_killed : 1 = 2 := rfl' > "$false_proof"
! "$lean" "$false_proof" > /dev/null 2>&1 || { echo "Lean accepted a false theorem: the proof gate proves nothing"; exit 1; }
