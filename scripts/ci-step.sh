#!/usr/bin/env bash
# [CI-PHASES] Build, test and coverage steps shared by Makefile and CI across Linux, macOS and Windows.
set -euo pipefail
cd "$(dirname "$0")/.."

rust_dir=src/toolchain
osprey_packages=(src/osprey/packages/model src/osprey/packages/parser-osprey-ml src/osprey/packages/engine src/osprey/packages/generator-osprey src/osprey/packages/generator-python)
coverage_dir=target/coverage

py() {
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys' >/dev/null 2>&1; then
    python3 "$@"
  else
    python "$@"
  fi
}

case "${1:-}" in
  build)
    (cd "$rust_dir" && cargo clippy --locked --all-targets -- -D warnings)
    osprey=$(scripts/osprey-compiler.sh)
    for p in src/osprey/packages/generator-shared "${osprey_packages[@]}" src/osprey/packages/engine/cli src/osprey/packages/generator-osprey/cli src/osprey/packages/generator-python/cli; do "$osprey" "$p" --warnings-as-errors; done
    "$osprey" fmt --check src/osprey/packages/parser-osprey-ml src/osprey/packages/engine src/osprey/packages/generator-shared src/osprey/packages/generator-osprey src/osprey/packages/generator-python
    ;;
  test-rust)
    mkdir -p "$coverage_dir"
    (cd "$rust_dir" && cargo llvm-cov --locked --lcov --output-path "../../$coverage_dir/rust.lcov")
    ;;
  test-osprey)
    mkdir -p "$coverage_dir"
    osprey=$(scripts/osprey-compiler.sh)
    MUTANTKIT_OSPREY="$osprey"
    export MUTANTKIT_OSPREY
    # `mutantkit run` tests start real processes under the helper that kills them [RUNNER-COMMAND-EXEC].
    (cd "$rust_dir" && cargo build --locked --quiet -p mutantkit-exec)
    MUTANTKIT_EXEC="$PWD/$rust_dir/target/debug/mutantkit-exec$( [ "${OS:-}" = Windows_NT ] && echo .exe || true )"
    export MUTANTKIT_EXEC
    for p in "${osprey_packages[@]}"; do "$osprey" test "$p/tests" --coverage-json "$coverage_dir/osprey-$(basename "$p").json"; done
    ;;
  test-roundtrip)
    scripts/test-model-roundtrip.sh
    ;;
  coverage)
    py scripts/coverage-gate.py coverage-floors.json "$coverage_dir/rust.lcov" "$coverage_dir"/osprey-*.json
    ;;
  *)
    echo "usage: scripts/ci-step.sh build|test-rust|test-osprey|test-roundtrip|coverage" >&2
    exit 2
    ;;
esac
