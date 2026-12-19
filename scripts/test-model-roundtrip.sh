#!/usr/bin/env bash
# [PROTOCOL-MESSAGES] Cross-language round-trip test: Rust emits every message in mutation.td
# (after a tdbin cycle), Osprey decodes every message into typed values and re-encodes them,
# and Rust decodes Osprey's output and asserts exact structural equality + tdbin round-trip. Then the real
# tree-sitter generator answers a Generate request per language and `mutantkit list` prints exactly
# tests/fixtures/list/<language>/expected.txt.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
. scripts/pins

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

echo "==> Step 6: \`mutantkit report\` emits elements-json validated against pinned schema [REPORT-ELEMENTS]"
schema="tests/conformance/mutation-testing-report-schema.json"
mkdir -p "$work/run" "$work/run-err"
cp tests/fixtures/report/events.jsonl "$work/run/events.jsonl"
"$work/mutantkit${exe}" report "$work/run" > "$work/run/terminal.txt"
uvx --quiet --from "check-jsonschema==$CHECK_JSONSCHEMA_VERSION" check-jsonschema --schemafile "$schema" "$work/run/mutation-report.json"
# Negative control: corrupting a status in the emitted report must fail schema validation.
sed 's/"Killed"/"NotAValidStatus"/' "$work/run/mutation-report.json" > "$work/run/corrupt-report.json"
! uvx --quiet --from "check-jsonschema==$CHECK_JSONSCHEMA_VERSION" check-jsonschema --schemafile "$schema" "$work/run/corrupt-report.json" > /dev/null 2>&1 || { echo "schema accepted corrupted mutation-report.json"; exit 1; }
# RuntimeError run exits 2 ([SCORE-HONEST]) and still writes a schema-valid report.
sed 's/"CompileError":"type error on line 1"/"RuntimeError":"disk full"/' tests/fixtures/report/events.jsonl > "$work/run-err/events.jsonl"
set +e
"$work/mutantkit${exe}" report "$work/run-err" > "$work/run-err/terminal.txt"
err_rc=$?
set -e
[ "$err_rc" -eq 2 ] || { echo "expected exit 2 on RuntimeError run, got $err_rc"; exit 1; }
uvx --quiet --from "check-jsonschema==$CHECK_JSONSCHEMA_VERSION" check-jsonschema --schemafile "$schema" "$work/run-err/mutation-report.json"

echo "==> Step 7: untrusted paths, foreign replies, and terminal/source escapes refused [SAFETY-INPUT]"
python3 - "$work/mutantkit${exe}" "$work" <<'PY'
import json, pathlib, subprocess, sys

cli, work = sys.argv[1], pathlib.Path(sys.argv[2])
cases = json.loads(pathlib.Path("tests/fixtures/safety/bad-replies.json").read_text(encoding="utf-8"))
for case in cases:
    reply_file = work / f"bad-{case['name']}.json"
    reply_file.write_text(json.dumps(case["reply"]), encoding="utf-8")
    proc = subprocess.run(
        [cli, "list", "tests/fixtures/list/python/project", str(reply_file), "python", ".py"],
        capture_output=True, text=True, check=False,
    )
    out = proc.stdout + proc.stderr
    assert proc.returncode == 2, f"{case['name']}: expected exit 2, got {proc.returncode}: {out}"
    assert case["expect"] in out, f"{case['name']}: expected {case['expect']!r} in {out!r}"

# Report with an escaping file path and ANSI escapes in mutant text must not leak outside files or raw ESC.
escape_run = work / "run-escape"
escape_run.mkdir(parents=True, exist_ok=True)
base_lines = pathlib.Path("tests/fixtures/report/events.jsonl").read_text(encoding="utf-8").splitlines()
patched = []
for line in base_lines:
    obj = json.loads(line)
    if "MutantFinished" in obj and obj["MutantFinished"]["mutant"]["id"] == "2222222222222222":
        obj["MutantFinished"]["mutant"]["file"] = "../../safety/secret-outside.txt"
        obj["MutantFinished"]["mutant"]["description"] = "evil \u001b[31mred\u001b[0m"
    patched.append(json.dumps(obj))
