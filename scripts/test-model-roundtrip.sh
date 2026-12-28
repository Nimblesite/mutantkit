#!/usr/bin/env bash
# [PROTOCOL-MESSAGES] Model round trip: Osprey decodes every message in the shared corpus into typed values and
# re-encodes them; the result must equal the corpus structurally and be a byte-exact fixed point. Then the Osprey
# Python and Osprey (default + ML) generators answer Generate requests, `mutantkit list` and `mutantkit run` prove
# every conformance fixture against the independent oracle, and killing the engine mid-run leaves nothing behind.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
. scripts/pins

osprey_bin=$(scripts/osprey-compiler.sh)
if [ "$(uname -s)" = "Darwin" ] && [ -d /Library/Developer/CommandLineTools/usr/lib ]; then
  export DYLD_FALLBACK_LIBRARY_PATH="/Library/Developer/CommandLineTools/usr/lib${DYLD_FALLBACK_LIBRARY_PATH:+:$DYLD_FALLBACK_LIBRARY_PATH}"
fi
case "$(uname -s)" in
  MINGW* | MSYS* | CYGWIN*) exe=.exe ;;
  *) exe= ;;
esac

work="target/roundtrip-$$"
mkdir -p "$work"
trap 'rm -rf "$work"' EXIT

corpus="tests/conformance/protocol-messages.json"
from_osprey="$work/from_osprey.json"
from_osprey_2="$work/from_osprey_2.json"
osprey_rt="$work/osprey_roundtrip${exe}"

echo "==> Step 1: Osprey decodes the corpus into typed values and re-encodes it; the result equals the corpus"
"$osprey_bin" build src/osprey/packages/model/roundtrip --memory=arc --warnings-as-errors -o "$osprey_rt"
"$osprey_rt" "$corpus" "$from_osprey"
python3 -I -c 'import json, sys; a, b = (json.load(open(p, encoding="utf-8")) for p in sys.argv[1:]); sys.exit(0 if a == b else "Osprey re-encoding differs from the corpus")' "$corpus" "$from_osprey"

echo "==> Step 2: Osprey re-reads its own output and writes the same bytes (fixed point)"
"$osprey_rt" "$from_osprey" "$from_osprey_2"
cmp "$from_osprey" "$from_osprey_2"

echo "==> Step 3: a corrupted corpus is refused"
printf '{"generatorRequests": [{"Generate": {"root": 7}}]}' > "$work/bad.json"
! "$osprey_rt" "$work/bad.json" "$work/bad-out.json" 2>/dev/null || { echo "round trip accepted a corrupted corpus"; exit 1; }

echo "==> Step 4: \`mutantkit list\` drives the Osprey Python generator [CLI-COMMANDS] [EXEC-PIPELINE] [GENERATOR-CONTRACT]"
# Reference counting keeps a long run small [EXEC-WORKERS-MEMORY].
"$osprey_bin" build src/osprey/packages/engine/cli --memory=arc --warnings-as-errors -o "$work/mutantkit${exe}"
"$osprey_bin" build src/osprey/packages/generator-python/cli --memory=arc --warnings-as-errors -o "$work/mutantkit-python${exe}"
python_gen_bin="$PWD/$work/mutantkit-python${exe}"
"$work/mutantkit${exe}" list tests/fixtures/list/python/project python .py \
  --source main.py --source pkg --generator "$python_gen_bin" | tr -d '\r' > "$work/python-list.txt"
diff -u tests/fixtures/list/python/expected.txt "$work/python-list.txt"

echo "==> Step 5: \`mutantkit report\` emits elements-json validated against pinned schema [REPORT-ELEMENTS]"
schema="tests/conformance/mutation-testing-report-schema.json"
mkdir -p "$work/run" "$work/run-err"
cp tests/fixtures/report/events.jsonl "$work/run/events.jsonl"
# One of its tests failed for no break, so the report refuses the run ([PROVER-SILENT]) and is written all the same.
report_rc=0
"$work/mutantkit${exe}" report "$work/run" > "$work/run/terminal.txt" || report_rc=$?
[ "$report_rc" -eq 2 ] || { echo "expected exit 2 for a test that caught nothing, got $report_rc"; exit 1; }
grep -qx '  UNDECIDED test lt works' "$work/run/terminal.txt"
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

echo "==> Step 6: untrusted paths, foreign replies, and terminal/source escapes refused [SAFETY-INPUT]"
python3 - "$work/mutantkit${exe}" "$work" <<'PY'
import json, pathlib, subprocess, sys

