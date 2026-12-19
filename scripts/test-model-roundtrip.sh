#!/usr/bin/env bash
# [PROTOCOL-MESSAGES] Cross-language round-trip test: Rust emits every message in mutation.td
# (after a tdbin cycle), Osprey decodes every message into typed values and re-encodes them,
# and Rust decodes Osprey's output and asserts exact structural equality + tdbin round-trip.
set -euo pipefail
cd "$(dirname "$0")/.."

osprey_bin=$(scripts/osprey-compiler.sh)
case "$(uname -s)" in
  MINGW* | MSYS* | CYGWIN*) exe=.exe ;;
  *) exe= ;;
esac

work="target/roundtrip-$$"
mkdir -p "$work"
trap 'rm -rf "$work"' EXIT

corpus="tests/conformance/protocol-messages.json"
from_rust="$work/from_rust.json"
from_osprey="$work/from_osprey.json"
from_osprey_2="$work/from_osprey_2.json"
osprey_rt="$work/osprey_roundtrip${exe}"

echo "==> Step 1: Rust decodes corpus, cycles every message through tdbin, writes JSON"
cargo run --quiet --manifest-path src/toolchain/Cargo.toml --example roundtrip_cli -- emit "$corpus" "$from_rust"

echo "==> Step 2: Osprey compiles round-trip driver, reads Rust JSON, decodes typed values, re-encodes JSON"
"$osprey_bin" build src/osprey/packages/model/roundtrip --warnings-as-errors -o "$osprey_rt"
"$osprey_rt" "$from_rust" "$from_osprey"

echo "==> Step 3: Rust reads Osprey JSON, asserts exact equality and tdbin round-trip"
cargo run --quiet --manifest-path src/toolchain/Cargo.toml --example roundtrip_cli -- verify "$from_rust" "$from_osprey"

echo "==> Step 4: Osprey re-reads its own JSON and Rust verifies stability"
"$osprey_rt" "$from_osprey" "$from_osprey_2"
cargo run --quiet --manifest-path src/toolchain/Cargo.toml --example roundtrip_cli -- verify "$from_rust" "$from_osprey_2"

echo "Cross-language Rust <-> Osprey JSON + tdbin round-trip passed for all message types"
