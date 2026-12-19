# MutantKit: a generic mutation testing framework, written in Osprey. Every target is tooling and starts with `_`.
# CI runs the same targets in its three phases [CI-PHASES].
SHELL = bash
.DEFAULT_GOAL = _help
RUST = src/toolchain
OSPREY_PACKAGES = src/osprey/packages/model
OSPREY_TESTS = src/osprey/packages/model/tests
COVERAGE = target/coverage

.PHONY: _help _lint _models _build _test_rust _test_osprey _test_roundtrip _coverage _ci

## _help: List the targets.
_help:
	@grep -hE '^## ' Makefile | sed 's/^## //'

## _lint: Links, spec IDs, model, shell, Python and workflows. Needs python3, node and uv.
_lint:
	scripts/lint.sh

## _models: Regenerate the Osprey and Rust model code from docs/models/mutation.td [MODEL-SOURCE].
_models:
	scripts/models.sh

## _build: Phase 1. Rust under clippy with every warning an error; each Osprey package type-checked on the pinned compiler.
_build:
	cd $(RUST) && cargo clippy --locked --all-targets -- -D warnings
	osprey=$$(scripts/osprey-compiler.sh) && for p in $(OSPREY_PACKAGES); do "$$osprey" "$$p" --warnings-as-errors; done

## _test_rust: Phase 2. Rust tests with line coverage into target/coverage/rust.lcov. Needs cargo-llvm-cov.
_test_rust:
	mkdir -p $(COVERAGE)
	cd $(RUST) && cargo llvm-cov --locked --lcov --output-path $(CURDIR)/$(COVERAGE)/rust.lcov

## _test_osprey: Phase 2. Osprey tests with line coverage into target/coverage/osprey.json.
_test_osprey:
	mkdir -p $(COVERAGE)
	osprey=$$(scripts/osprey-compiler.sh) && "$$osprey" test $(OSPREY_TESTS) --coverage-json $(COVERAGE)/osprey.json

## _test_roundtrip: Phase 2. Every message crosses Rust -> Osprey -> Rust as JSON and tdbin, unchanged [PROTOCOL-MESSAGES].
_test_roundtrip:
	scripts/test-model-roundtrip.sh

## _coverage: Phase 3. Coverage never falls below coverage-floors.json.
_coverage:
	python3 scripts/coverage-gate.py coverage-floors.json $(COVERAGE)/rust.lcov $(COVERAGE)/osprey.json

## _ci: Everything CI runs, in order.
_ci: _lint _build _test_rust _test_osprey _test_roundtrip _coverage
