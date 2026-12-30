#!/usr/bin/env bash
# [PROVER-CHECKS-OFF] Turns off each check of scripts/crush.sh in turn, in a copy, and judges planted theorems with what is
# left. A check that can go without a planted theorem being judged wrongly is tested by nothing, and the run fails.
#   scripts/check-checks-off.sh [check ...]
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export here work

# <check><TAB><planted file that needs it><TAB><file of the kit><TAB><sed script that turns the check off>
cat > "$work/checks" <<'CHECKS'
audit	PlantedD03	scripts/crush.sh	s/^  \[ -s "\$work\/faults" \] || continue$/  continue/
no-input-meets-it	PlantedB03	scripts/crush.sh	s/(EMPTY|PICKED)/(PICKED|PICKED)/
picked-inputs	PlantedC01	scripts/crush.sh	s/(EMPTY|PICKED)/(EMPTY|EMPTY)/
pinned-inputs	PlantedB06	src/lean/Judge.lean	s/assumed\.filterMap pinnedBy/(#[] : Array (Expr × Expr))/
says-nothing	PlantedA06	scripts/crush.sh	s/: SAYS NOTHING\$/: NEVER SAID\$/
neighbours	PlantedC02	src/lean/Beside.lean	s/HELPER/WEAK/
source-runs-code	PlantedProofs	scripts/crush.sh	s/^  judged compiles "\$source"$/  true/
stated-without-tactics	PlusProofs	scripts/crush.sh	s/LEAN_PATH=\$kit\/lib:\$work\/clean judged stated --clean "\$work\/clean\/\$at\.olean" "\$1" "\$2" "\$work\/on\/\$at\.olean" "\${known\[@\]}"/cp "\$work\/on\/\$at.olean" "\$work\/clean\/\$at.olean"/
clean-modules	BodyProofs	scripts/crush.sh	s/^  export LEAN_PATH=\$kit\/lib:\$work\/clean$/  true/
leaves-inputs-out	HiddenProofs	scripts/crush.sh	s/^    \$1 == "hole" /    $1 == "off" /
chosen-inputs	ChosenProofs	scripts/crush.sh	s/END { for (theorem in about) print theorem }/END { }/
nothing-backs-it	Named	scripts/crush.sh	s/\$1 == "assumes"/$1 == "off"/
copy-of-the-code	Unimported	scripts/crush.sh	s/^if \[ -s "\$work\/whole" \]; then$/if false; then/
crash-on-entry	EmittedCrashes	src/lean/Breaks.lean	s/("a crash on entry", stops) :: others/others/
leaves-a-choice	MaskAloneProofs	scripts/crush.sh	s#unique\.\[0-9\]\* | sort > #unique.[0-9]* | sed '/^choice/d' > #
repeats-the-code	PlantedD01	scripts/crush.sh	s/\$1 == "restates"/$1 == "off"/
one-end-wrong	LanesProofs	src/lean/Useless.lean	s/ ++ (← oneEnd body)//
CHECKS

# Prints whether some planted theorem is judged wrongly without the check. A kit that no longer runs shows nothing.
without() {
  local name=$1 planted=$2 file=$3 edit=$4 copy=$work/$1 status=0 check tab=$'\t'
  mkdir -p "$copy"
  cp -R "$here/scripts" "$here/src" "$here/tests" "$copy/"
  sed -i.on "$edit" "$copy/$file"
  ! cmp -s "$copy/$file" "$copy/$file.on" || { echo "WRONG $name: nothing was turned off in $file"; return; }
  # Copies whose Lean sources differ may not build into one folder.
  case "$file" in src/*) export MUTANTKIT_CRUSHER=$copy/crusher ;; esac
  check="check-planted"
  [ ! -f "$copy/tests/crusher/fakes/$planted.lean" ] || check="check-fakes"
  JOBS=1 "$copy/scripts/$check.sh" "$planted" > "$copy/said" 2>&1 || status=$?
  if [ "$status" = 1 ] && grep -q "^WRONG"$'\t'"${planted}[.$tab]" "$copy/said"; then
    echo "NEEDED $name: without it, $(grep -c "^WRONG"$'\t'"${planted}[.$tab]" "$copy/said") theorems of $planted are judged wrongly"
  else
    echo "WRONG $name: $planted is judged the same without it, or the kit did not run: $(tail -1 "$copy/said")"
  fi
}
export -f without
[ $# = 0 ] || { printf '%s\n' "$@" | sed 's/$/\t/' > "$work/only"; grep -F -f "$work/only" "$work/checks" > "$work/asked"; mv "$work/asked" "$work/checks"; }
tr '\t\n' '\0\0' < "$work/checks" | xargs -0 -n 4 -P "${JOBS:-$(getconf _NPROCESSORS_ONLN)}" bash -euc 'without "$@"' _ | tee "$work/said"
! grep -q '^WRONG' "$work/said"