(escape_run / "events.jsonl").write_text("\n".join(patched) + "\n", encoding="utf-8")
proc = subprocess.run([cli, "report", str(escape_run)], capture_output=True, text=True, check=False)
assert proc.returncode == 0, f"report failed: {proc.returncode} {proc.stdout} {proc.stderr}"
assert "\x1b" not in proc.stdout, f"raw ESC leaked to terminal report: {proc.stdout!r}"
report_text = (escape_run / "mutation-report.json").read_text(encoding="utf-8")
assert "TOP_SECRET_OUTSIDE_ROOT_SENTINEL" not in report_text, "outside file leaked into mutation-report.json"
PY
uvx --quiet --from "check-jsonschema==$CHECK_JSONSCHEMA_VERSION" check-jsonschema --schemafile "$schema" "$work/run-escape/mutation-report.json"

echo "==> Step 8: the conformance fixture's known survivors, proved by an independent oracle [CONFORM-SUITE]"
conform=tests/fixtures/conform/python
python3 - "$conform/project" > "$work/conform-request.json" <<'PY'
import hashlib, json, pathlib, sys
root = pathlib.Path(sys.argv[1])
code = (root / "calc.py").read_bytes()
print(json.dumps({"Generate": {"root": str(root), "files": [{"path": "calc.py", "contentHash": hashlib.sha256(code).hexdigest(), "language": "python"}], "operatorIds": []}}))
PY
"src/toolchain/target/debug/mutantkit-treesitter${exe}" --pack packs/python < "$work/conform-request.json" > "$work/conform-reply.json"
"$work/mutantkit${exe}" list "$conform/project" "$work/conform-reply.json" python .py > /dev/null
python3 -I scripts/conform-oracle.py "$conform/project" "$work/conform-reply.json" | tr -d '\r' > "$work/conform-survivors.txt"
diff -u "$conform/survivors.txt" "$work/conform-survivors.txt"

echo "==> Step 9: \`mutantkit run\` reports exactly the fixture's survivors and leaves the project untouched [CONFORM-SUITE] [RUNNER-COMMAND-EXEC]"
cargo build --quiet --manifest-path src/toolchain/Cargo.toml -p mutantkit-exec
before=$(git status --porcelain -- "$conform")
"$work/mutantkit${exe}" run "$PWD/$conform/project" "$work/conform-reply.json" "$work/conform-run" python .py \
  --exec "$PWD/src/toolchain/target/debug/mutantkit-exec${exe}" --threshold 70 --build python3 -I -m py_compile calc.py --test sh test.sh | tr -d '\r' > "$work/conform-run.txt"
sed -n 's/^  SURVIVED //p' "$work/conform-run.txt" | sort > "$work/conform-run-survivors.txt"
diff -u "$conform/survivors.txt" "$work/conform-run-survivors.txt"
grep -qx "MutantKit: 11 mutants: 8 killed, 0 timeout, 3 survived, 0 no coverage, 0 compile error, 0 runtime error, 0 ignored" "$work/conform-run.txt"
[ "$(git status --porcelain -- "$conform")" = "$before" ] || { echo "mutantkit run changed the project"; exit 1; }
uvx --quiet --from "check-jsonschema==$CHECK_JSONSCHEMA_VERSION" check-jsonschema --schemafile "$schema" "$work/conform-run/mutation-report.json"

echo "==> Step 10: killing the engine mid-run leaves no process and the project untouched [SAFETY-CLEANUP] [SAFETY-SOURCE-UNTOUCHED]"
gc_pid_file="$PWD/$work/gc.pid"
rm -f "$gc_pid_file"
"$work/mutantkit${exe}" run "$PWD/$conform/project" "$work/conform-reply.json" "$work/killed-run" python .py \
  --exec "$PWD/src/toolchain/target/debug/mutantkit-exec${exe}" --build true --test sh -c 'sleep 2718 & echo $! > "$1"; sleep 2718' _ "$gc_pid_file" > /dev/null 2>&1 &
