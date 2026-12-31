#!/usr/bin/env bash
# [PROVER-REBUILT] Compiles Lean sources again, each behind walls: what a source runs while Lean compiles it reaches nothing but its own output.
#   scripts/rebuild.sh <folder> <jobs> <module>=<file.lean>...
# Prints `<module><TAB><compiled file>` for each, in the order in which they stand on each other. A module that stands on another one of the list is compiled
# after it. Nothing else but Lean's own library is there for it: an import that is not in the list fails.
# <folder> keeps each result under a name made of its source and of all that it stands on, so several runs can share it.
# Inside the walls there are Lean, the system's programs and the modules that the source stands on, all of them read-only; no other file of
# the machine, no network and no other process. Whatever it started ends with it. On Linux that takes `unshare`, with root, `sudo`, or leave
# for everybody to make user namespaces. On macOS it takes the system's own sandbox, in which Lean can start no program at all.
# Exit 0: all of them are there. Exit 1: a source does not compile. Exit 2: nothing was tried.
set -euo pipefail

# inside OUT LEAN FOLDERS NAME LIBRARIES: puts up the walls and compiles /source/NAME.lean. It starts as root of its own namespaces.
if [ "${1:-}" = --inside ]; then
  out=$2 sysroot=$3 path=$4 name=$5 source=$6 new=$2.walls
  mount --make-rprivate /
  mount -t tmpfs -o size=64m walls "$new"
  shown() { mkdir -p "$new$2" && mount --bind "$1" "$new$2" && mount -o remount,bind,ro "$new$2"; }
  for one in /usr /bin /sbin /lib /lib64; do
    if [ -L "$one" ]; then ln -s "$(readlink "$one")" "$new$one"; elif [ -d "$one" ]; then shown "$one" "$one"; fi
  done
  shown "$sysroot" /lean
  # Lean looks for `A.B` in the first folder that has an `A`, so all of them go into one.
  mkdir -p "$new/on"
  while read -r one; do
    mkdir -p "$new/on/$(dirname "${one#*//}")" && : > "$new/on/${one#*//}" && mount --bind "$one" "$new/on/${one#*//}" && mount -o remount,bind,ro "$new/on/${one#*//}"
  done < <(tr ':' '\n' <<< "$path" | while read -r folder; do [ -z "$folder" ] || find "$folder//" -name '*.olean'; done)
  mkdir -p "$new/source/$(dirname "$name")" "$new/out" "$new/tmp" "$new/proc" "$new/dev"
  cp "$source" "$new/source/$name.lean"
  mount --bind "$out" "$new/out"
  mount -t proc proc "$new/proc" 2> /dev/null || true
  for one in null urandom; do : > "$new/dev/$one" && mount --bind "/dev/$one" "$new/dev/$one"; done
  mount -o remount,bind,ro "$new"
  cd "$new"
  # Without its rights root cannot take the walls down again.
  exec chroot "$new" /usr/bin/env -i PATH=/lean/bin:/usr/bin:/bin HOME=/tmp LEAN_SYSROOT=/lean LEAN_PATH=/on LD_LIBRARY_PATH=/lean/lib/lean \
    setpriv --no-new-privs --bounding-set=-all --inh-caps=-all sh -c 'cd /source && exec lean -R /source -o "/out/$1.olean" "/source/$1.lean"' sh "$name"
fi

# What Lean may do on macOS, and it may do nothing else: read itself, the system's libraries, its source and what that stands on, and write its output.
# Of the folders above those it may ask whether they are there, and never what is in them.
# mac_rules: prints them. UP0, UP1, ... are those folders.
mac_rules() {
  cat << 'RULES'
(version 1)
(deny default)
(allow process-exec (literal (string-append (param "LEAN") "/bin/lean")))
(allow signal (target self))
(allow sysctl-read)
(allow file-read* (literal "/") (literal "/dev/null") (literal "/dev/urandom") (subpath "/usr/lib") (subpath "/System/Library")
  (subpath "/System/Cryptexes") (subpath "/System/Volumes/Preboot/Cryptexes")
  (subpath (param "LEAN")) (subpath (param "SOURCE")) (subpath (param "ON")))
(allow file-read* file-write* (subpath (param "OUT")))
RULES
  local one
  for ((one = 0; one < $1; one++)); do echo "(allow file-read-metadata (literal (param \"UP$one\")))"; done
}
# mac_inside WORK LEAN ARGUMENT...: runs Lean in WORK/source behind those walls.
mac_inside() {
  local work=$1 sysroot=$2 at above=() ups=0
  shift 2
  for at in "$work/source" "$sysroot"; do
    while at=$(dirname "$at") && [ "$at" != / ]; do above+=(-D "UP$ups=$at") && ups=$((ups + 1)); done
  done
  cd "$work/source"
  /usr/bin/env -i PATH="$sysroot/bin" HOME=/var/empty LEAN_SYSROOT="$sysroot" LEAN_PATH="$work/on" /usr/bin/sandbox-exec \
    -D LEAN="$sysroot" -D SOURCE="$work/source" -D ON="$work/on" -D OUT="$work/out" "${above[@]}" -p "$(mac_rules "$ups")" "$sysroot/bin/lean" "$@"
}
# mac OUT LEAN FOLDERS NAME SOURCE: compiles SOURCE behind them. What it stands on is copied into one folder, for the reason given above.
mac() {
  local work=${1%/out} folder one
  mkdir -p "$work/on" "$work/source/$(dirname "$4")"
  cp "$5" "$work/source/$4.lean"
  while read -r folder; do
    [ -n "$folder" ] || continue
    while read -r one; do
      mkdir -p "$work/on/$(dirname "${one#*//}")"
      cp -c "$one" "$work/on/${one#*//}" 2> /dev/null || cp "$one" "$work/on/${one#*//}"
    done < <(find "$folder//" -name '*.olean')
  done < <(tr ':' '\n' <<< "$3")
  mac_inside "$work" "$2" -R "$work/source" -o "$work/out/$4.olean" "$work/source/$4.lean"
}

if [ "${1:-}" = --mac ]; then
  shift
  mac "$@"
  exit
fi

if [ "${1:-}" = --one ]; then
  folder=$2 sysroot=$3 key=$4 module=$5 source=$6 path=${7#-}
  [ ! -e "$folder/$key" ] || exit 0
  work=$(mktemp -d "$folder/work.XXXXXX")
  name=${module//.//}
  mkdir -p "$work/out/$(dirname "$name")" "$work/out.walls"
  # Under sudo Lean is a root without its rights, for whom this folder is somebody else's. The one around it lets nobody else in.
  chmod -R a+rwX "$work/out"
  # shellcheck disable=SC2086 # the words of a command
  ${walls?} bash "$0" "$inside" "$work/out" "$sysroot" "$path" "$name" "$source" > "$work/said" 2>&1 < /dev/null ||
    { echo "$source does not compile again:" >&2; grep -m3 error "$work/said" >&2 || tail -3 "$work/said" >&2; rm -rf "$work"; exit 1; }
  # Never into a folder that is there: another run was faster then. macOS has no `mv -T`.
  perl -e 'exit !rename $ARGV[0], $ARGV[1]' "$work/out" "$folder/$key" || [ -e "$folder/$key" ] || { echo "nothing could keep what $source was compiled to" >&2; exit 1; }
  rm -rf "$work"
  exit 0
fi

[ $# -ge 3 ] || { echo "usage: rebuild.sh <folder> <jobs> <module>=<file.lean>..." >&2; exit 2; }
mkdir -p "$1"
folder=$(cd "$1" && pwd -P) jobs=$2
shift 2
sysroot=$(cd "$(lean --print-prefix)" && pwd -P)
sha256() { if command -v sha256sum > /dev/null; then sha256sum; else shasum -a 256; fi; }
known=$(mktemp -d "$folder/known.XXXXXX") # source/, key/ and path/ hold what is known of each module, in files: the bash of macOS has no named lists
trap 'rm -rf "$known"' EXIT
mkdir "$known/source" "$known/key" "$known/path" "$known/try"
apart=(unshare --mount --pid --fork --kill-child --net --ipc --uts)
if [ "$(uname -s)" = Darwin ]; then
  mkdir "$known/try/source" "$known/try/on" "$known/try/out"
  (mac_inside "$known/try" "$sysroot" --version) > /dev/null 2>&1 || { echo "nothing here can shut in the code that a library runs while Lean compiles it: sandbox-exec does not start Lean" >&2; exit 2; }
  walls="" inside=--mac
elif "${apart[@]}" --user --map-root-user true 2> /dev/null; then walls="${apart[*]} --user --map-root-user"
elif "${apart[@]}" true 2> /dev/null; then walls="${apart[*]}"
elif sudo -n "${apart[@]}" true 2> /dev/null; then walls="sudo -n ${apart[*]}"
else echo "nothing here can shut in the code that a library runs while Lean compiles it: unshare needs root, sudo or user namespaces" >&2; exit 2; fi
export walls inside=${inside:---inside}
order=() left=()
for one in "$@"; do
  [ -f "${one#*=}" ] || { echo "there is no source ${one#*=} of ${one%%=*}" >&2; exit 2; }
  case " ${left[*]-} " in *" ${one%%=*} "*) ;; *) left+=("${one%%=*}") ;; esac
  echo "$(cd "$(dirname "${one#*=}")" && pwd -P)/$(basename "${one#*=}")" > "$known/source/${one%%=*}"
done
# Two names in one file: on a disk that takes `a` for `A`, as on macOS, one module would stand in the place of the other.
twice=$(printf '%s\n' "${left[@]}" | tr '[:upper:]' '[:lower:]' | sort | uniq -d)
[ "$(uname -s)" != Darwin ] || [ -z "$twice" ] || { echo "two modules have the same name but for its capitals: $twice" >&2; exit 2; }
needs() { sed -nE 's/^(public +)?(meta +)?import +(all +)?([^ ]+).*/\4/p' "$(cat "$known/source/$1")" | while read -r on; do [ ! -e "$known/source/$on" ] || echo "$on"; done; }
while [ ${#left[@]} -gt 0 ]; do
  ready=() later=()
  for module in "${left[@]}"; do
    on=() ; while read -r one; do on+=("$one"); done < <(needs "$module")
    wait_=
    for one in ${on[@]+"${on[@]}"}; do [ -e "$known/key/$one" ] || wait_=yes; done
    if [ -n "$wait_" ]; then later+=("$module"); else ready+=("$module"); fi
  done
  [ ${#ready[@]} -gt 0 ] || { echo "these stand on each other: ${later[*]}" >&2; exit 2; }
  : > "$folder/next.$$"
  for module in "${ready[@]}"; do
    # All that it stands on, near and far.
    all=$(needs "$module" | while read -r one; do printf '%s\n%s\n' "$folder/$(cat "$known/key/$one")" "$(tr ':' '\n' < "$known/path/$one")"; done | sed '/^$/d' | sort -u | paste -sd: -)
    order+=("$module")
    source=$(cat "$known/source/$module")
    key=$({ echo "$module $sysroot $all"; cat "$source"; } | sha256 | cut -c1-40)
    echo "$key" > "$known/key/$module"
    echo "$all" > "$known/path/$module"
    printf '%s\0' "$folder" "$sysroot" "$key" "$module" "$source" "${all:--}" >> "$folder/next.$$"
  done
  xargs -0 -n 6 -P "$jobs" bash "$0" --one < "$folder/next.$$" || { rm -f "$folder/next.$$"; exit 1; }
  rm -f "$folder/next.$$"
  left=(${later[@]+"${later[@]}"})
done
for module in "${order[@]}"; do printf '%s\t%s\n' "$module" "$folder/$(cat "$known/key/$module")/${module//.//}.olean"; done
