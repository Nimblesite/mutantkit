#!/usr/bin/env bash
# [MODEL-SOURCE] Generate Rust and Osprey model files from docs/models/mutation.td.
# Pass --check to fail when any generated file on disk differs from the model.
set -euo pipefail
cd "$(dirname "$0")/.."
npx --yes --package=typediagram@0.14.0 node scripts/gen-models.mjs "$@"
