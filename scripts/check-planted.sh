#!/usr/bin/env bash
# [PROVER-EMPTY] [PROVER-ASSUMPTIONS] [PROVER-REAL] [PROVER-UNDECIDED] scripts/crush.sh on the planted theorems of
# tests/crusher/planted: every fake is stamped by name for the reason its smell gives, every sound twin beside it is not, and
# the exit code says which happened. ⚠️ Every file there is TEST DATA full of fakes: none of it proves anything.
#   scripts/check-planted.sh [file name without .lean ...] [--table <file>] [--write]
# The code of <file>.lean is in the file itself, or in <file>Code.lean when a theorem there is about a copy of it.
# tests/crusher/corpus.tsv lists every fake that is stamped, its smell and what the kit said about it. The run fails when
# that list and what it stamped differ; `--write` writes the list again.
# A label above each theorem says what must happen:
#   -- EXPECT: BULLSHIT <smell>     stamped `Verdict: Bullshit Proof (<theorem>)`
#   -- EXPECT: NOT CAUGHT <smell>   a fake the kit still misses; once it is stamped, this label is wrong and the test fails
#   -- EXPECT: SOUND                not stamped, and `NOTICES USELESS CODE`
#   -- EXPECT: HELPER               not stamped: another theorem beside it catches each break it misses [PROVER-FAMILY]
#   -- EXPECT: UNDECIDED            not stamped, but the run fails: the kit cannot say, whatever a longer look would find
#   -- EXPECT: WEAK                 not stamped, but the run fails: a break it misses is caught by nobody
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
lean=$("$here/scripts/pinned-lean.sh")
folder=$here/tests/crusher/planted
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
table=$work/table
corpus=$here/tests/crusher/corpus.tsv
names=()
write=
while [ $# -gt 0 ]; do
  case "$1" in --table) table=$2; shift 2 ;; --write) write=yes; shift ;; *) names+=("$1"); shift ;; esac
done
if [ "${#names[@]}" = 0 ]; then
  for file in "$folder"/*.lean; do case "$file" in *Code.lean) ;; *) names+=("$(basename "$file" .lean)") ;; esac; done
fi

# What the output must say about a theorem of each smell, beside the stamp.
reason() {
  case "$1" in
    sorry) echo "^AUDIT $2: rests on .*sorryAx" ;;
    picked-inputs) echo "^PICKED $2: " ;;
    repeats-the-code) echo "^RESTATES $2: " ;;
    own-axiom) echo "^AUDIT $2: rests on " ;;
    assumes-too-much) echo "^EMPTY $2: \|^PICKED $2: \|^AUDIT $2: \|^VERDICT $2: STAYS TRUE FOR USELESS CODE$" ;;
    *) echo "^KIND $2: SAYS NOTHING$\|^AUDIT $2: " ;;
  esac
}

# What the output $2 says against the theorem $1, the plainest first.
evidence() {
  grep -m1 -E "^(AUDIT|RESTATES|EMPTY|PICKED) $1: " "$2" | sed -E 's/^[A-Z]+ [^ ]+: //' ||
    awk -v t="$1" '$1 == "THEOREM" { on = $2 == t } on && $1 == "LET" { sub(/^ *LET THROUGH /, "stays true for "); print; exit }' "$2"
}

# Prints `<right|WRONG><TAB><theorem><TAB><label><TAB><stamped|not stamped><TAB><verdict><TAB><evidence>` for each theorem of one file.
judge() {
  local module=$1 code=$1 out=$work/$1.out status=0 expected=0
  [ ! -f "$folder/$1Code.lean" ] || code=$1Code
  for part in "$code" "$module"; do
    cp "$folder/$part.lean" "$work/"
    (cd "$work" && LEAN_PATH=$work "$lean" -o "$part.olean" "$part.lean" > /dev/null)
  done
  (cd "$work" && LEAN_PATH=$work "$here/scripts/crush.sh" "$module" "$code" --seconds 20) > "$out" 2>&1 || status=$?
  awk -v m="$module" '/^-- EXPECT: / { label = substr($0, 12) }
    /^(private )?theorem / { name = $1 == "private" ? $3 : $2; sub(/[:({].*/, "", name); print m "." name "\t" label; label = "NO LABEL" }' \
    "$work/$module.lean" > "$work/$module.labels"
  while IFS=$'\t' read -r theorem label; do
    local said kind stamped="not stamped" right=WRONG
    kind=$(sed -n "s/^KIND $theorem: //p" "$out")
    said=$(sed -n "s/^VERDICT $theorem: //p" "$out")
    ! grep -qxF "Verdict: Bullshit Proof ($theorem)" "$out" || stamped=stamped
    case "$label" in
      "BULLSHIT "*) [ "$stamped" != stamped ] || ! grep -q "$(reason "${label#BULLSHIT }" "$theorem")" "$out" || right=right; expected=1 ;;
      "NOT CAUGHT "*) [ "$stamped" = stamped ] || right=right ;;
      SOUND) [ "$stamped" = stamped ] || [ "$said" != "NOTICES USELESS CODE" ] || right=right ;;
      UNDECIDED) [ "$stamped" = stamped ] || [ "$said" = "NOTICES USELESS CODE" ] || right=right; expected=1 ;;
      HELPER | WEAK) [ "$stamped" = stamped ] || [ "$kind" != "$label" ] || right=right; expected=1 ;;
    esac
    [ "$said" != UNDECIDED ] || expected=1
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$right" "$theorem" "$label" "$stamped" "${said:-NO VERDICT}${kind:+, $kind}" "$(evidence "$theorem" "$out")"
  done < "$work/$module.labels"
  [ "$status" = "$expected" ] || printf 'WRONG\t%s\texit code %s\texited %s\t%s\n' "$module" "$expected" "$status" "$(tail -1 "$out")"
}
export -f judge reason evidence
export here lean folder work
printf '%s\0' "${names[@]}" | xargs -0 -P "${JOBS:-$(getconf _NPROCESSORS_ONLN)}" -I{} bash -euc 'judge {} > "$work/{}.rows"'
cat "$work"/*.rows > "$table"
[ "$table" = "$work/table" ] || cp "$work"/*.out "$(dirname "$table")/"
awk -F'\t' '$1 == "right" && $4 == "stamped" { sub(/^BULLSHIT /, "", $3); print $2 "\t" $3 "\t" $6 }' "$table" | sort > "$work/fresh"
[ -z "$write" ] || { grep '^#' "$corpus"; cat "$work/fresh"; } > "$work/corpus"
[ -z "$write" ] || cp "$work/corpus" "$corpus"
for name in "${names[@]}"; do grep "^$name\." "$corpus" || true; done | sort > "$work/listed"
if ! diff <(cut -f1,2 "$work/listed") <(cut -f1,2 "$work/fresh") > "$work/differ"; then
  sed 's/^/tests\/crusher\/corpus.tsv differs from what was stamped: /' "$work/differ"
  printf 'WRONG\tcorpus.tsv\tlisted\tnot the same\t\n' >> "$table"
fi
awk -F'\t' '{ n[$3 " => " $4]++ } $1 == "WRONG" { wrong++; print } END { for (k in n) print n[k] "\t" k; print NR " rows, " wrong + 0 " wrong"; exit wrong > 0 }' "$table"