engine=$!
gc=
for _ in $(seq 1 50); do
  if [ -s "$gc_pid_file" ]; then
    gc=$(cat "$gc_pid_file")
    [ -n "$gc" ] && kill -0 "$gc" 2> /dev/null && break
  fi
  sleep 0.1
done
if ! { [ -n "$gc" ] && kill -0 "$gc" 2> /dev/null; }; then
  kill -9 "$engine" 2> /dev/null || true
  echo "the baseline grandchild never started"
  exit 1
fi
kill -9 "$engine"
wait "$engine" 2> /dev/null || true
for _ in $(seq 1 30); do kill -0 "$gc" 2> /dev/null || break; sleep 0.1; done
! kill -0 "$gc" 2> /dev/null || { kill -9 "$gc" 2> /dev/null || true; echo "grandchild $gc outlived the killed engine"; exit 1; }
[ "$(git status --porcelain -- "$conform")" = "$before" ] || { echo "the killed run changed the project"; exit 1; }

echo "==> Step 11: Osprey AST generator + conformance fixture proved by oracle and \`mutantkit run\` [GENERATOR-OSPREY] [CONFORM-SUITE]"
cargo build --quiet --manifest-path src/toolchain/Cargo.toml -p mutantkit-ospreyast
osprey_conform=tests/fixtures/conform/osprey
osprey_before=$(git status --porcelain -- "$osprey_conform")
python3 - "$osprey_conform/project" > "$work/osprey-conform-request.json" <<'PY'
import hashlib, json, pathlib, sys
root = pathlib.Path(sys.argv[1])
code = (root / "src/calc.ospml").read_bytes()
print(json.dumps({"Generate": {"root": str(root), "files": [{"path": "src/calc.ospml", "contentHash": hashlib.sha256(code).hexdigest(), "language": "osprey-ml"}], "operatorIds": []}}))
PY
"src/toolchain/target/debug/mutantkit-ospreyast${exe}" --compiler "$osprey_bin" < "$work/osprey-conform-request.json" > "$work/osprey-conform-reply.json"
"$work/mutantkit${exe}" list "$osprey_conform/project" "$work/osprey-conform-reply.json" osprey-ml .ospml > /dev/null
python3 -I scripts/conform-oracle.py "$osprey_conform/project" "$work/osprey-conform-reply.json" \
  --build "$osprey_bin" tests --check --test "$osprey_bin" test tests | tr -d '\r' > "$work/osprey-conform-survivors.txt"
diff -u "$osprey_conform/survivors.txt" "$work/osprey-conform-survivors.txt"
"$work/mutantkit${exe}" run "$PWD/$osprey_conform/project" "$work/osprey-conform-reply.json" "$work/osprey-conform-run" osprey-ml .ospml \
  --exec "$PWD/src/toolchain/target/debug/mutantkit-exec${exe}" --threshold 70 --build "$osprey_bin" tests --check --test "$osprey_bin" test tests | tr -d '\r' > "$work/osprey-conform-run.txt"
sed -n 's/^  SURVIVED //p' "$work/osprey-conform-run.txt" | sort > "$work/osprey-conform-run-survivors.txt"
diff -u "$osprey_conform/survivors.txt" "$work/osprey-conform-run-survivors.txt"
grep -qx "MutantKit: 12 mutants: 9 killed, 0 timeout, 3 survived, 0 no coverage, 0 compile error, 0 runtime error, 0 ignored" "$work/osprey-conform-run.txt"
[ "$(git status --porcelain -- "$osprey_conform")" = "$osprey_before" ] || { echo "mutantkit run changed the Osprey project"; exit 1; }
uvx --quiet --from "check-jsonschema==$CHECK_JSONSCHEMA_VERSION" check-jsonschema --schemafile "$schema" "$work/osprey-conform-run/mutation-report.json"

echo "Cross-language Rust <-> Osprey JSON + tdbin round-trip passed for all message types, mutantkit list matched, elements-json validated, untrusted paths refused, Python and Osprey conformance fixtures proved by oracle and mutantkit run, and a killed run left nothing behind"
