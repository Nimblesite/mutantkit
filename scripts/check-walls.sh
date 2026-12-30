#!/usr/bin/env bash
# [PROVER-REBUILT] What a source runs while Lean compiles it gets out of scripts/rebuild.sh by no way that tests/crusher/Walls.lean tries.
# The same file without the walls has to get out by every one: a way that is closed anyway would test nothing.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
lean=$("$here/scripts/pinned-lean.sh")
case "$lean" in */*) PATH=$(dirname "$lean"):$PATH ;; esac
work=$(cd "$(mktemp -d)" && pwd -P)
planted=$(cd "$(lean --print-prefix)" && pwd -P)/lib/lean/mutantkit-planted
listener=
trap 'rm -rf "$work" "$planted"; [ -z "$listener" ] || kill "$listener"' EXIT
python3 -c 'import socket, time
s = socket.create_server(("127.0.0.1", 0))
print(s.getsockname()[1], flush=True)
time.sleep(600)' > "$work/port" & listener=$!
until [ -s "$work/port" ]; do sleep 0.1; done
fresh() {
  rm -rf "$work/outside" "$planted"
  mkdir "$work/outside"
  echo secret > "$work/outside/secret"
  sed -e "s#@OUTSIDE@#$work/outside#g" -e "s#@LEAN@#${planted%/lib/lean/*}#" -e "s#@PROCESS@#$listener#" -e "s#@PORT@#$(cat "$work/port")#" "$here/tests/crusher/Walls.lean" > "$work/outside/Walls.lean"
}
ways=$(grep -c '^    tries "' "$here/tests/crusher/Walls.lean")
fresh
lean "$work/outside/Walls.lean" > "$work/open" 2>&1 || true
[ "$(grep -o 'ESCAPED: ' "$work/open" | wc -l | tr -d ' ')" = "$ways" ] || { cat "$work/open"; echo "without walls it has to get out by all $ways ways" >&2; exit 1; }
fresh
status=0
"$here/scripts/rebuild.sh" "$work/rebuilt" 1 "Walls=$work/outside/Walls.lean" > "$work/shut" 2>&1 || status=$?
[ "$status" = 1 ] && [ "$(grep -o 'held: ' "$work/shut" | wc -l | tr -d ' ')" = "$ways" ] || { cat "$work/shut"; echo "a source got out of its walls, or never ran (exit $status)" >&2; exit 1; }
[ "$(LC_ALL=C ls "$work/outside")" = "$(printf 'Walls.lean\nsecret')" ] && [ ! -e "$planted" ] || { echo "a source wrote outside its walls" >&2; exit 1; }
echo "a source tried $ways ways out while Lean compiled it: all of them are shut"
