#!/usr/bin/env bash
# [PROVER-EMPTY] [PROVER-JOINT] Does each theorem of a compiled Lean proof module stay true for useless code?
#   LEAN_PATH=<compiled modules> scripts/crush.sh <proof module> <code module>[,<code module>...] [--seconds <n>]
# The judge is Nimblesite/osprey's proof-guard (Sampling.lean, Useless.lean, Breaks.lean, Audit.lean), read at the one commit
# pinned in scripts/proof-guard.sha256 and checked against its SHA-256: no copy of it is kept here. It makes the
# useless copies, picks the inputs and computes each statement, and its audit says what each proof rests on (`sorry`,
# an axiom of its own) and whether its statement is about the code at all. src/lean only adds what it does not do:
# Crush.lean lists the theorems (private ones too) and takes a second look at each one it cannot decide, where a statement
# still holding is a proof checked by Lean's kernel; Apart.lean asks whether a copy that skips a branch is wrong code at
# all, so that no theorem is refused for accepting its own code [PROVER-EQUIVALENT].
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

# A proof can nest deeper than the stack a thread starts with, and Lean stops there.
stack=1000000
ulimit -s "$stack" 2> /dev/null || ulimit -s "$(ulimit -Hs)" 2> /dev/null || true
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
(cd "$here/src/lean" && LEAN_PATH=$guard "$lean" -o "$work/Inputs.olean" Inputs.lean)
export LEAN_PATH=$work:$guard:${LEAN_PATH:-}
seconds=60
[ "${1:-}" != --seconds ] || seconds=$2
crush() { "$lean" --tstack="$stack" --run "$here/src/lean/Crush.lean" "$proofs" "$code" "$@"; }
crush --list > "$work/theorems"
[ -s "$work/theorems" ] || { echo "$proofs has no theorem"; exit 1; }

# Osprey's judge: `together<TAB>mix<TAB>true|false|undecidable<TAB>theorem<TAB>statement` for each theorem. When one theorem
# stops it, each is asked about alone, and the one that stops it gets the second look.
breaks() { xargs -0 "$lean" --tstack="$stack" --run "$guard/Breaks.lean" --mixes "$proofs" "${code//,/;}"; }
if ! tr '\n' '\0' < "$work/theorems" | breaks > "$work/mixes" 2> "$work/mixes.err"; then
  : > "$work/mixes"
  while read -r theorem; do
    printf '%s\0' "$theorem" | breaks > "$work/one" 2> "$work/mixes.err" && cat "$work/one" >> "$work/mixes" ||
      echo "osprey's proof-guard stopped on $theorem: $(grep -v '^ *$' "$work/mixes.err" | tail -1)"
  done < "$work/theorems"
fi
awk -F'\t' '$1 == "together" && $3 == "true" && $2 ~ /one side of its branches/ { print $4 "\t" $2 }' "$work/mixes" |
  "$lean" --tstack="$stack" --run "$here/src/lean/Apart.lean" "$proofs" "${code//,/;}" "$seconds" > "$work/apart"

: > "$work/open"
: > "$work/stamped"
failed=0
while read -r theorem; do
  # `true<TAB>mix`, `false<TAB>mix` or `undecidable<TAB>mix`, where a copy that is the same code counts for nothing.
  awk -F'\t' -v t="$theorem" 'NR == FNR { if ($3 == t) kind[$4] = $1 "\t" $2; next }
    $1 == "together" && $4 == t { split(kind[$2], k, "\t"); print ($3 == "true" && k[1] ? k[1] : $3) "\t" $2 "\t" k[2] }' \
    "$work/apart" "$work/mixes" > "$work/said"
  if grep -q '^\(true\|WRONG\)'$'\t' "$work/said"; then
    echo "THEOREM $theorem"
    awk -F'\t' '$1 == "true" || $1 == "WRONG" { print "  LET THROUGH " $2 ": no input that osprey'"'"'s proof-guard tried makes the statement false" ($1 == "WRONG" ? ", and it is wrong code: " $3 : "") }' "$work/said"
    echo "VERDICT $theorem: STAYS TRUE FOR USELESS CODE"
    echo "$theorem" >> "$work/stamped"
    failed=1
  elif [ -s "$work/said" ] && ! grep -qv '^false'$'\t' "$work/said"; then
    echo "THEOREM $theorem"
    awk -F'\t' '{ print "  CAUGHT " $2 ", each by an input that makes the statement false" }' "$work/said"
    echo "VERDICT $theorem: NOTICES USELESS CODE"
  elif grep -q '^UNDECIDED'$'\t' "$work/said" || [ "$(grep -c '^SAME'$'\t' "$work/said")" -ge 3 ]; then
    # Osprey's judge stops at three copies: past that, some were never tried.
    echo "THEOREM $theorem"
    awk -F'\t' '{ print "  " $1 " " $2 ": " $3 }' "$work/said"
    echo "VERDICT $theorem: UNDECIDED"
    failed=1
  else
    awk -F'\t' '$1 == "SAME" { print "  SAME CODE " $2 ": proved by " $3 }' "$work/said"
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
  sed -n 's/^VERDICT \(.*\): STAYS TRUE FOR USELESS CODE$/\1/p' "$work/second" >> "$work/stamped"
  ! grep -q '^VERDICT .*: \(STAYS TRUE FOR USELESS CODE\|UNDECIDED\)$' "$work/second" || failed=1
fi
# Osprey's audit: what each theorem rests on, and whether it says anything about the code [PROVER-REAL].
"$lean" --tstack="$stack" --run "$guard/Audit.lean" "proves:$proofs:${code}" > "$work/audit" 2>&1 || grep -q '^proof-guard: ' "$work/audit" ||
  { tail -3 "$work/audit" >&2; echo "osprey's audit did not run" >&2; exit 2; }
while read -r theorem; do
  grep -F -- ": $theorem " "$work/audit" | sed "s/^.*: $theorem //" | sort -u > "$work/faults" || true
  [ -s "$work/faults" ] || continue
  sed "s/^/AUDIT $theorem: /" "$work/faults"
  echo "$theorem" >> "$work/stamped"
  failed=1
done < "$work/theorems"
# Assumptions that no input ever meets make any statement true [PROVER-ASSUMPTIONS].
crush --assumptions "$@" > "$work/empty" || [ -s "$work/empty" ] || { echo "the check of assumptions did not run" >&2; exit 2; }
if grep '^EMPTY ' "$work/empty"; then
  sed -n 's/^EMPTY \(.*\): no input ever meets.*/\1/p' "$work/empty" >> "$work/stamped"
  failed=1
fi
sort -u "$work/stamped" | sed 's/^\(.*\)$/Verdict: Bullshit Proof (\1)/'
echo "Lean only: no verdict here was replayed in Osprey's kernel [KERNEL-CLASHES]"
exit "$failed"
