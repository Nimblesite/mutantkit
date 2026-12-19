#!/usr/bin/env bash
# [PROTOCOL-MESSAGES] Cross-language round-trip test: Rust emits every message in mutation.td
# (after a tdbin cycle), Osprey decodes every message into typed values and re-encodes them,
# and Rust decodes Osprey's output and asserts exact structural equality + tdbin round-trip. Then the real
# tree-sitter generator answers a Generate request per language and `mutantkit list` prints exactly
# tests/fixtures/list/<language>/expected.txt.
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

echo "==> Step 5: each language's tree-sitter reply goes through \`mutantkit list\` [CLI-COMMANDS] [EXEC-PIPELINE]"
cargo build --quiet --manifest-path src/toolchain/Cargo.toml -p mutantkit-treesitter
"$osprey_bin" build src/osprey/packages/engine/cli --warnings-as-errors -o "$work/mutantkit${exe}"
for lang in python dart; do
  fixture="tests/fixtures/list/$lang"
  python3 - "$fixture/project" "$lang" > "$work/$lang-request.json" <<'PY'
import hashlib, json, pathlib, sys
root, lang = pathlib.Path(sys.argv[1]), sys.argv[2]
suffix = {"python": ".py", "dart": ".dart"}[lang]
files = [{"path": p.relative_to(root).as_posix(), "contentHash": hashlib.sha256(p.read_bytes()).hexdigest(), "language": lang} for p in sorted(root.rglob("*" + suffix))]
print(json.dumps({"Generate": {"root": str(root), "files": files, "operatorIds": []}}))
PY
  "src/toolchain/target/debug/mutantkit-treesitter${exe}" --pack "packs/$lang" < "$work/$lang-request.json" > "$work/$lang-reply.json"
  suffix=$([ "$lang" = python ] && echo .py || echo .dart)
  "$work/mutantkit${exe}" list "$fixture/project" "$work/$lang-reply.json" "$lang" "$suffix" | tr -d '\r' > "$work/$lang-list.txt"
  diff -u "$fixture/expected.txt" "$work/$lang-list.txt"
done

echo "Cross-language Rust <-> Osprey JSON + tdbin round-trip passed for all message types, and mutantkit list matched"
