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

echo "==> The model is valid typeDiagram and frames as tdbin [MODEL-SOURCE]"
npx --yes typediagram@0.14.0 verify docs/models/mutation.td

echo "==> Shell, Python, workflows"
tool shellcheck-py==0.12.0.1 shellcheck scripts/*.sh
tool ruff==0.17.7 ruff check scripts/*.py
tool ruff==0.17.7 ruff format --check scripts/*.py
tool actionlint-py==1.7.12.24 actionlint
unpinned=$(grep -rnE 'uses: [^./]' .github | grep -vE '@[0-9a-f]{40} # ' || true)
[ -z "$unpinned" ] || { echo "pin each action to a commit SHA with its version in a comment:"; echo "$unpinned"; exit 1; }
