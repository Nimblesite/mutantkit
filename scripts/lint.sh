#!/usr/bin/env bash
# [CI-LINT] Every check there is; any finding fails. Tools run at pinned versions through uvx, so a laptop and CI agree.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
. scripts/pins

tool() { uvx --quiet --from "$1" "${@:2}"; }
tracked() { git ls-files -co --exclude-standard -- "$@"; }

echo "==> No build output in git [REPO-NO-ARTIFACTS]"
bad=$(git ls-files -ci --exclude-standard; tracked '*.wasm' '*.o' '*.a' '*.so' '*.dylib' '*.dll' '*.exe' '*.ll' '*.zip' '*.gz')
[ -z "$bad" ] || { echo "$bad"; exit 1; }

echo "==> No Rust in this repository [ARCH-OSPREY-ONLY]"
rust_files=$(tracked '*.rs' 'Cargo.toml' '*/Cargo.toml' 'Cargo.lock' '*/Cargo.lock')
[ -z "$rust_files" ] || { echo "Rust is banned in MutantKit [ARCH-OSPREY-ONLY]:"; echo "$rust_files"; exit 1; }

echo "==> One copy of each skill and rule: .claude links to .agents"
for skill in .agents/skills/*/; do
  name=$(basename "$skill")
  [ -f ".claude/skills/$name/SKILL.md" ] && [ -L ".claude/skills/$name" ] || { echo ".claude/skills/$name must link to ../../.agents/skills/$name"; exit 1; }
done
for link in .claude/skills/*; do
  [ -d ".agents/skills/$(basename "$link")" ] || { echo "$link has no skill in .agents/skills"; exit 1; }
done
[ -L .claude/rules ] || { echo ".claude/rules must link to ../.agents/rules"; exit 1; }

echo "==> Links and spec IDs"
python3 scripts/check-links.py
python3 scripts/check-spec-ids.py

echo "==> The model and engine name no language or test tool [ARCH-ROLES]"
python3 scripts/check-neutral.py
cases=$(mktemp -d)
trap 'rm -rf "$cases"' EXIT

echo "==> The source says 0.0.0-dev, and a stamp writes a tag into every carrier or into none [RELEASE-VERSION]"
scripts/stamp-version.py --check
stamp=$cases/stamp
mkdir "$stamp"
git ls-files -co --exclude-standard -- shipwright.json 'src/osprey/packages/*/osprey.toml' 'src/osprey/packages/*/src/*.ospml' scripts/crush-events.py | tar -cf - -T - | tar -xf - -C "$stamp"
for tag in 9.8.7 v9.8 v9.8.7-rc1 'v9.8.7"' ''; do ! scripts/stamp-version.py "$tag" "$stamp" > /dev/null 2>&1 || { echo "stamp-version.py accepted the tag '$tag'"; exit 1; }; done
scripts/stamp-version.py v9.8.7 "$stamp"
! grep -rn '0\.0\.0-dev' "$stamp" || { echo "a stamp left a version behind"; exit 1; }
[ "$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["product"]["version"])' "$stamp/shipwright.json")" = 9.8.7 ] || { echo "shipwright.json was not stamped"; exit 1; }
! scripts/stamp-version.py v9.8.8 "$stamp" > /dev/null 2>&1 || { echo "stamp-version.py stamped a stamped tree"; exit 1; }

echo "==> A share of the fakes is i/n with i below n, or nothing runs [PROVER-SOURCE]"
for share in 2/2 1/0 x 1 -1/2 '0/2 '; do SHARE=$share scripts/check-fakes.sh > /dev/null 2>&1 && { echo "check-fakes.sh took SHARE=$share"; exit 1; } || [ $? = 2 ] || { echo "check-fakes.sh failed on SHARE=$share for another reason"; exit 1; }; done

echo "==> The Homebrew formula and the Scoop manifest name each archive of SHA256SUMS with its own checksum, or fail [RELEASE-HOMEBREW] [RELEASE-SCOOP]"
mac=$(printf 'a%.0s' {1..64}) linux=$(printf 'b%.0s' {1..64}) windows=$(printf 'c%.0s' {1..64})
printf '%s  mutantkit-9.8.7-darwin-arm64.tar.gz\n%s  mutantkit-9.8.7-linux-x64.tar.gz\n%s  mutantkit-9.8.7-win32-x64.tar.gz\n' "$mac" "$linux" "$windows" > "$cases/sums"
formula=$(scripts/package-manifest.sh homebrew v9.8.7 "$cases/sums")
for pair in "darwin-arm64 $mac" "linux-x64 $linux"; do
  grep -qF "sha256 \"${pair#* }\"" <<< "$(grep -A1 "download/v9.8.7/mutantkit-9.8.7-${pair% *}.tar.gz\"" <<< "$formula")" || { echo "the formula has the wrong checksum for ${pair% *}"; exit 1; }
done
grep -qF '%w[mutantkit mutantkit-python mutantkit-ospreyast mutantkit-antt]' <<< "$formula" || { echo "the formula does not test every program"; exit 1; }
scoop=$(scripts/package-manifest.sh scoop v9.8.7 "$cases/sums")
python3 -c '
import json, sys
m = json.loads(sys.argv[1]); a = m["architecture"]["64bit"]
assert m["version"] == "9.8.7", m
assert a["url"] == "https://github.com/Nimblesite/mutantkit/releases/download/v9.8.7/mutantkit-9.8.7-win32-x64.tar.gz", a
assert a["hash"] == sys.argv[2] and a["extract_dir"] == "mutantkit-9.8.7-win32-x64", a
assert m["bin"] == ["mutantkit.exe", "mutantkit-python.exe", "mutantkit-ospreyast.exe", "mutantkit-antt.exe"], m
' "$scoop" "$windows" || { echo "the Scoop manifest is wrong"; exit 1; }
head -1 "$cases/sums" > "$cases/sums-one"
cat "$cases/sums" "$cases/sums" > "$cases/sums-twice"
for kind in homebrew scoop; do
  for sums in sums-one sums-twice; do ! scripts/package-manifest.sh $kind v9.8.7 "$cases/$sums" > /dev/null 2>&1 || { echo "package-manifest.sh $kind accepted $sums"; exit 1; }; done
  ! scripts/package-manifest.sh $kind 9.8.7 "$cases/sums" > /dev/null 2>&1 || { echo "package-manifest.sh $kind accepted a tag without v"; exit 1; }
done
! scripts/package-manifest.sh winget v9.8.7 "$cases/sums" > /dev/null 2>&1 || { echo "package-manifest.sh accepted an unknown package manager"; exit 1; }
fails() { printf '%s\n' "$2" > "$cases/$1"; ! python3 scripts/check-neutral.py "$cases/$1" > /dev/null || { echo "check-neutral passed $1: $2"; exit 1; }; }
passes() { printf '%s\n' "$2" > "$cases/$1"; python3 scripts/check-neutral.py "$cases/$1" > /dev/null || { echo "check-neutral failed $1: $2"; exit 1; }; }
fails type.td 'type DartMutant { x: Int }'
fails field.td 'type Run { jest_config: String }'
fails pair.td 'type TreeSitterNode { x: Int }'
fails upper.td 'union Lang { PYTHON {} }'
fails ext.md 'neutral'
fails code.ospml 'let runner = "pytest" // neutral'
passes note.ospml 'let x = 1 // the dart generator'
passes comment.td 'type Mutant { x: Int } # a dart or osprey example'
passes substring.td 'type Updated { pitfall: Int, cargoes: Int }'

echo "==> The coverage gate fails below a floor [CI-PHASES]"
printf '{"files":{"packages/p/src/a.osp":{"lines":{"1":2,"2":0,"3":1,"4":0}},"packages/p/tests/t.osp":{"lines":{"1":0,"2":0,"3":0,"4":0}}}}' > "$cases/osprey.json"
gate() { printf '{"osprey": %s}' "$1" > "$cases/floors.json"; python3 scripts/coverage-gate.py "$cases/floors.json" "$cases/osprey.json" > /dev/null; }
gate 50 || { echo "coverage gate failed at its floor (osprey 50%), or counted a test file as product code"; exit 1; }
! gate 75 || { echo "coverage gate passed osprey 50% under a 75% floor"; exit 1; }
printf '{"files":{"packages/p/src/a.osp":{"lines":{"1":0,"2":1,"3":0,"4":5}},"packages/p/src/b.osp":{"lines":{"1":0}}}}' > "$cases/osprey-2.json"
gate2() { printf '{"osprey": %s}' "$1" > "$cases/floors.json"; python3 scripts/coverage-gate.py "$cases/floors.json" "$cases/osprey.json" "$cases/osprey-2.json" > /dev/null; }
gate2 80 || { echo "coverage gate did not merge two Osprey reports to 80%"; exit 1; }
! gate2 80.01 || { echo "coverage gate passed merged Osprey 80% under an 80.01% floor"; exit 1; }
printf '{"osprey": 0}' > "$cases/floors-zero.json"
printf '{"files":{"packages/p/tests/t.osp":{"lines":{"1":1}}}}' > "$cases/osprey-no-prod.json"
! python3 scripts/coverage-gate.py "$cases/floors-zero.json" "$cases/osprey-no-prod.json" > /dev/null || { echo "coverage gate passed when 0 Osprey product files matched"; exit 1; }
printf '{"files":{"src\\\\osprey\\\\packages\\\\engine\\\\src\\\\run.ospml":{"lines":{"1":0,"2":0}}}}' > "$cases/osprey-win.json"
printf '{"osprey": 100}' > "$cases/floors-100.json"
! python3 scripts/coverage-gate.py "$cases/floors-100.json" "$cases/osprey-win.json" > /dev/null || { echo "coverage gate passed 0%-covered Windows path"; exit 1; }
printf '{"files":{"packages/engine/src/a.ospml":{"lines":{"1":1,"2":1}},"packages/engine/cli/main.ospml":{"lines":{"1":0,"2":0}}}}' > "$cases/osprey-cli.json"
! python3 scripts/coverage-gate.py "$cases/floors-100.json" "$cases/osprey-cli.json" > /dev/null || { echo "coverage gate excluded packages/engine/cli/main.ospml"; exit 1; }
printf '{"osprey": 50}' > "$cases/floors-50.json"
python3 scripts/coverage-gate.py "$cases/floors-50.json" "$cases/osprey-cli.json" > /dev/null || { echo "coverage gate did not count packages/engine/cli/main.ospml at 50%"; exit 1; }

echo "==> Editor colours come from the design system (docs/design/mutantkit.css)"
stray=$(grep -oiE '#[0-9a-f]{6}' .vscode/settings.json | sort -u | while read -r hex; do grep -qi "$hex" docs/design/mutantkit.css || echo "$hex"; done)
[ -z "$stray" ] || { echo ".vscode/settings.json colours not in docs/design/mutantkit.css: $stray"; exit 1; }

echo "==> CI skips the builds, tests and proofs for a change to the website alone [CI-PHASES]"
scope() { [ "$(printf %b "$2" | scripts/ci-scope.sh)" = "code=$1" ] || { echo "ci-scope.sh does not say code=$1 for: $2"; exit 1; }; }
scope false 'site/index.html\n'
scope false 'site/index.html\nsite/crush.mp4\n'
for changed in '' 'site/index.html\nMakefile\n' 'src/site/a.ospml\n' 'sites/a\n' 'scripts/site.sh\nsite/a\n'; do scope true "$changed"; done

echo "==> The website is whole, and a lost page, file or heading fails it [RELEASE-WEBSITE]"
scripts/site.sh target/site-lint/good
for link in gone.html index.html#gone '#gone'; do
  cp -R target/site-lint/good target/site-lint/bad
  echo "<a href=\"$link\">" >> target/site-lint/bad/guide.html
  ! python3 scripts/check-links.py target/site-lint/bad > /dev/null || { echo "the website passed with a link to $link"; exit 1; }
  rm -rf target/site-lint/bad
done
rm -rf target/site-lint

echo "==> The model is valid typeDiagram, frames as tdbin, and its generated code is current [MODEL-SOURCE]"
npx --yes "typediagram@$TYPEDIAGRAM_VERSION" verify docs/models/mutation.td
scripts/models.sh --check
grep -v '^# Model version:' docs/models/mutation.td > "$cases/unversioned.td"
! scripts/models.sh --model "$cases/unversioned.td" --out "$cases/gen" 2> /dev/null || { echo "gen-models accepted a model with no version [PROTOCOL-VERSION]"; exit 1; }
mkdir -p "$cases/stale"
! scripts/models.sh --check --out "$cases/stale" > /dev/null 2>&1 || { echo "models.sh --check passed on missing generated files"; exit 1; }
scripts/models.sh --out "$cases/stale" > /dev/null
printf '\n// drift\n' >> "$cases/stale/src/osprey/packages/model/src/types.ospml"
! scripts/models.sh --check --out "$cases/stale" > /dev/null 2>&1 || { echo "models.sh --check passed on drifted generated file"; exit 1; }

echo "==> A pinned download is refused unless its SHA-256 matches"
mkdir "$cases/pkg" && echo tool > "$cases/pkg/tool" && tar -czf "$cases/pkg.tar.gz" -C "$cases/pkg" tool
pkg_sha=$(python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$cases/pkg.tar.gz")
! scripts/fetch-pinned.sh "file://$cases/pkg.tar.gz" "${pkg_sha//?/0}" "$cases/bad" 2> /dev/null || { echo "fetch-pinned accepted a wrong SHA-256"; exit 1; }
[ ! -e "$cases/bad" ] || { echo "fetch-pinned unpacked an archive it refused"; exit 1; }
scripts/fetch-pinned.sh "file://$cases/pkg.tar.gz" "$pkg_sha" "$cases/good" && [ "$(cat "$cases/good/tool")" = tool ] || { echo "fetch-pinned refused its pinned archive"; exit 1; }

echo "==> Duplication under the .deslop.toml ceiling (https://deslop.live/docs/for-ai/)"
case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) deslop_platform=macos-arm64 deslop_sha=$DESLOP_SHA256_MACOS_ARM64 ;;
  Linux-x86_64) deslop_platform=linux-x64 deslop_sha=$DESLOP_SHA256_LINUX_X64 ;;
  *) echo "no deslop pinned for $(uname -s)-$(uname -m)"; exit 1 ;;
esac
deslop_dir="${MUTANTKIT_TOOL_CACHE:-$HOME/.cache/mutantkit}/deslop-$DESLOP_VERSION-$deslop_platform"
scripts/fetch-pinned.sh "https://github.com/Nimblesite/Deslop/releases/download/v$DESLOP_VERSION/deslop-$DESLOP_VERSION-$deslop_platform.tar.gz" "$deslop_sha" "$deslop_dir"
"$deslop_dir/deslop-$DESLOP_VERSION-$deslop_platform/deslop" . --nohtml --nojson --output "$cases/deslop" > /dev/null 2>&1 || { cat "$cases/deslop.txt"; exit 1; }
head -2 "$cases/deslop.txt"

echo "==> Pinned mutation-testing-elements schema matches its SHA-256 and rejects invalid reports [REPORT-ELEMENTS]"
elements_schema=tests/conformance/mutation-testing-report-schema.json
elements_sha=$(python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$elements_schema")
[ "$elements_sha" = "$ELEMENTS_SCHEMA_SHA256" ] || { echo "$elements_schema SHA-256 is $elements_sha, expected $ELEMENTS_SCHEMA_SHA256"; exit 1; }
printf '{"schemaVersion":"2","thresholds":{"high":80,"low":60},"files":{}}\n' > "$cases/elements-ok.json"
printf '{"schemaVersion":"2","thresholds":{"high":80,"low":60},"files":{"a":{"language":"x","source":"x","mutants":[{"id":"1","mutatorName":"m","location":{"start":{"line":1,"column":1},"end":{"line":1,"column":2}},"status":"BogusStatus"}]}}}\n' > "$cases/elements-bad-status.json"
printf '{"thresholds":{"high":80,"low":60},"files":{}}\n' > "$cases/elements-no-version.json"
tool "check-jsonschema==$CHECK_JSONSCHEMA_VERSION" check-jsonschema --schemafile "$elements_schema" "$cases/elements-ok.json" > /dev/null
! tool "check-jsonschema==$CHECK_JSONSCHEMA_VERSION" check-jsonschema --schemafile "$elements_schema" "$cases/elements-bad-status.json" > /dev/null 2>&1 || { echo "elements schema accepted an invalid status"; exit 1; }
! tool "check-jsonschema==$CHECK_JSONSCHEMA_VERSION" check-jsonschema --schemafile "$elements_schema" "$cases/elements-no-version.json" > /dev/null 2>&1 || { echo "elements schema accepted a report missing schemaVersion"; exit 1; }

echo "==> The manual start of a release tags one good commit and refuses every other [RELEASE-DISPATCH]"
scripts/tag-release.test.sh

echo "==> Shell, Python, workflows"
tool "shellcheck-py==$SHELLCHECK_PY_VERSION" shellcheck scripts/*.sh
tool "ruff==$RUFF_VERSION" ruff check scripts/*.py
tool "ruff==$RUFF_VERSION" ruff format --check scripts/*.py
tool "actionlint-py==$ACTIONLINT_PY_VERSION" actionlint
unpinned=$(grep -rnE 'uses: [^./]' .github | grep -vE '@[0-9a-f]{40} # ' || true)
[ -z "$unpinned" ] || { echo "pin each action to a commit SHA with its version in a comment:"; echo "$unpinned"; exit 1; }
