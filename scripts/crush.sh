#!/usr/bin/env bash
# [PROVER-EMPTY] [PROVER-JOINT] Is each theorem of a compiled Lean proof module real, or does it stay true for useless code?
#   scripts/crush.sh <proof module> <code module>=<file.lean>[,...] --source <file.lean> [option...]
#     --source <file.lean>       the source of the proof module. Each source is compiled again here [PROVER-REBUILT]. Without it, what
#                                LEAN_PATH holds is judged as it is, and a pass says nothing about any source [PROVER-SOURCE]
#     --library <module>=<file.lean>[,...]     modules of lemmas that the proofs may stand on
#     --unfit <module>[,...]     modules that no proof may stand on
#     --answers <folder>         keeps what the audit found out about each theorem, in <proof module>.answer, and the
#                                modules as their sources say, <proof module>.clean
#     --root <folder>            where the shipped files are that the comments of theorems name; here when it is not said [PROVER-GIVEN]
#     --seconds <n>              how long one question may take
#     --jobs <n>                 how many programs may run at once, each with 1.5 GB of memory; one for each core when it is not said
#     --events <file.jsonl>      also writes [REPORT-EVENTS] JSONL so `mutantkit report` can score and render proof breaks
#     --verdicts                 the last lines only need a verdict: nobody asks who catches what a refused theorem misses
# src/lean holds the judge. Compiles.lean and Stated.lean read the source. Breaks.lean makes the useless copies, picks the inputs and
# computes each statement. Holes.lean asks for which inputs a theorem says nothing. Audit.lean says what each proof rests on
# (`sorry`, an axiom of its own) and whether its statement is about the code at all. Crush.lean lists the theorems (private ones
# too) and takes a second look at each one that Breaks.lean cannot decide, where a statement still holding is a proof checked by
# Lean's kernel; Apart.lean asks whether a copy that skips a branch is wrong code at all, so that no theorem is refused for
# accepting its own code [PROVER-EQUIVALENT]; Beside.lean asks who catches what a theorem misses [PROVER-FAMILY].
# The last lines say for every theorem, `PROOF<TAB>theorem<TAB>breaks made<TAB>breaks caught<TAB>pass, or why it fails<TAB>small changes caught`. A source
# that is refused gets the one line `SOURCE<TAB>proof module<TAB>why`, and nothing in it is a proof.
# Exit 0: no theorem is refused. Exit 1: one is. Exit 2: no run, which says nothing about any proof.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
usage() { echo "usage: crush.sh <proof module> <code module>=<file>[,...] --source <file> [--library <module>=<file>[,...]] [--unfit <module>[,...]] [--answers <folder>] [--root <folder>] [--seconds <n>] [--jobs <n>] [--events <file>] [--verdicts]" >&2; exit 2; }
[ $# -ge 2 ] || usage
proofs=$1 code=$2 raw_code=$2 source="" library="" unfit="" answers="" events="" seconds=60 family=yes jobs="" root=. start_ms=0
shift 2
while [ $# -gt 0 ]; do
  if [ "$1" = --verdicts ]; then family="" && shift && continue; fi
  [ $# -ge 2 ] || usage
  case "$1" in
    --source) source=$2 ;;
    --library) library=$2 ;;
    --unfit) unfit=$2 ;;
    --answers) answers=$2 ;;
    --root) root=$2 ;;
    --seconds) seconds=$2 ;;
    --jobs) jobs=$2 ;;
    --events) events=$2 ;;
    *) usage ;;
  esac
  shift 2
done
[ -z "$events" ] || start_ms=$(python3 -c 'import time; print(int(time.monotonic() * 1000))')
# In a release the programs lie beside this script. In the repository they are built from their sources first.
kit=$here
if [ -x "$here/build-crusher.sh" ]; then
  kit=${MUTANTKIT_CRUSHER:-${MUTANTKIT_TOOL_CACHE:-$HOME/.cache/mutantkit}/crusher}
  "$here/build-crusher.sh" "$kit"
  lean=$("$here/pinned-lean.sh")
  case "$lean" in */*) PATH=$(dirname "$lean"):$PATH ;; esac
fi
jobs=${jobs:-$(getconf _NPROCESSORS_ONLN)}
sysroot=$(lean --print-prefix)
[ "$(lean --version | sed -E 's/.*version ([0-9.]+).*/\1/')" = "$(cat "$kit/lib/LEAN_VERSION")" ] ||
  { echo "this build of MutantKit needs Lean $(cat "$kit/lib/LEAN_VERSION") on PATH, not $(lean --version)" >&2; exit 2; }
