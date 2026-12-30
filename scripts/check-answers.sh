#!/usr/bin/env bash
# [PROVER-SIGNER] What the program `breaks` tells whoever reruns a signer's break of compiled code: the answer of a function for an input, and whether a
# theorem stays true on the broken code. MUTANTKIT_CRUSHER names the folder of a kit that is built.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
lean=$("$here/scripts/pinned-lean.sh")
kit=${MUTANTKIT_CRUSHER:-${MUTANTKIT_TOOL_CACHE:-$HOME/.cache/mutantkit}/crusher}
[ -n "${MUTANTKIT_CRUSHER:-}" ] || "$here/scripts/build-crusher.sh" "$kit"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
sysroot=$("$lean" --print-prefix)
mkdir "$work/shipped" "$work/broken"
cp "$here"/tests/crusher/fakes/{LlvmSubset,EmittedMod,EmittedDaysMod,EmittedCrashes}.lean "$work/shipped/"
cp "$work"/shipped/*.lean "$work/broken/"
# The broken code adds 2 where the shipped code adds 1.
sed -i.was 's/\.const 1 1,/.const 1 2,/' "$work/broken/EmittedMod.lean"
! cmp -s "$work/shipped/EmittedMod.lean" "$work/broken/EmittedMod.lean" || { echo "nothing is broken" >&2; exit 1; }
for folder in shipped broken; do
  # The proofs do not fit the broken code. It is asked beside the proof file as it was compiled over the shipped code.
  for module in LlvmSubset EmittedMod EmittedDaysMod $([ $folder = broken ] || echo EmittedCrashes); do
    (cd "$work/$folder" && LEAN_PATH=. "$lean" -o "$module.olean" "$module.lean" > /dev/null)
  done
done
cp "$work/shipped/EmittedCrashes.olean" "$work/broken/"
failed=0
# asked FOLDER WANTED ARGUMENT...: what the program says of the code in FOLDER, its complaint included.
asked() {
  local folder=$1 want=$2 said
  shift 2
  said=$(LEAN_SYSROOT=$sysroot LD_LIBRARY_PATH=$sysroot/lib/lean DYLD_LIBRARY_PATH=$sysroot/lib/lean LEAN_PATH="$work/$folder:$kit/lib" "$kit/bin/breaks" "$@" 2>&1 || true)
  if [[ $said == *"$want"* && ( -n $want || -z $said ) ]]; then echo "right: $folder $*"; else echo "WRONG: $folder $*: has to say '$want' and says '$said'"; failed=1; fi
}
next='EmittedMod.«next(i64)»'
asked shipped $'i64\tInt.ofNat 6' --answer 5 EmittedMod EmittedMod.next
asked shipped $'i64\tInt.negSucc 6' --answer -8 EmittedMod "$next"
asked broken $'i64\tInt.ofNat 7' --answer 5 EmittedMod "$next"
asked shipped $'i64\tInt.ofNat 9' --answer 501 EmittedDaysMod EmittedDaysMod.days
asked shipped "takes 1 values, and the signature names 2" --answer "5 6" EmittedMod EmittedMod.next
asked shipped "is no i64" --answer 9223372036854775808 EmittedMod EmittedMod.next
asked shipped $'true\tends\t' --near 5 EmittedCrashes EmittedMod.next ends
for name in EmittedMod.next "$next"; do
  asked broken $'false\tends\t' --near 5 EmittedCrashes "$name" ends
done
# Says nothing of a function that the theorem does not run.
asked broken "" --near 5 EmittedCrashes LlvmSubset.St.empty nobody
[ $failed = 0 ] || exit 1
echo "what a signer's break shows: every answer is right"
