#!/usr/bin/env bash
# [PROVER-EMPTY] [PROVER-JOINT] MutantKit's Lean check (scripts/crush.sh) on real proofs: the theorems
# Nimblesite/osprey withdrew for staying true for useless code must be refused by name, the sound ones beside them
# must pass, and a statement that says nothing, planted here and nowhere else, must be refused.
# With names of proof modules it checks those alone, so that CI runs them side by side; `planted` is the last part.
# The osprey files are read at one pinned commit, each checked against its SHA-256; nothing of them is kept here.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
lean=$("$here/scripts/pinned-lean.sh")
commit=99742d3a229a87d6fee3955615019b1059bde2f3
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cache=${MUTANTKIT_TOOL_CACHE:-$HOME/.cache/mutantkit}/osprey-proofs-$commit
mkdir -p "$cache"

sha() { if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }

while read -r want path; do
  file=$cache/$(basename "$path")
  [ -f "$file" ] || curl -fsSL -o "$file" "https://raw.githubusercontent.com/Nimblesite/osprey/$commit/$path"
  got=$(sha "$file")
  [ "$got" = "$want" ] || { rm -f "$file"; echo "$path SHA-256 is $got, expected $want" >&2; exit 1; }
  cp "$file" "$work/"
done < "$here/tests/crusher/osprey-files.sha256"

build() { for module in "$@"; do (cd "$work" && LEAN_PATH=$work "$lean" -o "$module.olean" "$module.lean" > /dev/null); done; }
crush() { (cd "$work" && LEAN_PATH=$work "$here/scripts/crush.sh" "$@"); }

build sorted_map arc_count deadline_rules gpu_fault_rules type_rules positivity Int64Facts TypeFacts PositivityFacts \
  ArcCountProofs DeadlineRulesProofs GpuFaultRulesProofs TypeRulesProofs PositivityProofs

failed=0
caught=0
missed=0
table=$(grep -v '^#' "$here/tests/crusher/verdicts.tsv")
all=$(printf '%s\n' "$table" | cut -f1 | sort -u)
if [ $# = 0 ]; then
  while read -r proofs; do set -- "$@" "$proofs"; done <<< "$all"
  set -- "$@" planted
fi
for proofs in "$@"; do
  [ "$proofs" != planted ] || continue
  grep -qx "$proofs" <<< "$all" || { echo "verdicts.tsv has no $proofs" >&2; exit 2; }
  code=$(printf '%s\n' "$table" | awk -F'\t' -v m="$proofs" '$1 == m { print $2; exit }')
  if crush "$proofs" "$code" --seconds 20 > "$work/$proofs.out" 2>&1; then status=0; else status=$?; fi
  while IFS=$'\t' read -r _ _ theorem source want; do
    said=$(grep "^VERDICT $theorem: " "$work/$proofs.out" | sed "s/^VERDICT $theorem: //" || true)
    case "$want" in "NOT CAUGHT: "*) missed=$((missed + 1)); expect=${want#NOT CAUGHT: } ;; *) expect=$want ;; esac
    [ "$source" != withdrawn ] || [ "$want" != "$expect" ] || caught=$((caught + 1))
    if [ "$said" = "$expect" ]; then
      echo "$want: $theorem ($source)"
    else
      echo "WRONG: $theorem ($source) is '$said', expected '$expect'"
      failed=1
    fi
  done < <(printf '%s\n' "$table" | awk -F'\t' -v m="$proofs" '$1 == m')
  refused=$(grep -c '^VERDICT .*: \(STAYS TRUE FOR USELESS CODE\|UNDECIDED\)$' "$work/$proofs.out" || true)
  { [ "$refused" -gt 0 ] && [ "$status" = 1 ]; } || { [ "$refused" = 0 ] && [ "$status" = 0 ]; } ||
    { echo "WRONG: $proofs refused $refused theorems and exited $status"; failed=1; }
done
echo "withdrawn proofs refused by name: $caught of $((caught + missed)); NOT CAUGHT: $missed"
case " $* " in *" planted "*) ;; *) exit "$failed" ;; esac

echo "⚠️  PLANTED FAKE, MADE HERE AND DELETED: says_nothing below is x = x. It is not a proof of anything."
cat > "$work/planted.lean" << 'LEAN'
def planted (x : Nat) : Nat := x + 1
theorem says_nothing (x : Nat) : planted x = planted x := rfl
theorem says_what_it_answers (x : Nat) : planted x = x + 1 := rfl
LEAN
build planted
if crush planted planted > "$work/planted.out" 2>&1; then status=0; else status=$?; fi
grep -q '^VERDICT says_nothing: STAYS TRUE FOR USELESS CODE$' "$work/planted.out" || { echo "WRONG: x = x was not refused"; failed=1; }
grep -q '^VERDICT says_what_it_answers: NOTICES USELESS CODE$' "$work/planted.out" || { echo "WRONG: a sound theorem beside x = x was refused"; failed=1; }
[ "$status" = 1 ] || { echo "WRONG: the run with x = x exited $status"; failed=1; }
sed -i.bak '/says_nothing/d' "$work/planted.lean"
build planted
if crush planted planted > "$work/sound.out" 2>&1; then status=0; else status=$?; fi
[ "$status" = 0 ] || { echo "WRONG: the same command on the sound theorem alone exited $status"; cat "$work/sound.out"; failed=1; }

exit "$failed"