cli, work = sys.argv[1], pathlib.Path(sys.argv[2])
cases = json.loads(pathlib.Path("tests/fixtures/safety/bad-replies.json").read_text(encoding="utf-8"))
for case in cases:
    reply_file = work / f"bad-{case['name']}.json"
    reply_file.write_text(json.dumps(case["reply"]), encoding="utf-8")
    proc = subprocess.run(
        [cli, "list", "tests/fixtures/list/python/project", "python", ".py", "--generator", "cat", str(reply_file)],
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
# 2: one test of the fixture caught nothing, as in step 5.
assert proc.returncode == 2 and "[PROVER-SILENT]" in proc.stdout, f"report failed: {proc.returncode} {proc.stdout} {proc.stderr}"
assert "\x1b" not in proc.stdout, f"raw ESC leaked to terminal report: {proc.stdout!r}"
report_text = (escape_run / "mutation-report.json").read_text(encoding="utf-8")
assert "TOP_SECRET_OUTSIDE_ROOT_SENTINEL" not in report_text, "outside file leaked into mutation-report.json"
PY
uvx --quiet --from "check-jsonschema==$CHECK_JSONSCHEMA_VERSION" check-jsonschema --schemafile "$schema" "$work/run-escape/mutation-report.json"

echo "==> Step 7: \`mutantkit run\` drives the Osprey Python AST generator, matches the fixture's survivors, and the oracle proves them [GENERATOR-EXAMPLES] [CONFORM-SUITE] [RUNNER-COMMAND-EXEC]"
conform=tests/fixtures/conform/python
before=$(git status --porcelain -- "$conform")
"$work/mutantkit${exe}" list "$conform/project" python .py --exclude 'test_*.py' --generator "$python_gen_bin" > /dev/null
"$work/mutantkit${exe}" run "$PWD/$conform/project" "$work/conform-run" python .py \
  --exclude 'test_*.py' --threshold 70 --generator "$python_gen_bin" --build python3 -I -m py_compile calc.py test_calc.py --test sh test.sh | tr -d '\r' > "$work/conform-run.txt"
sed -n 's/^  SURVIVED //p' "$work/conform-run.txt" | LC_ALL=C sort > "$work/conform-run-survivors.txt"
diff -u "$conform/survivors.txt" "$work/conform-run-survivors.txt"
grep -qx "MutantKit: 11 mutants in 1 file: 8 killed, 0 timeout, 3 survived, 0 no coverage, 0 undecided, 0 compile error, 0 runtime error, 0 ignored" "$work/conform-run.txt"
[ "$(git status --porcelain -- "$conform")" = "$before" ] || { echo "mutantkit run changed the project"; exit 1; }
uvx --quiet --from "check-jsonschema==$CHECK_JSONSCHEMA_VERSION" check-jsonschema --schemafile "$schema" "$work/conform-run/mutation-report.json"
python3 -I scripts/conform-oracle.py "$conform/project" "$work/conform-run/events.jsonl" | tr -d '\r' > "$work/conform-survivors.txt"
diff -u "$conform/survivors.txt" "$work/conform-survivors.txt"

echo "==> Step 8: killing the engine mid-run leaves no process (incl. setsid grandchild) and the project untouched [SAFETY-CLEANUP] [SAFETY-SOURCE-UNTOUCHED]"
gc_pid_file="$PWD/$work/gc.pid"
rm -f "$gc_pid_file"
"$work/mutantkit${exe}" run "$PWD/$conform/project" "$work/killed-run" python .py \
  --generator "$python_gen_bin" --build true --test python3 -c 'import os, sys, time
if os.fork() == 0:
    os.setsid()
    open(sys.argv[1], "w").write(str(os.getpid()))
    time.sleep(2718); os._exit(0)
time.sleep(2718)' "$gc_pid_file" > /dev/null 2>&1 &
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
  echo "the baseline setsid grandchild never started"
  exit 1
fi
kill -9 "$engine"
wait "$engine" 2> /dev/null || true
for _ in $(seq 1 30); do kill -0 "$gc" 2> /dev/null || break; sleep 0.1; done
! kill -0 "$gc" 2> /dev/null || { kill -9 "$gc" 2> /dev/null || true; echo "setsid grandchild $gc outlived the killed engine"; exit 1; }
[ "$(git status --porcelain -- "$conform")" = "$before" ] || { echo "the killed run changed the project"; exit 1; }

run_osprey_conform() {
  local label=$1 conform=$2 lang=$3 suffix=$4 expected_summary=$5
  local before run_dir
  before=$(git status --porcelain -- "$conform")
  run_dir="$work/osprey-conform-${label}"
  "$work/mutantkit${exe}" list "$conform/project" "$lang" "$suffix" --source src --generator "$ospreyast_bin" --compiler "$osprey_bin" > /dev/null
  "$work/mutantkit${exe}" run "$PWD/$conform/project" "$run_dir" "$lang" "$suffix" \
    --source src --threshold 70 --generator "$ospreyast_bin" --compiler "$osprey_bin" --build "$osprey_bin" tests --check --test "$osprey_bin" test tests | tr -d '\r' > "${run_dir}.txt"
  sed -n 's/^  SURVIVED //p' "${run_dir}.txt" | LC_ALL=C sort > "${run_dir}-survivors.txt"
  diff -u "$conform/survivors.txt" "${run_dir}-survivors.txt"
  grep -qx "$expected_summary" "${run_dir}.txt"
  [ "$(git status --porcelain -- "$conform")" = "$before" ] || { echo "mutantkit run changed the Osprey ${label} project"; exit 1; }
  uvx --quiet --from "check-jsonschema==$CHECK_JSONSCHEMA_VERSION" check-jsonschema --schemafile "$schema" "${run_dir}/mutation-report.json"
  python3 -I scripts/conform-oracle.py "$conform/project" "${run_dir}/events.jsonl" \
    --build "$osprey_bin" tests --check --test "$osprey_bin" test tests | tr -d '\r' > "${run_dir}-oracle.txt"
  diff -u "$conform/survivors.txt" "${run_dir}-oracle.txt"
}

echo "==> Step 9: Osprey ML (.ospml) and Default (.osp) flavor conformance fixtures driven by \`mutantkit run\` and proved by oracle [GENERATOR-OSPREY] [CONFORM-SUITE]"
"$osprey_bin" build src/osprey/packages/generator-osprey/cli --memory=arc --warnings-as-errors -o "$work/mutantkit-ospreyast${exe}"
ospreyast_bin="$PWD/$work/mutantkit-ospreyast${exe}"
run_osprey_conform ml tests/fixtures/conform/osprey osprey-ml .ospml \
  "MutantKit: 12 mutants in 1 file: 9 killed, 0 timeout, 3 survived, 0 no coverage, 0 undecided, 0 compile error, 0 runtime error, 0 ignored"
run_osprey_conform default tests/fixtures/conform/osprey-default osprey .osp \
  "MutantKit: 16 mutants in 1 file: 12 killed, 0 timeout, 4 survived, 0 no coverage, 0 undecided, 0 compile error, 0 runtime error, 0 ignored"

echo "==> Step 10: Rank 1 C (libclang) conformance fixture driven by \`mutantkit run\` and proved by oracle [GENERATOR-C] [CONFORM-SUITE]"
"$osprey_bin" build src/osprey/packages/generator-c/cli --memory=arc --warnings-as-errors -o "$work/mutantkit-c${exe}"
c_gen_bin="$PWD/$work/mutantkit-c${exe}"
c_conform=tests/fixtures/conform/c
c_before=$(git status --porcelain -- "$c_conform")
"$work/mutantkit${exe}" list "$c_conform/project" c .c --source pricing.c --generator "$c_gen_bin" > /dev/null
"$work/mutantkit${exe}" run "$PWD/$c_conform/project" "$work/c-conform-run" c .c \
  --source pricing.c --threshold 80 --generator "$c_gen_bin" --build cc -std=c11 -o test_pricing pricing.c test_pricing.c --test sh test.sh | tr -d '\r' > "$work/c-conform-run.txt"
sed -n 's/^  SURVIVED //p' "$work/c-conform-run.txt" | LC_ALL=C sort > "$work/c-conform-run-survivors.txt"
diff -u "$c_conform/survivors.txt" "$work/c-conform-run-survivors.txt"
grep -qx "MutantKit: 20 mutants in 1 file: 17 killed, 0 timeout, 3 survived, 0 no coverage, 0 undecided, 0 compile error, 0 runtime error, 0 ignored" "$work/c-conform-run.txt"
[ "$(git status --porcelain -- "$c_conform")" = "$c_before" ] || { echo "mutantkit run changed the C project"; exit 1; }
uvx --quiet --from "check-jsonschema==$CHECK_JSONSCHEMA_VERSION" check-jsonschema --schemafile "$schema" "$work/c-conform-run/mutation-report.json"
python3 -I scripts/conform-oracle.py "$c_conform/project" "$work/c-conform-run/events.jsonl" \
  --build cc -std=c11 -o test_pricing pricing.c test_pricing.c --test sh test.sh | tr -d '\r' > "$work/c-conform-oracle.txt"
diff -u "$c_conform/survivors.txt" "$work/c-conform-oracle.txt"
[ "$(git status --porcelain -- "$c_conform")" = "$c_before" ] || { echo "the oracle changed the C project"; exit 1; }

echo "Osprey model round trip passed for all message types, mutantkit list matched, elements-json validated, untrusted paths refused, Python, Osprey (ML + default), and C (Rank 1 libclang) conformance fixtures proved by oracle and mutantkit run, and a killed run left nothing behind"
