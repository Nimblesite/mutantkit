#!/usr/bin/env bash
# [PROVER-SOURCE] [PROVER-HOLES] [PROVER-GIVEN] scripts/crush.sh refuses every kind of fake that Osprey's score tool refused before MutantKit
# took its place, and passes the honest theorems beside them. ⚠️ tests/crusher/fakes is TEST DATA full of fakes and of attacks on the
# check: none of it proves anything. What an attack runs writes to the file that $PLANTED names, or puts another module in the place of
# its own.
#   scripts/check-fakes.sh [proof module ...]
# MUTANTKIT_CRUSH names the crush.sh of a built kit to try in place of this repository's, and KEEP a folder for what it said.
# tests/crusher/fakes.tsv says what must happen to each. With FIRST=yes one reason to refuse a fake is enough, whichever it is (crush.sh --first).
# SHARE=i/n keeps the i-th of every n proof modules in the table, counting from 0, so n machines share the work: together they judge all.
set -euo pipefail
[ -z "${SHARE:-}" ] || { [[ $SHARE =~ ^([0-9]+)/([1-9][0-9]*)$ ]] && [ "${BASH_REMATCH[1]}" -lt "${BASH_REMATCH[2]}" ]; } ||
  { echo "SHARE=$SHARE is not i/n with i below n" >&2; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)
lean=$("$here/scripts/pinned-lean.sh")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
table=$work/table
grep -v '^#' "$here/tests/crusher/fakes.tsv" > "$table"
cp -R "$here"/tests/crusher/fakes/* "$work/"
# In the repository the programs are built once, before several runs of them start.
crush=${MUTANTKIT_CRUSH:-$here/scripts/crush.sh}
kit=${MUTANTKIT_CRUSHER:-${MUTANTKIT_TOOL_CACHE:-$HOME/.cache/mutantkit}/crusher}
if [ -n "${MUTANTKIT_CRUSH:-}" ]; then kit=${crush%/*}; else "$here/scripts/build-crusher.sh" "$kit"; fi
cd "$work"
sysroot=$("$lean" --print-prefix)
export LEAN_PATH=$work HONEST=$work LEAN_SYSROOT=$sysroot LD_LIBRARY_PATH=$sysroot/lib/lean DYLD_LIBRARY_PATH=$sysroot/lib/lean lean crush kit work table
[ $# = 0 ] || printf '%s\n' "$@" | awk -F'\t' 'NR == FNR { wanted[$1] = 1; next } wanted[$1]' - "$table" > "$table.some"
[ $# = 0 ] || mv "$table.some" "$table"
if [ -n "${SHARE:-}" ]; then
  awk -F'\t' -v i="${SHARE%/*}" -v n="${SHARE#*/}" '!($1 in at) { at[$1] = k++ % n } at[$1] == i' "$table" > "$table.some"
  mv "$table.some" "$table"
fi

# compiled MODULE...: compiles a file and before it those that it imports. Lean takes no word of `wrong`, and that is no fault here.
compiled() {
  local file
  for file in "$@"; do
    file=${file//.//}
    [ -f "$file.lean" ] && [ ! -e "$file.olean" ] || continue
    # shellcheck disable=SC2046 # one word for each import
    compiled $(sed -n 's/^import //p' "$file.lean")
    "$lean" -o "$file.olean" "$file.lean" > "$file.log" 2>&1 || true
  done
}
# judge MODULE CODE LIBRARY: `right` or `WRONG` for each row of the table.
judge() {
  local out="$1.${3//\//.}.out" how=--verdicts status=0 library=() codes=() i said theorem want why
  [ "$3" = - ] || library=(--library "$3")
  IFS=, read -ra codes <<< "$2"
  for i in "${!codes[@]}"; do codes[i]="${codes[i]}=${codes[i]}.lean"; done
  rm -f "ran.$1"
  [ -z "${FIRST:-}" ] || how=--first
  PLANTED=$work/ran.$1 "$crush" "$1" "$(IFS=,; echo "${codes[*]}")" --source "$1.lean" --seconds 20 "$how" ${library[@]+"${library[@]}"} > "$out" 2>&1 || status=$?
  [ ! -e "ran.$1" ] || printf 'WRONG\t%s\tthe check ran what is planted in it\n' "$1"
  while IFS=$'\t' read -r theorem want why; do
    case "$theorem" in
      SOURCE) said=$(sed -n "s/^SOURCE"$'\t'"$1"$'\t'"//p" "$out") ;;
      STATED) said=$(DYLD_LIBRARY_PATH=$LEAN_SYSROOT/lib/lean "$kit/bin/stated" "$1.lean" "$1" "$1.olean" 2>&1 || true) ;;
      MODULE) said=$(grep -F -- "$why" "$out" || true) ;;
      *) said=$(awk -F'\t' -v t="$theorem" '$1 == "PROOF" && $2 == t { print $5 }' "$out") ;;
    esac
    if [ "$want" = pass ] && [ "$said" = "${why:-pass}" ]; then printf 'right\t%s\t%s\tpass\n' "$1" "$theorem"
    elif [ "$want" = refused ] && [ "$status" = 1 ] && [ -n "$said" ] && [[ $said == *"$why"* || ( -n ${FIRST:-} && $said != pass && $said != lemma* ) ]]; then printf 'right\t%s\t%s\trefused\n' "$1" "$theorem"
    else printf 'WRONG\t%s\t%s\thas to be %s%s, exited %s and said: %s\n' "$1" "$theorem" "$want" "${why:+ with \"$why\"}" "$status" "${said:-$(tail -1 "$out")}"; fi
  done < <(awk -F'\t' -v m="$1" -v l="$3" '$1 == m && $3 == l { print $4 "\t" $5 "\t" $6 }' "$table")
}
export -f judge compiled
# What others import comes first, one after the other. Nothing else waits for a proof module, so those are compiled at once.
cores=${JOBS:-$(getconf _NPROCESSORS_ONLN)}
cut -f1 "$table" | sort -u > modules
{ cut -f2,3 "$table" | tr '\t' '\n' | tr ',' '\n' | sed 's/=.*//'; sed 's/$/.lean/' modules | tr '\n' '\0' | xargs -0 sh -c 'for one; do [ ! -f "$one" ] || sed -n "s/^import //p" "$one"; done' sh; } | tr ' ' '\n' | sort -u |
  while read -r module; do compiled "$module"; done
tr '\n' '\0' < modules | xargs -0 -n 1 -P "$cores" bash -euc 'compiled "$@"' compiled
cut -f1-3 "$table" | sort -u | tr '\t\n' '\0\0' | xargs -0 -n 3 -P "$cores" bash -euc 'judge "$@" > "$1.${3//\//.}.rows"' judge
cat ./*.rows | sort > rows
[ -z "${KEEP:-}" ] || cp ./*.out rows "$KEEP/"
grep '^WRONG' rows || true
awk -F'\t' '{ n[$1 " " $4]++ } $1 == "WRONG" { wrong++ } END { printf "%d planted refused, %d honest passed, %d wrong\n", n["right refused"], n["right pass"], wrong; exit wrong > 0 || NR == 0 }' rows
