# MutantKit: a generic mutation testing framework, written in Osprey. Specs and plans only so far; every target is
# tooling and starts with `_`.
SHELL = bash
.DEFAULT_GOAL = _help

.PHONY: _help _lint _models _ci

## _help: List the targets.
_help:
	@grep -hE '^## ' Makefile | sed 's/^## //'

## _lint: Links, spec IDs, shell, Python and workflows. Needs python3 and uv.
_lint:
	scripts/lint.sh

## _models: Regenerate the Osprey and Rust model code from docs/models/mutation.td [MODEL-SOURCE].
_models:
	scripts/models.sh

## _ci: Everything CI runs. Lint only until code lands (docs/plans/framework.md).
_ci: _lint
