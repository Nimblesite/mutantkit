#!/usr/bin/env bash
# [CI-LINT] Every check there is until code lands; any finding fails. Tools run at pinned versions through uvx, so a
# laptop and CI agree.
set -euo pipefail
cd "$(dirname "$0")/.."

tool() { uvx --quiet --from "$1" "${@:2}"; }
tracked() { git ls-files -co --exclude-standard -- "$@"; }

echo "==> No build output in git [REPO-NO-ARTIFACTS]"
bad=$(git ls-files -ci --exclude-standard; tracked '*.wasm' '*.o' '*.a' '*.so' '*.dylib' '*.dll' '*.exe' '*.ll' '*.zip' '*.gz')
[ -z "$bad" ] || { echo "$bad"; exit 1; }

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
fails() { printf '%s\n' "$2" > "$cases/$1"; ! python3 scripts/check-neutral.py "$cases/$1" > /dev/null || { echo "check-neutral passed $1: $2"; exit 1; }; }
passes() { printf '%s\n' "$2" > "$cases/$1"; python3 scripts/check-neutral.py "$cases/$1" > /dev/null || { echo "check-neutral failed $1: $2"; exit 1; }; }
fails type.td 'type DartMutant { x: Int }'
fails field.td 'type Run { jest_config: String }'
fails pair.td 'type TreeSitterNode { x: Int }'
fails upper.td 'union Lang { PYTHON {} }'
fails ext.md 'neutral'
fails code.ospml 'let runner = "pytest" // neutral'
passes note.ospml 'let x = 1 // the dart pack'
passes comment.td 'type Mutant { x: Int } # a dart or osprey example'
passes substring.td 'type Updated { pitfall: Int, cargoes: Int }'

echo "==> Editor colours come from the design system (docs/design/mutantkit.css)"
stray=$(grep -oiE '#[0-9a-f]{6}' .vscode/settings.json | sort -u | while read -r hex; do grep -qi "$hex" docs/design/mutantkit.css || echo "$hex"; done)
[ -z "$stray" ] || { echo ".vscode/settings.json colours not in docs/design/mutantkit.css: $stray"; exit 1; }

echo "==> The model is valid typeDiagram, frames as tdbin, and its generated code is current [MODEL-SOURCE]"
npx --yes typediagram@0.14.0 verify docs/models/mutation.td
scripts/models.sh --check

echo "==> Shell, Python, workflows"
tool shellcheck-py==0.12.0.1 shellcheck scripts/*.sh
tool ruff==0.17.8 ruff check scripts/*.py
tool ruff==0.17.8 ruff format --check scripts/*.py
tool actionlint-py==1.7.12.25 actionlint
unpinned=$(grep -rnE 'uses: [^./]' .github | grep -vE '@[0-9a-f]{40} # ' || true)
[ -z "$unpinned" ] || { echo "pin each action to a commit SHA with its version in a comment:"; echo "$unpinned"; exit 1; }
