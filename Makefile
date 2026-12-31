# MutantKit: a generic mutation testing framework, written in Osprey. Every target is tooling and starts with `_`, except `website`.
# CI runs the same targets in its three phases [CI-PHASES].
SHELL = bash
.DEFAULT_GOAL = _help

.PHONY: _help _lint _proofs _models _build _test_osprey _test_roundtrip _package _site website _coverage _ci

## _help: List the targets.
_help:
	@grep -hE '^## ' Makefile | sed 's/^## //'

## _lint: Links, spec IDs, model, neutrality, Rust ban, pins, duplication, shell, Python and workflows.
_lint:
	scripts/lint.sh

## _proofs: Phase 1. Every theorem in proofs/ checked by the pinned Lean; a false one must be refused [PROOF-ENGINE]. Then the Lean check on real withdrawn proofs [PROVER-EMPTY]. Then the corpus of planted fakes, every fake and attack that Osprey's score tool refused [PROVER-SOURCE], and each check turned off in turn [PROVER-CHECKS-OFF]. Then the release archive, packed and tried [PROVER-BINARY]. PART=theorems, a proof module, PlantedA to PlantedE, FakesA, FakesB, ChecksOff or release runs that part alone.
_proofs:
	$(if $(filter-out theorems,$(PART)),,scripts/check-proofs.sh)
	$(if $(filter theorems ChecksOff Fakes% release Planted%,$(PART)),,scripts/check-crusher.sh $(PART))
	$(if $(filter-out Planted%,$(PART)),,scripts/check-planted.sh $(PLANTED))
	$(if $(filter-out FakesA,$(PART)),,scripts/check-walls.sh)
	$(if $(filter-out FakesA,$(PART)),,SHARE=0/2 scripts/check-fakes.sh)
	$(if $(filter-out FakesA,$(PART)),,scripts/check-answers.sh)
	$(if $(filter-out FakesB,$(PART)),,SHARE=1/2 scripts/check-fakes.sh)
	$(if $(filter-out FakesB,$(PART)),,FIRST=yes scripts/check-fakes.sh HiddenProofs Named RulesProofs TwinsProofs EmittedCrashes)
	$(if $(filter-out ChecksOff,$(PART)),,scripts/check-checks-off.sh)
	$(if $(filter-out release,$(PART)),,scripts/release-crusher.sh target/release)

# The planted files of one part, or of every part.
PLANTED = $(filter-out %Code,$(basename $(notdir $(wildcard tests/crusher/planted/$(or $(PART),Planted)*.lean))))

## _models: Regenerate the Osprey model code from docs/models/mutation.td [MODEL-SOURCE].
_models:
	scripts/models.sh

## _build: Phase 1. Each Osprey package type-checked with warnings as errors and fmt-checked on the pinned compiler.
_build:
	scripts/ci-step.sh build

## _test_osprey: Phase 2. Each Osprey package's tests with line coverage into target/coverage/osprey-<package>.json.
_test_osprey:
	scripts/ci-step.sh test-osprey

## _test_roundtrip: Phase 2. Osprey model round-trip, CLI safety, and Python/Osprey conformance suites [PROTOCOL-MESSAGES].
_test_roundtrip:
	scripts/ci-step.sh test-roundtrip

## _coverage: Phase 3. Coverage never falls below coverage-floors.json.
_coverage:
	scripts/ci-step.sh coverage

## _package: Phase 2. The programs a release carries for this platform, packed, unpacked and tried [RELEASE-PACKAGE].
_package:
	scripts/package.sh target/package

## _site: The website, put together in target/site [RELEASE-WEBSITE].
_site:
	rm -rf target/site
	scripts/site.sh target/site

## website: Build the website and open it in the browser.
website: _site
	python3 -m webbrowser "file://$(CURDIR)/target/site/index.html"

## _ci: Everything CI runs, in order.
_ci: _lint _proofs _build _test_osprey _test_roundtrip _package _coverage
