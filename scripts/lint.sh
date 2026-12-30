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

echo "==> A release tag must be the version every build reports [RELEASE-VERSION]"
version=$(sed -n 's/^version = "\([^"]*\)"$/\1/p' src/osprey/packages/engine/osprey.toml | head -n 1)
scripts/release-version.sh "v$version" > /dev/null
! scripts/release-version.sh "v$version.1" > /dev/null || { echo "release-version.sh accepted a tag beside the version"; exit 1; }
printf '[package]\nname = "@mutantkit/test"\n' > "$cases/noversion.toml"
! scripts/release-version.sh "v" "$cases/noversion.toml" > /dev/null || { echo "release-version.sh accepted a manifest with no version"; exit 1; }
for manifest in src/osprey/packages/*/osprey.toml; do
  scripts/release-version.sh "v$version" "$manifest" > /dev/null
done
grep -qxF "engineVersion () = \"$version\"" src/osprey/packages/engine/src/run.ospml || { echo "engineVersion () does not match $version [RELEASE-VERSION]"; exit 1; }
for gen_ops in src/osprey/packages/generator-*/src/operators.ospml; do
  [ "$gen_ops" = "src/osprey/packages/generator-shared/src/operators.ospml" ] && continue
  grep -qxF "generatorVersion () = \"$version\"" "$gen_ops" || { echo "$gen_ops generatorVersion () does not match $version [RELEASE-VERSION]"; exit 1; }
done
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
