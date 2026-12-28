#!/usr/bin/env bash
# [PROVER-EMPTY] [PROVER-ASSUMPTIONS] [PROVER-REAL] [PROVER-UNDECIDED] scripts/crush.sh on the planted theorems of
# tests/crusher/planted: every fake is stamped by name for the reason its smell gives, every sound twin beside it is not, and
# the exit code says which happened. ⚠️ Every file there is TEST DATA full of fakes: none of it proves anything.
#   scripts/check-planted.sh [file name without .lean ...] [--table <file>]
# A label above each theorem says what must happen:
#   -- EXPECT: BULLSHIT <smell>     stamped `Verdict: Bullshit Proof (<theorem>)`
#   -- EXPECT: NOT CAUGHT <smell>   a fake the kit still misses; once it is stamped, this label is wrong and the test fails
#   -- EXPECT: SOUND                not stamped, and `NOTICES USELESS CODE`
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
lean=$("$here/scripts/pinned-lean.sh")
folder=$here/tests/crusher/planted
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
table=$work/table
names=()
while [ $# -gt 0 ]; do
  case "$1" in --table) table=$2; shift 2 ;; *) names+=("$1"); shift ;; esac
done
[ "${#names[@]}" -gt 0 ] || while read -r file; do names+=("$(basename "$file" .lean)"); done < <(ls "$folder"/*.lean)

# What the output must say about a theorem of each smell, beside the stamp.
reason() {
  case "$1" in
    sorry) echo "^AUDIT $2: rests on .*sorryAx" ;;
    own-axiom) echo "^AUDIT $2: rests on " ;;
    assumes-too-much) echo "^EMPTY $2: \|^AUDIT $2: \|^VERDICT $2: STAYS TRUE FOR USELESS CODE$" ;;
    *) echo "^VERDICT $2: STAYS TRUE FOR USELESS CODE$\|^AUDIT $2: " ;;
  esac
}

# Prints `<right|WRONG><TAB><theorem><TAB><label><TAB><stamped|not stamped><TAB><verdict>` for each theorem of one file.
judge() {
  local module=$1 out=$work/$1.out status=0 expected=0
  cp "$folder/$module.lean" "$work/"
  (cd "$work" && "$lean" -o "$module.olean" "$module.lean" > /dev/null)
  (cd "$work" && LEAN_PATH=$work "$here/scripts/crush.sh" "$module" "$module" --seconds 20) > "$out" 2>&1 || status=$?
  awk -v m="$module" '/^-- EXPECT: / { label = substr($0, 12) }
    /^(private )?theorem / { name = $1 == "private" ? $3 : $2; sub(/[:({].*/, "", name); print m "." name "\t" label; label = "NO LABEL" }' \
    "$work/$module.lean" > "$work/$module.labels"
  while IFS=$'\t' read -r theorem label; do
    local said stamped="not stamped" right=WRONG
    said=$(sed -n "s/^VERDICT $theorem: //p" "$out")
    ! grep -qxF "Verdict: Bullshit Proof ($theorem)" "$out" || stamped=stamped
    case "$label" in
      "BULLSHIT "*) [ "$stamped" != stamped ] || ! grep -q "$(reason "${label#BULLSHIT }" "$theorem")" "$out" || right=right; expected=1 ;;
      "NOT CAUGHT "*) [ "$stamped" = stamped ] || right=right ;;
      SOUND) [ "$stamped" = stamped ] || [ "$said" != "NOTICES USELESS CODE" ] || right=right ;;
    esac
    [ "$said" != UNDECIDED ] || expected=1
    printf '%s\t%s\t%s\t%s\t%s\n' "$right" "$theorem" "$label" "$stamped" "${said:-NO VERDICT}"
  done < "$work/$module.labels"
  [ "$status" = "$expected" ] || printf 'WRONG\t%s\texit code %s\texited %s\t%s\n' "$module" "$expected" "$status" "$(tail -1 "$out")"
}
export -f judge reason
export here lean folder work
printf '%s\0' "${names[@]}" | xargs -0 -P "${JOBS:-3}" -I{} bash -euc 'judge {} > "$work/{}.rows"'
cat "$work"/*.rows > "$table"
[ "$table" = "$work/table" ] || cp "$work"/*.out "$(dirname "$table")/"
awk -F'\t' '{ n[$3 " => " $4]++ } $1 == "WRONG" { wrong++; print } END { for (k in n) print n[k] "\t" k; print NR " rows, " wrong + 0 " wrong"; exit wrong > 0 }' "$table"
