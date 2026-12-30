#!/usr/bin/env bash
# [PROVER-BINARY] Packs the ready-built Lean check for a release: mutantkit-crush-<version>-<platform>.tar.gz, its SHA-256 beside it.
#   scripts/release-crusher.sh <folder>
# What was packed is unpacked and tried before anybody gets it: `x = x` has to be refused, and an honest theorem has to pass.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$1"
out=$(cd "$1" && pwd)
version=$(sed -n 's/^version = "\([^"]*\)"$/\1/p' "$here/src/osprey/packages/engine/osprey.toml" | head -n 1)
name=mutantkit-crush-$version-$(uname -s | tr '[:upper:]' '[:lower:]')-$(uname -m)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
kit=$work/pack/$name
"$here/scripts/build-crusher.sh" "$kit"
cp "$here/scripts/crush.sh" "$here/scripts/crush-events.py" "$here/scripts/rebuild.sh" "$here/scripts/judge-list.sh" "$here/LICENSE" "$here/NOTICE.md" "$kit/"
echo "$version" > "$kit/VERSION"
# The tar of macOS knows neither --sort nor --mtime.
case "$(uname -s)" in
  Darwin) (cd "$work/pack" && find "$name" -exec touch -h -t 197001010000 {} + && find "$name" | LC_ALL=C sort | COPYFILE_DISABLE=1 tar --no-xattrs --uid 0 --gid 0 --no-recursion -cf - -T -) ;;
  *) tar -C "$work/pack" --sort=name --owner=0 --group=0 --numeric-owner --mtime=@0 -cf - "$name" ;;
esac | gzip -n > "$out/$name.tar.gz"
(cd "$out" && shasum -a 256 "$name.tar.gz" > "$name.tar.gz.sha256")

mkdir "$work/try"
tar -C "$work/try" -xzf "$out/$name.tar.gz"
lean=$("$here/scripts/pinned-lean.sh")
case "$lean" in */*) PATH=$(dirname "$lean"):$PATH ;; esac
cd "$work/try"
crush() { LEAN_PATH=$work/try "$work/try/$name/crush.sh" "$@"; }
# PLANTED FAKE, MADE HERE AND DELETED: says_nothing is x = x.
printf 'def planted (x : Nat) : Nat := if x < 10 then 10 else x\ntheorem says_what_it_answers (x : Nat) : planted x = max x 10 := by unfold planted; split <;> omega\n' > honest.lean
{ cat honest.lean; echo 'theorem says_nothing (x : Nat) : planted x = planted x := rfl'; } > fake.lean
for module in honest fake; do lean -o "$module.olean" "$module.lean" > /dev/null; done
crush honest honest --events "$work/try/honest.jsonl" > honest.out || { cat honest.out; echo "the packed check refuses an honest theorem" >&2; exit 1; }
grep -q '"RunFinished"' "$work/try/honest.jsonl" || { echo "the packed check did not write --events JSONL" >&2; exit 1; }
if crush fake fake > fake.out; then echo "the packed check passes x = x" >&2; exit 1; fi
grep -q '^PROOF'$'\t''says_nothing'$'\t''.*stays true for useless code' fake.out || { cat fake.out; echo "the packed check does not refuse x = x by name" >&2; exit 1; }
echo "$out/$name.tar.gz"
