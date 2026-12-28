#!/usr/bin/env bash
# [CI-PHASES] Build, test and coverage steps shared by Makefile and CI across Linux, macOS and Windows.
set -euo pipefail
cd "$(dirname "$0")/.."

osprey_packages=(src/osprey/packages/model src/osprey/packages/engine src/osprey/packages/generator-osprey src/osprey/packages/generator-python src/osprey/packages/generator-c src/osprey/packages/generator-antt)
coverage_dir=target/coverage

# On macOS, Command Line Tools libclang.dylib uses @rpath/libclang.dylib while Osprey 0.49.0 @linkdir omits
# -Wl,-rpath (osprey#820); expose CLT lib dir so compiled generator-c binaries and tests load libclang [DEPEND-OSPREY].
if [ "$(uname -s)" = "Darwin" ] && [ -d /Library/Developer/CommandLineTools/usr/lib ]; then
  export DYLD_FALLBACK_LIBRARY_PATH="/Library/Developer/CommandLineTools/usr/lib${DYLD_FALLBACK_LIBRARY_PATH:+:$DYLD_FALLBACK_LIBRARY_PATH}"
fi

py() {
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys' >/dev/null 2>&1; then
    python3 "$@"
  else
    python "$@"
  fi
}

# Cloud machines run as root, which ignores the file permissions the tests rely on, so root gives that power up.
as_user() {
  if [ "$(uname -s)" = Linux ] && [ "$(id -u)" = 0 ]; then
    setpriv --inh-caps=-dac_override,-dac_read_search --bounding-set=-dac_override,-dac_read_search "$@"
  else
    "$@"
  fi
}

case "${1:-}" in
  build)
    osprey=$(scripts/osprey-compiler.sh)
    for p in src/osprey/packages/generator-shared "${osprey_packages[@]}" src/osprey/packages/engine/cli src/osprey/packages/generator-osprey/cli src/osprey/packages/generator-python/cli src/osprey/packages/generator-c/cli src/osprey/packages/generator-antt/cli; do "$osprey" "$p" --warnings-as-errors; done
    "$osprey" fmt --check src/osprey/packages/engine src/osprey/packages/generator-shared src/osprey/packages/generator-osprey src/osprey/packages/generator-python src/osprey/packages/generator-c src/osprey/packages/generator-antt
    ;;
  test-osprey)
    mkdir -p "$coverage_dir"
    osprey=$(scripts/osprey-compiler.sh)
    MUTANTKIT_OSPREY="$osprey"
    export MUTANTKIT_OSPREY
    for p in "${osprey_packages[@]}"; do as_user "$osprey" test "$p/tests" --coverage-json "$coverage_dir/osprey-$(basename "$p").json"; done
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
