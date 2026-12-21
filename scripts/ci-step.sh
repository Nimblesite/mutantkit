#!/usr/bin/env bash
# [CI-PHASES] Build, test and coverage steps shared by Makefile and CI across Linux, macOS and Windows.
set -euo pipefail
cd "$(dirname "$0")/.."

osprey_packages=(src/osprey/packages/model src/osprey/packages/engine src/osprey/packages/generator-osprey src/osprey/packages/generator-python)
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
    osprey=$(scripts/osprey-compiler.sh)
    for p in src/osprey/packages/generator-shared "${osprey_packages[@]}" src/osprey/packages/engine/cli src/osprey/packages/generator-osprey/cli src/osprey/packages/generator-python/cli; do "$osprey" "$p" --warnings-as-errors; done
    "$osprey" fmt --check src/osprey/packages/engine src/osprey/packages/generator-shared src/osprey/packages/generator-osprey src/osprey/packages/generator-python
    ;;
  test-osprey)
    mkdir -p "$coverage_dir"
    osprey=$(scripts/osprey-compiler.sh)
    MUTANTKIT_OSPREY="$osprey"
    export MUTANTKIT_OSPREY
    for p in "${osprey_packages[@]}"; do "$osprey" test "$p/tests" --coverage-json "$coverage_dir/osprey-$(basename "$p").json"; done
    ;;
  test-roundtrip)
    scripts/test-model-roundtrip.sh
    ;;
  coverage)
    py scripts/coverage-gate.py coverage-floors.json "$coverage_dir"/osprey-*.json
    ;;
  *)
    echo "usage: scripts/ci-step.sh build|test-osprey|test-roundtrip|coverage" >&2
    exit 2
    ;;
esac
