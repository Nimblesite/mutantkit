#!/usr/bin/env bash
# [PROVER-BINARY] Judges a list of compiled proof modules, several at a time, and says how long each one took: for a project with many.
#   scripts/judge-list.sh <list> <results folder> [jobs]
# A row of the list, tab-separated: proof module, its source file, code modules and library modules (`-`: none), each of these
# `<module>=<file.lean>`, joined by commas. A relative path starts where the command was given. A source that several proofs stand on is
# compiled once for all of them, in a folder that ends with this run. The folder gets <proof>.log and `times`: seconds, exit status of crush.sh, proof.
# ANSWERS names a folder for what the audit found out about each theorem (crush.sh --answers).
# Each run gets an even share of the cores. MUTANTKIT_CRUSH names the crush.sh of a built kit to use in place of this repository's, and SECONDS_EACH its --seconds.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
if [ "$1" = --one ]; then
  library=() status=0
  [ -z "${ANSWERS:-}" ] || library=(--answers "$ANSWERS")
  [ "$6" = - ] || library+=(--library "$6")
  "$crush" "$3" "$5" --source "$4" --seconds "${SECONDS_EACH:-60}" --verdicts --jobs "$JOBS_EACH" ${library[@]+"${library[@]}"} > "$2/$3.log" 2>&1 || status=$?
  printf '%s\t%s\t%s\n' "$SECONDS" "$status" "$3" | tee -a "$2/times"
  exit
fi
[ $# -ge 2 ] || { echo "usage: judge-list.sh <list> <results folder> [jobs]" >&2; exit 2; }
export crush=${MUTANTKIT_CRUSH:-$here/crush.sh}
jobs=${3:-3}
export JOBS_EACH=$((($(getconf _NPROCESSORS_ONLN) + jobs - 1) / jobs))
mkdir -p "$2"
: > "$2/times"
[ -n "${MUTANTKIT_CRUSH:-}" ] || "$here/build-crusher.sh" "${MUTANTKIT_CRUSHER:-${MUTANTKIT_TOOL_CACHE:-$HOME/.cache/mutantkit}/crusher}"
start=$SECONDS
MUTANTKIT_REBUILT=$(mktemp -d)
export MUTANTKIT_REBUILT
trap 'rm -rf "$MUTANTKIT_REBUILT"' EXIT
tr '\t' '\n' < "$1" | tr '\n' '\0' | xargs -0 -n 4 -P "$jobs" bash "$0" --one "$2"
echo "all of them: $((SECONDS - start)) seconds; the slowest:"
sort -rn "$2/times" | head -n 5
