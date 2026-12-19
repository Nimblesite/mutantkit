# MutantKit: a generic mutation testing framework, written in Osprey. Every target is tooling and starts with `_`.
# CI runs the same targets in its three phases [CI-PHASES].
SHELL = bash
.DEFAULT_GOAL = _help

.PHONY: _help _lint _proofs _models _build _test_rust _test_osprey _test_roundtrip _coverage _ci

## _help: List the targets.
_help:
	@grep -hE '^## ' Makefile | sed 's/^## //'

## _lint: Links, spec IDs, model, neutrality, pins, duplication, shell, Python and workflows.
_lint:
	scripts/lint.sh

## _proofs: Phase 1. Every theorem in proofs/ checked by the pinned Lean; a false one must be refused [PROOF-ENGINE].
_proofs:
	scripts/check-proofs.sh

## _models: Regenerate the Osprey and Rust model code from docs/models/mutation.td [MODEL-SOURCE].
_models:
	scripts/models.sh

## _build: Phase 1. Rust under clippy with every warning an error; each Osprey package type-checked on the pinned compiler.
_build:
	scripts/ci-step.sh build

## _test_rust: Phase 2. Rust tests with line coverage into target/coverage/rust.lcov. Needs cargo-llvm-cov.
_test_rust:
	scripts/ci-step.sh test-rust

## _test_osprey: Phase 2. Each Osprey package's tests with line coverage into target/coverage/osprey-<package>.json.
_test_osprey:
	scripts/ci-step.sh test-osprey

## _test_roundtrip: Phase 2. Cross-language Rust <-> Osprey JSON + tdbin round-trip [PROTOCOL-MESSAGES].
_test_roundtrip:
	scripts/ci-step.sh test-roundtrip

## _coverage: Phase 3. Coverage never falls below coverage-floors.json.
_coverage:
	scripts/ci-step.sh coverage

## _ci: Everything CI runs, in order.
_ci: _lint _proofs _build _test_rust _test_osprey _test_roundtrip _coverage