export LEAN_SYSROOT=$sysroot
export LD_LIBRARY_PATH=$sysroot/lib/lean${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH} DYLD_LIBRARY_PATH=$sysroot/lib/lean
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export LEAN_PATH=$kit/lib:${LEAN_PATH:-}
# A statement about compiled code nests deeper than the stack that a thread starts with.
ulimit -s 512000 2> /dev/null || ulimit -s "$(ulimit -Hs)" 2> /dev/null || true
crush() { "$kit/bin/crush" "$proofs" "$code" "$@"; }

write_events() {
  [ -n "$events" ] || return 0
  local end_ms wall_ms
  end_ms=$(python3 -c 'import time; print(int(time.monotonic() * 1000))')
  wall_ms=$((end_ms - start_ms))
  [ "$wall_ms" -ge 0 ] || wall_ms=0
  python3 "$here/crush-events.py" "$work" "$events" "$root" "$raw_code" "$source" "$wall_ms" "${1:-}"
}

# [PROVER-SOURCE] What people read is the source, so that is what is judged. A file that runs code of its own while Lean compiles it
# can put any other module in the place of its own: it is refused before anything reads that module. Then a process of its own reads
# the statements off the source, without running a proof, and the module has to say the same.
# judged QUESTION WORDS...: ends the run when the answer is no.
judged() {
  local status=0 reason
  "$kit/bin/$1" "${@:2}" > "$work/source" 2>&1 || status=$?
  [ "$status" != 0 ] || return 0
  [ "$status" = 1 ] && [ -s "$work/source" ] || { tail -3 "$work/source" >&2; echo "nothing could read $source" >&2; exit 2; }
  reason=$(sed 's/^crush: //' "$work/source" | head -1)
  printf 'SOURCE\t%s\t%s\n' "$proofs" "$reason"
  echo "Verdict: Bullshit Proof ($proofs)"
  write_events "$reason"
  exit 1
}
IFS=, read -ra lemmas <<< "$library"
IFS=, read -ra shipped <<< "$code"
library=$(IFS=,; echo "${lemmas[*]%%=*}")
code=$(IFS=,; echo "${shipped[*]%%=*}")
# [PROVER-REBUILT] A lemma file can run code while Lean compiles it, and put other code in the place of what ships. So nothing that
# somebody else compiled is judged: this compiles each source again, behind walls, and what LEAN_PATH held is not looked at.
# rebuilt MODULE=FILE...: makes `$work/on` out of the results.
rebuilt() {
  local status=0 module file reason
  "$here/rebuild.sh" "${MUTANTKIT_REBUILT:-$work/rebuilt}" "$jobs" "$@" > "$work/built" 2> "$work/built.err" || status=$?
  if [ "$status" = 1 ]; then
    reason=$(paste -sd' ' "$work/built.err" | cut -c1-400)
    printf 'SOURCE\t%s\t%s\n' "$proofs" "$reason"
    echo "Verdict: Bullshit Proof ($proofs)"
    write_events "$reason"
    exit 1
  fi
  [ "$status" = 0 ] || { cat "$work/built.err" >&2; exit 2; }
  while IFS=$'\t' read -r module file; do
    mkdir -p "$(dirname "$work/on/${module//.//}")"
    ln -sf "$file" "$work/on/${module//.//}.olean"
  done < "$work/built"
}
# read_ SOURCE MODULE: reads a source with what the sources before it say, `$work/clean`, in which no tactic of a proof file ran.
read_() {
  local at=${2//.//}
  mkdir -p "$(dirname "$work/clean/$at")"
  LEAN_PATH=$kit/lib:$work/clean judged stated --clean "$work/clean/$at.olean" "$1" "$2" "$work/on/$at.olean" "${known[@]}"
}
if [ -n "$source" ]; then
  for one in "${shipped[@]}" ${lemmas[@]+"${lemmas[@]}"}; do
    [ "$one" != "${one#*=}" ] || { echo "nobody showed the source of $one, so there is no verdict: write $one=<file.lean>" >&2; exit 2; }
  done
  export LEAN_PATH=$kit/lib:$work/on
  rebuilt "${shipped[@]}" ${lemmas[@]+"${lemmas[@]}"}
  known=("${shipped[@]%%=*}" ${lemmas[@]+"${lemmas[@]%%=*}"})
  # Each one before anything loads it.
  while IFS=$'\t' read -r module _; do
    for one in "${shipped[@]}" ${lemmas[@]+"${lemmas[@]}"}; do
      [ "${one%%=*}" = "$module" ] || continue
      judged compiles --library "${one#*=}"
      read_ "${one#*=}" "$module"
    done
  done < "$work/built"
  judged compiles "$source"
  rebuilt "${shipped[@]}" ${lemmas[@]+"${lemmas[@]}"} "$proofs=$source"
  read_ "$source" "$proofs"
  # [PROVER-CLEAN] Nothing that a proof file did while Lean compiled it is in the modules that its source was read into: no other `+`, no
  # other compiled body. So every question is asked of those. Only the check of the proofs themselves needs what was compiled.
  export LEAN_PATH=$kit/lib:$work/clean
fi
compiled_path=$kit/lib:$work/on
[ -n "$source" ] || compiled_path=$LEAN_PATH
crush --list > "$work/theorems"
[ -s "$work/theorems" ] || { echo "$proofs has no theorem"; exit 1; }
# [PROVER-CHOICE] A theorem that only says that another one leaves the code no choice is a step of that one. Nobody judges it by itself:
# its statement is compared with the one that is wanted, and what it rests on is checked with all the others.
"$kit/bin/unique" steps "$proofs" "${code//,/;}" "$library" "$work/theorems" "$seconds" > "$work/steps" || { echo "nobody knows which theorems are steps of others" >&2; exit 2; }
cut -f1 "$work/steps" | sort -u > "$work/step"
grep -vxFf "$work/step" "$work/theorems" > "$work/judged" || true
mv "$work/judged" "$work/theorems"
[ -s "$work/theorems" ] || { echo "$proofs has no theorem"; exit 1; }

# Why each refused theorem is refused.
: > "$work/refused"
refuse() { printf '%s\t%s\n' "$1" "$2" >> "$work/refused"; failed=1; }
failed=0

# Osprey's judge: `together<TAB>mix<TAB>true|false|undecidable<TAB>theorem<TAB>statement` for each theorem, and on the side what
# it counted: `breaks<TAB>theorem<TAB>made<TAB>caught`. A theorem that stops it gets the second look, and the judge goes on with
# those that it had not come to.
# How many kB one run of it may take: compiled code with thousands of steps needs 4.6 GB, most of it Lean's own files.
most=6000000
# mixes NUMBER: asks about the theorems in the file `left` of folder NUMBER, whose files `mixes`, `mixes.err` and `stopped` get the answers.
mixes() {
  local at=$work/share.$1 ended stopped why
  : > "$at/mixes"
  : > "$at/mixes.err"
  : > "$at/stopped"
  while [ -s "$at/left" ]; do
    ended=0
    # One statement can count so far that it fills the machine, and then the other files get no verdict either.
    tr '\n' '\0' < "$at/left" | (ulimit -v "$most" 2> /dev/null || true; exec xargs -0 "$kit/bin/breaks" --mixes "$([ -n "$family" ] && echo full || echo brief)" "$proofs" "${code//,/;}") > "$at/one" 2> "$at/one.err" || ended=$?
    cat "$at/one" >> "$at/mixes"
    cat "$at/one.err" >> "$at/mixes.err"
    [ "$ended" != 0 ] || break
    stopped=$(awk -F'\t' '$1 == "asked" { at = $2 } $1 == "breaks" && $2 == at { at = "" } END { print at }' "$at/one.err")
    why=$(grep -v -e '^ *$' -e '^asked'$'\t' -e '^breaks'$'\t' "$at/one.err" | tail -1 || true)
    [ -n "$stopped" ] || { echo "the check of $proofs did not run: $why" >&2; return 2; }
    printf '%s\t%s\n' "$stopped" "${why:-it crashed}" >> "$at/stopped"
    { awk -F'\t' '$1 == "breaks" { print $2 }' "$at/one.err"; echo "$stopped"; } | grep -vxFf - "$at/left" > "$at/next" || true
    mv "$at/next" "$at/left"
  done
}
# Several at once, each with a share of the theorems, dealt out like cards: neighbours in a file take about as long as each other.
# Lean needs seconds to load the proofs, so a share is worth it from a few theorems on.
shares=$((($(wc -l < "$work/theorems") + 3) / 4))
[ "$shares" -le "$jobs" ] || shares=$jobs
running=()
for ((share = 0; share < shares; share++)); do
  mkdir "$work/share.$share"
  awk -v n="$shares" -v i="$share" 'NR % n == i' "$work/theorems" > "$work/share.$share/left"
  mixes "$share" & running+=($!)
done
for one in "${running[@]}"; do wait "$one" || exit 2; done
cat "$work"/share.*/mixes > "$work/mixes"
cat "$work"/share.*/mixes.err > "$work/mixes.err"
while IFS=$'\t' read -r theorem why; do
  echo "the check stopped on $theorem: $why"
  # A check that crashed or ran out of memory saw nothing: not that a break was caught, and not that one got through.
  refuse "$theorem" "no answer: the check stopped"
done < <(cat "$work"/share.*/stopped)
# A theorem that lets another kind of useless code through is refused whatever such a copy is.
# When only the verdict is wanted, nothing is asked about one that is refused already.
: > "$work/apart"
awk -F'\t' -v all="$family" -v out="$work/apart" 'FILENAME == ARGV[1] { gone[$1] = 1; next } $1 != "together" || $3 != "true" { next }
  $2 ~ /one side of its branches/ && !all && gone[$4] { print "UNDECIDED\tnot asked, it is refused already\t" $4 "\t" $2 >> out; next }
  $2 ~ /one side of its branches/ { asked[++n] = $4 "\t" $2; of[n] = $4; next }
  { weak[$4] = 1 }
  END { for (i = 1; i <= n; i++) if (all || !weak[of[i]]) print asked[i] }' "$work/refused" "$work/mixes" > "$work/copies"
# Several theorems at once, and all questions about one in one place: the answer to the first can settle the others.
running=()
for ((share = 0; share < jobs; share++)); do
  awk -F'\t' -v n="$jobs" -v i="$share" '!($1 in at) { at[$1] = k++ % n } at[$1] == i' "$work/copies" |
    "$kit/bin/apart" "$([ -n "$family" ] && echo full || echo brief)" "$proofs" "${code//,/;}" "$seconds" > "$work/apart.$share" & running+=($!)
done
for one in "${running[@]}"; do wait "$one" || { echo "the check of copies that skip a branch did not run" >&2; exit 2; }; done
cat "$work"/apart.[0-9]* >> "$work/apart"

: > "$work/open"
: > "$work/stamped"
: > "$work/weak"
while read -r theorem; do
  # `true<TAB>mix`, `false<TAB>mix` or `undecidable<TAB>mix`, where a copy that is the same code counts for nothing.
  awk -F'\t' -v t="$theorem" 'FILENAME == ARGV[1] { if ($3 == t) kind[$4] = $1 "\t" $2; next }
    $1 == "together" && $4 == t { split(kind[$2], k, "\t"); print ($3 == "true" && k[1] ? k[1] : $3) "\t" $2 "\t" k[2] }' \
    "$work/apart" "$work/mixes" > "$work/said"
  if grep -qE '^(true|WRONG)'$'\t' "$work/said"; then
    echo "THEOREM $theorem"
    awk -F'\t' '$1 == "true" || $1 == "WRONG" { print "  LET THROUGH " $2 ": no input that was tried makes the statement false" ($1 == "WRONG" ? ", and it is wrong code: " $3 : "") }' "$work/said"
    echo "VERDICT $theorem: STAYS TRUE FOR USELESS CODE"
    echo "$theorem" >> "$work/weak"
    refuse "$theorem" "stays true for useless code"
  elif [ -s "$work/said" ] && ! grep -qv '^false'$'\t' "$work/said"; then
    echo "THEOREM $theorem"
    awk -F'\t' '{ print "  CAUGHT " $2 ", each by an input that makes the statement false" }' "$work/said"
    echo "VERDICT $theorem: NOTICES USELESS CODE"
  elif [ -s "$work/said" ] && ! grep -qv '^SAME'$'\t' "$work/said" && [ "$(awk -F'\t' -v t="$theorem" '$1 == "breaks" && $2 == t && $4 > 0 { print $3 - $4 }' "$work/mixes.err")" = "$(wc -l < "$work/said" | tr -d ' ')" ]; then
    # Each copy that an input did not show to be wrong is the code itself, written another way.
    echo "THEOREM $theorem"
    awk -F'\t' '{ print "  SAME CODE " $2 ": proved by " $3 }' "$work/said"
    echo "VERDICT $theorem: NOTICES USELESS CODE"
  elif hidden=$(sed -n 's/^undecidable\t\(.*\) names shipped code out of sight\t.*/\1/p' "$work/said") && [ -n "$hidden" ]; then
    # Useless code changes the claim itself then: that both still agree says nothing.
    echo "THEOREM $theorem"
    echo "VERDICT $theorem: UNDECIDED"
    refuse "$theorem" "undecided: its claim is worded with $hidden, which is made of the code that it is about"
  elif grep -q '^UNDECIDED'$'\t' "$work/said" || [ "$(grep -c '^SAME'$'\t' "$work/said")" -ge 3 ]; then
    # Osprey's judge stops at three copies: past that, some were never tried.
    echo "THEOREM $theorem"
    awk -F'\t' '{ print "  " $1 " " $2 ": " $3 }' "$work/said"
    echo "VERDICT $theorem: UNDECIDED"
    refuse "$theorem" "undecided"
  else
    awk -F'\t' '$1 == "SAME" { print "  SAME CODE " $2 ": proved by " $3 }' "$work/said"
    printf '%s\n' "$theorem" >> "$work/open"
  fi
done < "$work/theorems"

# What osprey's judge cannot decide gets the second look. Nothing is assumed either way [PROVER-UNDECIDED]. Whatever the second look
# finds, a theorem that names the code is refused then. When only the verdict is wanted, it says which theorems do and tries no break.
if [ -s "$work/open" ]; then
  how=(--seconds "$seconds")
  [ -n "$family" ] || how=(--names-only)
  crush --theorems "$work/open" --useless-only "${how[@]}" > "$work/second" || true
  grep -vE '^SMALL EDITS NOT MADE|theorems: ' "$work/second" || true
  # A lemma that names no code is not refused here: whether real code refers to it is another check [PROVER-REAL].
  wanted=$(wc -l < "$work/open")
  [ "$(grep -c '^VERDICT ' "$work/second" || true)" -eq "$wanted" ] || { echo "the second look gave no verdict for some theorem" >&2; exit 2; }
  sed -n 's/^VERDICT \(.*\): STAYS TRUE FOR USELESS CODE$/\1/p' "$work/second" >> "$work/weak"
  # The second look tries fewer breaks: it can refuse a theorem, and what it lets pass is still undecided.
  while read -r theorem; do
    refuse "$theorem" "undecided: $(awk -F'\t' -v t="$theorem" '$1 == "together" && $3 == "undecidable" && $4 == t { print $2; exit }' "$work/mixes" | cut -c1-200)"
  done < <(sed -n 's/^VERDICT \(.*\): NOTICES USELESS CODE$/\1/p' "$work/second")
  while IFS=$'\t' read -r theorem why; do refuse "$theorem" "$why"; done < <(
    sed -n -e 's/^VERDICT \(.*\): STAYS TRUE FOR USELESS CODE$/\1\tstays true for useless code/p' \
      -e 's/^VERDICT \(.*\): UNDECIDED$/\1\tundecided/p' "$work/second")
fi
# How many breaks each theorem got, and how many an input showed to be caught: the second look has the last word.
: > "$work/second.counts"
[ ! -s "$work/open" ] || awk '
  /^THEOREM / { theorem = $2 }
  /^  CAUGHT [0-9]+ of / { caught[theorem] = $2; made[theorem] = $4 }
  /^VERDICT / { sub(/:$/, "", $2); print $2 "\t" made[$2] + 0 "\t" caught[$2] + 0 "\t" ($0 ~ /NAMES NO/ ? "none" : "") }' "$work/second" > "$work/second.counts"
# Osprey's audit: what each theorem rests on, and whether it says anything about the code [PROVER-REAL]. A theorem that any break
# made false does, and one that cannot be decided is refused already: for neither does the audit look for a proof that holds without
# the code, which can take Lean's kernel all day. When only the verdict is wanted, it does not look at any theorem that is refused.
{ [ -n "$family" ] || cut -f1 "$work/refused"
  awk -F'\t' '$1 == "breaks" && $4 > 0 { print $2 }' "$work/mixes.err"; awk -F'\t' '$3 > 0 { print $1 }' "$work/second.counts"; awk -F'\t' '$2 ~ /^undecided/ { print $1 }' "$work/refused"; } | sort -u > "$work/settled"
status=0
PROOF_GUARD_SETTLED=$work/settled PROOF_GUARD_LEMMAS=$work/answers PROOF_GUARD_CLAIMS=1 LEAN_PATH=$compiled_path "$kit/bin/audit" "proves:$proofs:$code:$library:$unfit" > "$work/notes" 2> "$work/audit" || status=$?
if [ "$status" -gt 1 ] || { [ "$status" = 1 ] && ! grep -q '^crush: ' "$work/audit"; }; then tail -3 "$work/audit" >&2; echo "the audit did not run" >&2; exit 2; fi
while read -r theorem; do
  grep -F -- ": $theorem " "$work/audit" | sed "s/^.*: $theorem //" | sort -u > "$work/faults" || true
  [ -s "$work/faults" ] || continue
  sed "s/^/AUDIT $theorem: /" "$work/faults"
  echo "$theorem" >> "$work/stamped"
  refuse "$theorem" "$(head -1 "$work/faults")"
done < "$work/theorems"
while IFS=$'\t' read -r step theorem _; do
  fault=$(grep -F -- ": $step " "$work/audit" | sed "s/^.*: $step //" | grep -E "^rests on " | head -1 || true)
  [ -z "$fault" ] || refuse "$theorem" "its step $step $fault"
done < "$work/steps"
# What is wrong with the file and not with one theorem, such as a proof about a copy of the code, is wrong with all of them.
sed -n 's/^crush: //p' "$work/audit" | awk 'NR == FNR { names[$1] = 1; next } { for (i = 2; i <= NF; i++) if (names[$i] && $(i - 1) ~ /:$/) next; print }' <(cat "$work/theorems" "$work/step") - > "$work/whole"
if [ -s "$work/whole" ]; then
  sed 's/^/AUDIT /' "$work/whole"
  while read -r theorem; do refuse "$theorem" "$(head -1 "$work/whole")"; done < "$work/theorems"
fi
: > "$work/left"
# What the audit found out about each theorem that is about the code: whether it speaks of any input, and what it takes for granted.
answer=$work/answers/$proofs.answer
mkdir -p "$work/answers"
[ -f "$answer" ] || : > "$answer"
awk -F'\t' 'FILENAME == ARGV[1] { step[$1]; next } !($2 in step)' "$work/step" "$answer" > "$work/kept"
mv "$work/kept" "$answer"
# Which inputs a claim about compiled code leaves out, src/lean/Crush.lean asks below.
if grep -q '^about'$'\t' "$answer" && ! grep -qx compiled "$answer"; then
  # [PROVER-HOLES] `(n < 9 ∧ claim n) ↔ n < 9` says nothing about 10, and no assumption tells.
  "$kit/bin/holes" "$proofs" "$answer" > "$work/holes" || { echo "nobody knows which inputs $proofs leaves out" >&2; exit 2; }
  cat "$work/holes" >> "$answer"
  # Asked of each function that a theorem runs: a full claim about one says nothing about another. What it leaves out of a function has
  # to be in another theorem of the file, which has to count itself.
  while IFS=$'\t' read -r theorem why; do
    echo "HOLE $theorem: $why"
    refuse "$theorem" "$why"
  done < <(awk -F'\t' -v left="$work/left" '
    $1 == "holds" { full[$3] = full[$3] " " $2 }
    $1 == "hole" || $1 == "undecided" || $1 == "elsewhere" { of[++n] = $2; about[n] = $3; said[n] = ($1 == "hole" ? "it says nothing about some inputs of " $3 ", and no assumption tells: " : $1 == "undecided" ? "nobody knows what it says of some inputs of " $3 ": " : "it asks " $3 " about inputs its author chose and no other: ") $4 }
    END { for (i = 1; i <= n; i++) if (about[i] in full) print of[i] "\t" about[i] "\t" substr(full[about[i]], 2) > left; else if (!told[of[i]]++) print of[i] "\t" said[i] }' "$work/holes")
  # [PROVER-ASSUMPTIONS] Runs that somebody picked, however true, say nothing about the others. That is no stamp: `f [] = 0` can be one
  # honest half of a claim whose other half stands beside it.
  while read -r theorem; do
    echo "CHOSEN $theorem: it only runs inputs that somebody chose, so it does not notice code that is wrong for another one"
    refuse "$theorem" "it only runs inputs that somebody chose, so it does not notice code that is wrong for another one"
  done < <(awk -F'\t' '$1 == "about" { about[$2] = 1 } $1 == "general" { delete about[$2] } END { for (theorem in about) print theorem }' <(sort "$answer") | sort)
fi
# A theorem about the code of which nothing could be broken is no lemma: the code is out of sight, behind a word of the proof files.
while read -r theorem; do refuse "$theorem" "undecided: it names the code only behind words of the proof files"; done < <(
  awk -F'\t' 'NR == FNR { if ($4 == "none") none[$1] = 1; next } $1 == "about" && none[$2] { print $2 }' "$work/second.counts" "$answer")
# [PROVER-GIVEN] An assumption is a claim about the callers of the code. The comment of the theorem names the check that makes it true,
# `Given fits: runtime/list.c#osp_list_grow`, or the theorem that does. Either has to be there, and that theorem has to count itself.
: > "$work/leans"
# leaves: refuses each theorem that leaves inputs of a function to others of which none stands.
leaves() {
  local theorem function others other why more=1
  while [ "$more" = 1 ]; do
    more=0
    while IFS=$'\t' read -r theorem function others; do
      ! cut -f1 "$work/refused" | grep -xF -- "$theorem" > /dev/null || continue
      for other in $others; do cut -f1 "$work/refused" | grep -xF -- "$other" > /dev/null || continue 2; done
      refuse "$theorem" "it leaves inputs of $function to $others, which does not count"
      more=1
    done < "$work/left"
  done
}
# there FILE FUNCTION: whether the shipped file has that name anywhere but in a comment.
there() { case "$1" in /* | *..*) return 1 ;; esac; [ -n "$2" ] && [ -f "$root/$1" ] && "$kit/bin/defines" "$root/$1" "$2"; }
while IFS=$'\t' read -r theorem name says backing; do
  if [ -n "$backing" ]; then
    printf 'GIVEN\t%s\t%s\t%s\n' "$theorem" "$name" "$backing"
    by=${backing%% *}
    if [ "$by" = "${by#*#}" ]; then printf '%s\t%s\t%s\n' "$theorem" "$name" "$by" >> "$work/leans"
    elif ! there "${by%%#*}" "${by#*#}"; then refuse "$theorem" "it assumes \`$name\`, and nothing in $root is \`$by\`, which its comment names for that"; fi
    continue
  fi
  echo "ASSUMES $theorem: $name : $says"
  refuse "$theorem" "it assumes \`$name : $says\`, and its comment names nothing in the code that makes that true"
done < <(awk -F'\t' '$1 == "assumes" && $5 == "given" { print $2 "\t" $3 "\t" $4 "\t" $6 }' "$answer")
# Assumptions that no input ever meets make any statement true, and a list of chosen inputs says nothing about the others
# [PROVER-ASSUMPTIONS].
crush --claims --seconds "$seconds" > "$work/claims" || [ -s "$work/claims" ] || { echo "the check of assumptions did not run" >&2; exit 2; }
if grep -E '^(EMPTY|PICKED) ' "$work/claims"; then
  sed -nE 's/^(EMPTY|PICKED) ([^ ]*): .*/\2/p' "$work/claims" >> "$work/stamped"
  while IFS=$'\t' read -r theorem why; do refuse "$theorem" "$why"; done < <(sed -nE 's/^(EMPTY|PICKED) ([^ ]*): (.*)/\2\t\3/p' "$work/claims")
fi
# One theorem may leave a case to its neighbours, and is no fake for it: what does each of the rest notice by itself, and
# who catches what it misses [PROVER-FAMILY]?
sort -u "$work/stamped" -o "$work/stamped"
sort -u "$work/weak" | comm -23 - "$work/stamped" > "$work/asked"
if [ -n "$family" ] && [ -s "$work/asked" ]; then
  sed 's/^/-/' "$work/stamped" | cat - "$work/asked" > "$work/family"
  "$kit/bin/beside" "$proofs" "$code" "$work/family" $((seconds * 3)) > "$work/kinds"
  cat "$work/kinds"
  [ "$(grep -c '^KIND ' "$work/kinds")" -eq "$(wc -l < "$work/asked")" ] || { echo "the check of neighbours gave no answer for some theorem" >&2; exit 2; }
  sed -n 's/^KIND \(.*\): SAYS NOTHING$/\1/p' "$work/kinds" >> "$work/stamped"
fi
sort -u "$work/stamped" | sed 's/^\(.*\)$/Verdict: Bullshit Proof (\1)/'
# [PROVER-GIVEN] A theorem that another one leans on has to stand without it: so what leans on nothing refused comes first.
settle() {
  : > "$work/stand"
  awk -F'\t' 'FILENAME == ARGV[1] { bad[$1] = 1; next } FILENAME == ARGV[2] { on[$1] = on[$1] " " $3; next } { all[$1] = 1 }
    END { do { more = 0; for (t in all) if (!stand[t] && !bad[t]) { n = split(on[t], by, " "); ok = 1
        for (i = 1; i <= n; i++) { full = by[i]; if (!all[full]) { m = split(t, part, "."); lead = substr(t, 1, length(t) - length(part[m])); full = lead by[i] }
          if (!stand[full]) ok = 0 }
        if (ok) { stand[t] = 1; more = 1 } } } while (more)
      for (t in all) if (!stand[t] && !bad[t]) print t "\t" on[t] }' "$work/refused" "$work/leans" "$work/theorems" > "$work/stand"
  while IFS=$'\t' read -r theorem on; do refuse "$theorem" "its comment names$on for what it assumes, and that is no theorem here that counts"; done < "$work/stand"
}
leaves
settle
# [PROVER-CHOICE] What passed up to here notices every wrong answer that somebody tried. A claim can still let through one that nobody
# tried. So Lean has to prove that whatever else meets the claim answers what the shipped code answers. Without that proof it is out.
# standing: the theorems that nothing refuses so far.
standing() { sort "$work/theorems" | comm -23 - <(cut -f1 "$work/refused" | sort -u) > "$work/standing"; }
standing
if [ -s "$work/standing" ]; then
  running=()
  for ((share = 0; share < jobs; share++)); do
    "$kit/bin/unique" "ask:$share/$jobs" "$proofs" "${code//,/;}" "$library" "$work/standing" "$seconds" > "$work/unique.$share" 2> "$work/unique.err.$share" & running+=($!)
  done
  for ((share = 0; share < jobs; share++)); do
    wait "${running[share]}" || { tail -3 "$work/unique.err.$share" >&2; echo "nobody knows which theorems of $proofs leave the code a choice" >&2; exit 2; }
  done
  cat "$work"/unique.[0-9]* | sort > "$work/unique"
  sed -n -e 's/^only\t\([^\t]*\)\t\([^\t]*\)\t\(.*\)$/ONLY \1: no other code than \2 meets it, proved by \3/p' "$work/unique"
  # What one theorem leaves open another one of the file can settle, which has to count itself.
  while IFS=$'\t' read -r theorem why; do
    echo "CHOICE $theorem: $why"
    refuse "$theorem" "$why"
  done < <(awk -F'\t' -v left="$work/left" '
    $1 == "only" { full[$3] = full[$3] " " $2; next }
    { of[++n] = $2; about[n] = $3; said[n] = "it leaves the code a choice: " ($3 == "the code" ? $4 : "other code than " $3 " may meet it, " $4) }
    END { for (i = 1; i <= n; i++) if (about[i] in full) print of[i] "\t" about[i] "\t" substr(full[about[i]], 2) >> left; else if (!told[of[i]]++) print of[i] "\t" said[i] }' "$work/unique")
  leaves
  settle
fi
# [PROVER-SMALL] How many wrong versions of the code each theorem that is left notices, by name. None is refused here: that nothing else
# meets it is proved, so where no input was found that shows a change to be wrong, that says nothing about the theorem.
: > "$work/small"
standing
if [ -s "$work/standing" ]; then
  running=()
  for ((share = 0; share < jobs; share++)); do
    # shellcheck disable=SC2016 # the words of the inner shell
    { tr '\n' '\0' < "$work/standing" | xargs -0 bash -c 'status=0; "$0" "$@" || status=$?; [ "$status" -ne 3 ] && [ "$status" -lt 128 ] || { echo; echo STOPPED; status=0; }; exit "$status"' \
      "$kit/bin/small" "full:$share/$jobs" "$proofs" "${code//,/;}"; } > "$work/small.$share" 2> "$work/small.err.$share" & running+=($!)
  done
  for ((share = 0; share < jobs; share++)); do
    wait "${running[share]}" || { tail -3 "$work/small.err.$share" >&2; echo "the check of small changes did not run" >&2; exit 2; }
    ! grep -x STOPPED "$work/small.$share" > /dev/null || echo "NOT TRIED some small changes: $(tail -1 "$work/small.err.$share")"
  done
  awk -F'\t' '$1 != "SMALL" { print; next } !seen[$2]++ { order[++n] = $2 } { made[$2] += $3; caught[$2] += $4 }
    END { for (i = 1; i <= n; i++) print "SMALL\t" order[i] "\t" made[order[i]] "\t" caught[order[i]] }' "$work"/small.[0-9]* > "$work/small"
  # The first of them that stands has to be signed too, wherever signatures count.
  while IFS=$'\t' read -r theorem function others; do
    for other in $others; do
      ! cut -f1 "$work/refused" | grep -xF -- "$other" > /dev/null || continue
      echo "  LETS $theorem: $function, inputs that it leaves out, caught by $other"
      break
    done
  done < "$work/left"
  awk -F'\t' '$1 == "LETS" { print "  LETS " $2 ": " $3 ", " $4 ", caught by " $5 }
    $1 == "THROUGH" || $1 == "UNDECIDED" { print "  NOT SEEN " $2 ": " $3 ", " $4 ": no input was found that shows it to be wrong, and nothing proves that it is the same code" }
    $1 == "OUTSIDE" { print "  OUTSIDE " $2 ": " $3 ", " $4 ": an assumption rules that input out" }
    $1 == "ALIKE" { print "  ALIKE " $2 ": " $3 ", " $4 ": proved to be the same code" }' "$work/small"
fi
# A pass needs a break that was made and caught. A lemma that names no code has none to make; the audit says whether anything uses it.
# The last column counts the small changes: `caught of made`.
awk -F'\t' '
  FILENAME == ARGV[1] { if ($1 == "breaks") { made[$2] = $3; caught[$2] = $4 } next }
  FILENAME == ARGV[2] { if ($2 > 0) { made[$1] = $2; caught[$1] = $3 } none[$1] = $4; next }
  FILENAME == ARGV[3] { why[$1] = why[$1] (why[$1] ? "; " : "") $2; next }
  FILENAME == ARGV[4] { if ($1 == "SAME") made[$3]--; next }
  FILENAME == ARGV[5] { if ($1 == "SMALL") small[$2] = $4 " of " $3; next }
  { said = why[$1] ? why[$1] : none[$1] ? "lemma, names no code" : made[$1] < 1 ? "no break was made" : caught[$1] < made[$1] ? "a break got through" : "pass"
    print "PROOF\t" $1 "\t" made[$1] + 0 "\t" caught[$1] + 0 "\t" said "\t" (small[$1] ? small[$1] : "not asked") }' \
  "$work/mixes.err" "$work/second.counts" "$work/refused" "$work/apart" "$work/small" "$work/theorems" | tee "$work/proofs"
[ -z "$answers" ] || { mkdir -p "$answers"; cp "$answer" "$answers/"; [ ! -d "$work/clean" ] || { rm -rf "${answers:?}/$proofs.clean"; cp -R "$work/clean" "$answers/$proofs.clean"; }; }
write_events
! grep -qE $'\t(no break was made|a break got through)\t' "$work/proofs" || failed=1
echo "Lean only: no verdict here was replayed in Osprey's kernel [KERNEL-CLASHES]"
exit "$failed"
