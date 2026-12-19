# MutantKit: a generic mutation testing framework, written in Osprey. Specs and plans only so far; every target is
# tooling and starts with `_`.
SHELL = bash
.DEFAULT_GOAL = _help

.PHONY: _help _lint _ci

## _help: List the targets.
_help:
	@grep -hE '^## ' Makefile | sed 's/^## //'

## _lint: Links, spec IDs, shell, Python and workflows. Needs python3 and uv.
_lint:
	scripts/lint.sh

## _ci: Everything CI runs. Lint only until code lands (docs/plans/framework.md).
_ci: _lint
