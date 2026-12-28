#!/usr/bin/env bash
# [PROVER-EMPTY] [PROVER-JOINT] Does each theorem of a compiled Lean proof module stay true for useless code?
#   LEAN_PATH=<compiled modules> scripts/crush.sh <proof module> <code module>[,<code module>...] [--seconds <n>]
# The judge is Nimblesite/osprey's proof-guard (Sampling.lean, Useless.lean, Breaks.lean), read at the one commit
# pinned in scripts/proof-guard.sha256 and checked against its SHA-256: no copy of it is kept here. It makes the
# useless copies, picks the inputs and computes each statement. src/lean/Crush.lean only adds what it does not do:
# the list of theorems (private ones too), and a second look at each theorem it cannot decide, where a statement
# still holding is a proof checked by Lean's kernel.
# Exit 0: no theorem is refused. Exit 1: one stays true for useless code or cannot be decided. Exit 2: no run.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
lean=$("$here/scripts/pinned-lean.sh")
case "$lean" in */*) PATH=$(dirname "$lean"):$PATH ;; esac
[ $# -ge 2 ] || { echo "usage: crush.sh <proof module> <code module>[,<code module>...] [--seconds <n>]" >&2; exit 2; }
proofs=$1
code=$2
shift 2

sha() { if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }
pins=$here/scripts/proof-guard.sha256
commit=$(sed -n 's/^# commit //p' "$pins")
guard=${MUTANTKIT_TOOL_CACHE:-$HOME/.cache/mutantkit}/osprey-proof-guard-$commit
mkdir -p "$guard"
grep -v '^#' "$pins" | while read -r want path; do
  file=$guard/$(basename "$path")
  [ -f "$file" ] || curl -fsSL -o "$file" "https://raw.githubusercontent.com/Nimblesite/osprey/$commit/$path"
  got=$(sha "$file")
  [ "$got" = "$want" ] || { rm -f "$file"; echo "$path SHA-256 is $got, expected $want" >&2; exit 1; }
done
for module in Sampling Useless; do
  [ -f "$guard/$module.olean" ] || (cd "$guard" && LEAN_PATH=$guard "$lean" -o "$module.olean" "$module.lean" > /dev/null)
done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
crush() { "$lean" --run "$here/src/lean/Crush.lean" "$proofs" "$code" "$@"; }
crush --list > "$work/theorems"
[ -s "$work/theorems" ] || { echo "$proofs has no theorem"; exit 1; }

# Osprey's judge: `together<TAB>mix<TAB>true|false|undecidable<TAB>theorem<TAB>statement` for each theorem.
tr '\n' '\0' < "$work/theorems" |
  LEAN_PATH=$guard:${LEAN_PATH:-} xargs -0 "$lean" --run "$guard/Breaks.lean" --mixes "$proofs" "${code//,/;}" \
    > "$work/mixes" 2> "$work/mixes.err" || { cat "$work/mixes.err" >&2; echo "osprey's proof-guard stopped" >&2; exit 2; }

: > "$work/open"
failed=0
while read -r theorem; do
  said=$(awk -F'\t' -v t="$theorem" '$1 == "together" && $4 == t' "$work/mixes")
  if printf '%s\n' "$said" | awk -F'\t' '$3 == "true" { found = 1 } END { exit !found }'; then
    echo "THEOREM $theorem"
    printf '%s\n' "$said" | awk -F'\t' '$3 == "true" { print "  LET THROUGH " $2 ": no input that osprey'"'"'s proof-guard tried makes the statement false" }'
    echo "VERDICT $theorem: STAYS TRUE FOR USELESS CODE"
    echo "Verdict: Bullshit Proof ($theorem)"
    failed=1
  elif [ -n "$said" ] && ! printf '%s\n' "$said" | awk -F'\t' '$3 != "false" { found = 1 } END { exit !found }'; then
    echo "THEOREM $theorem"
    printf '%s\n' "$said" | awk -F'\t' '{ print "  CAUGHT " $2 ", each by an input that makes the statement false" }'
    echo "VERDICT $theorem: NOTICES USELESS CODE"
  else
    printf '%s\n' "$theorem" >> "$work/open"
  fi
done < "$work/theorems"

# What osprey's judge cannot decide gets the second look. Nothing is assumed either way [PROVER-UNDECIDED].
if [ -s "$work/open" ]; then
  crush --theorems "$work/open" --useless-only "$@" > "$work/second" || true
  grep -v '^SMALL EDITS NOT MADE\|theorems: ' "$work/second" || true
  # A lemma that names no code is not refused here: whether real code refers to it is another check [PROVER-REAL].
  wanted=$(wc -l < "$work/open")
  [ "$(grep -c '^VERDICT ' "$work/second" || true)" -eq "$wanted" ] || { echo "the second look gave no verdict for some theorem" >&2; exit 2; }
  sed -n 's/^VERDICT \(.*\): STAYS TRUE FOR USELESS CODE$/Verdict: Bullshit Proof (\1)/p' "$work/second"
  ! grep -q '^VERDICT .*: \(STAYS TRUE FOR USELESS CODE\|UNDECIDED\)$' "$work/second" || failed=1
fi
echo "Lean only: no verdict here was replayed in Osprey's kernel [KERNEL-CLASHES]"
exit "$failed"
