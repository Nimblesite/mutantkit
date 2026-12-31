#!/usr/bin/env bash
# [RELEASE-PACKAGE] Packs the programs for this platform: mutantkit-<version>-<platform>.tar.gz in <folder>.
#   scripts/package.sh <folder>
# What was packed is unpacked and tried before anybody gets it: each program says its version, and a run on the Python
# fixture finds exactly the survivors that the fixture lists. The C generator needs the user's own libclang, so it isn't packed.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$1"
out=$(cd "$1" && pwd)
cd "$here"
exe=
case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) platform=darwin-arm64 ;;
  Linux-x86_64) platform=linux-x64 ;;
  MINGW*-x86_64 | MSYS*-x86_64 | CYGWIN*-x86_64) platform=win32-x64 exe=.exe ;;
  *) echo "no package for $(uname -s)-$(uname -m)" >&2; exit 1 ;;
esac
version=$(sed -n 's/^version = "\([^"]*\)"$/\1/p' src/osprey/packages/engine/osprey.toml)
name=mutantkit-$version-$platform
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
osprey=$(scripts/osprey-compiler.sh)
programs="engine:mutantkit generator-python:mutantkit-python generator-osprey:mutantkit-ospreyast generator-antt:mutantkit-antt"
mkdir -p "$work/pack/$name" "$work/try"
for program in $programs; do
  "$osprey" build "src/osprey/packages/${program%%:*}/cli" --memory=arc --warnings-as-errors -o "$work/pack/$name/${program##*:}$exe"
done
cp LICENSE NOTICE.md "$work/pack/$name/"
# Windows loads a program's DLLs from its own folder first, so the MinGW runtime the programs link goes beside them.
[ -z "$exe" ] || for f in "$work/pack/$name"/*.exe; do ldd "$f"; done | awk '$3 ~ /\/ucrt64\// { print $3 }' | LC_ALL=C sort -u |
  while read -r dll; do cp -- "$dll" "$work/pack/$name/"; done
tar -czf "$out/$name.tar.gz" -C "$work/pack" "$name"

tar -xzf "$out/$name.tar.gz" -C "$work/try"
bin=$work/try/$name
for program in $programs; do
  says=$("$bin/${program##*:}$exe" --version | tr -d '\r')
  [ "$says" = "${program##*:} $version" ] || { echo "${program##*:} --version says '$says', not $version [CLI-VERSION]" >&2; exit 1; }
done
fixture=$here/tests/fixtures/conform/python
"$bin/mutantkit$exe" run "$fixture/project" "$work/run" python .py --exclude 'test_*.py' --generator "$bin/mutantkit-python$exe" \
  --build python3 -I -m py_compile calc.py test_calc.py --test sh test.sh > "$work/run.out" || { cat "$work/run.out" >&2; exit 1; }
tr -d '\r' < "$work/run.out" | sed -n 's/^  SURVIVED \(.*\)$/\1/p' | LC_ALL=C sort | diff "$fixture/survivors.txt" - ||
  { echo "the packed programs find other survivors than the fixture lists" >&2; exit 1; }
echo "$out/$name.tar.gz"
