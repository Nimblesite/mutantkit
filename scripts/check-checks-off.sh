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
CHECKS

# Prints whether some planted theorem is judged wrongly without the check. A kit that no longer runs shows nothing.
without() {
  local check=$1 planted=$2 file=$3 edit=$4 copy=$work/$1 status=0
  mkdir -p "$copy"
  cp -R "$here/scripts" "$here/src" "$here/tests" "$copy/"
  sed -i.on "$edit" "$copy/$file"
  ! cmp -s "$copy/$file" "$copy/$file.on" || { echo "WRONG $check: nothing was turned off in $file"; return; }
  JOBS=1 "$copy/scripts/check-planted.sh" "$planted" > "$copy/said" 2>&1 || status=$?
  if [ "$status" = 1 ] && grep -q "^WRONG"$'\t'"$planted\." "$copy/said"; then
    echo "NEEDED $check: without it, $(grep -c "^WRONG"$'\t'"$planted\." "$copy/said") theorems of $planted are judged wrongly"
  else
    echo "WRONG $check: $planted is judged the same without it, or the kit did not run: $(tail -1 "$copy/said")"
  fi
}
export -f without
[ $# = 0 ] || { printf '%s\n' "$@" | sed 's/$/\t/' > "$work/only"; grep -F -f "$work/only" "$work/checks" > "$work/asked"; mv "$work/asked" "$work/checks"; }
tr '\t\n' '\0\0' < "$work/checks" | xargs -0 -n 4 -P "${JOBS:-$(getconf _NPROCESSORS_ONLN)}" bash -euc 'without "$@"' _ | tee "$work/said"
! grep -q '^WRONG' "$work/said"
