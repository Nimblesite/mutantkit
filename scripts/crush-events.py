#!/usr/bin/env python3
"""Emit [REPORT-EVENTS] JSONL from a scripts/crush.sh work directory so `mutantkit report` scores proofs."""

from __future__ import annotations

import hashlib
import json
import re
import sys
from pathlib import Path

MODEL_VERSION = 3
TOOL_NAME = "lean-crusher"
TOOL_VERSION = "0.0.0-dev"
EQUIV_STATUS: dict[str, object] = {"Ignored": {"Equivalent": {"mutantId": None}}}


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest() if path.is_file() else ""


def rel_under(root: Path, file_path: str) -> str:
    p = Path(file_path).resolve()
    try:
        rel = p.relative_to(root).as_posix()
        if rel and not rel.startswith("..") and rel[0] != "/":
            return rel
    except ValueError:
        pass
    return Path(file_path).name


def locate_symbol(text: str, symbol: str) -> dict[str, int]:
    leaf = symbol.rsplit(".", 1)[-1]
    if leaf and text:
        pat = re.compile(rf"\b(?:def|theorem|abbrev|inductive|structure)\s+{re.escape(leaf)}\b")
        offset = 0
        for idx, line in enumerate(text.splitlines(keepends=True), start=1):
            m = pat.search(line)
            if m:
                start, end = offset + m.start(), offset + m.end()
                return {
                    "startByte": start,
                    "endByte": end,
                    "startLine": idx,
                    "startColumn": m.start() + 1,
                    "endLine": idx,
                    "endColumn": m.end() + 1,
                }
            offset += len(line)
    return {"startByte": 0, "endByte": 0, "startLine": 1, "startColumn": 1, "endLine": 1, "endColumn": 1}


def read_tsv(path: Path) -> list[list[str]]:
    if not path.is_file():
        return []
    return [line.split("\t") for line in path.read_text(encoding="utf-8", errors="replace").splitlines() if line]


def compute_score(results: list[dict[str, object]]) -> dict[str, object]:
    counts = {
        "killed": 0,
        "timeout": 0,
        "survived": 0,
        "noCoverage": 0,
        "undecided": 0,
        "compileErrors": 0,
        "runtimeErrors": 0,
        "ignored": 0,
    }
    key_map = {
        "Killed": "killed",
        "Timeout": "timeout",
        "Survived": "survived",
        "NoCoverage": "noCoverage",
        "Undecided": "undecided",
        "CompileError": "compileErrors",
        "RuntimeError": "runtimeErrors",
        "Ignored": "ignored",
    }
    for res in results:
        st = res["status"]
        tag = st if isinstance(st, str) else next(iter(st))
        counts[key_map[tag]] += 1
    detected = counts["killed"] + counts["timeout"]
    covered = detected + counts["survived"]
    denom = covered + counts["noCoverage"]
    return {
        **counts,
        "mutationScore": (detected * 100.0 / denom) if denom else None,
        "coveredScore": (detected * 100.0 / covered) if covered else None,
    }


def emit_events(
    work: Path,
    out_path: Path,
    root: Path,
    code_specs: list[str],
    source_file: str,
    wall_ms: int,
    source_refusal: str,
) -> None:
    files: list[dict[str, str]] = []
    file_texts: dict[str, str] = {}
    for spec in code_specs:
        raw = spec.split("=", 1)[1] if "=" in spec else f"{spec}.lean"
        rel = rel_under(root, raw)
        p = Path(raw)
        if rel not in file_texts:
            files.append({"path": rel, "contentHash": sha256_file(p), "language": "lean"})
            file_texts[rel] = p.read_text(encoding="utf-8", errors="replace") if p.is_file() else ""
    primary = files[0]["path"] if files else (rel_under(root, source_file) if source_file else "proofs.lean")
    primary_text = file_texts.get(primary, "")
    results: list[dict[str, object]] = []

    def add(
        symbol: str,
        op_id: str,
        orig: str,
        repl: str,
        desc: str,
        status: dict[str, object] | str,
        salt: str,
        file_rel: str = primary,
        text: str = primary_text,
    ) -> None:
        mid = hashlib.sha256(f"{file_rel}\0{symbol}\0{op_id}\0{salt}\0{desc}".encode()).hexdigest()[:16]
        results.append(
            {
                "mutant": {
                    "id": mid,
                    "file": file_rel,
                    "span": locate_symbol(text, symbol),
                    "original": orig,
                    "replacement": repl,
                    "operatorId": op_id,
                    "generator": TOOL_NAME,
                    "description": desc,
                    "confidence": None,
                },
                "status": status,
                "durationMillis": 0,
                "cached": False,
            }
        )

    def add_caught(thm: str, count: int, op_id: str, label: str, tag: str) -> None:
        for idx in range(max(0, count)):
            n = idx + 1
            add(thm, op_id, thm, f"{label}-{n}", f"{label} break {n} caught by {thm}", {"Killed": {"ids": [thm]}}, f"{tag}-{idx}")

    theorems = [row[0] for row in read_tsv(work / "theorems")]
    if source_refusal:
        target = rel_under(root, source_file) if source_file else primary
        src_p = Path(source_file) if source_file else None
        target_text = src_p.read_text(encoding="utf-8", errors="replace") if src_p and src_p.is_file() else primary_text
        if target not in file_texts:
            files.append({"path": target, "contentHash": sha256_file(src_p) if src_p else "", "language": "lean"})
        add("", "proof/source", target, "<refused>", source_refusal, {"Survived": {"ids": []}}, "source", target, target_text)
    else:
        apart_map = {(r[2], r[3]): (r[0], r[1]) for r in read_tsv(work / "apart") if len(r) >= 4}
        mix_by_thm: dict[str, list[tuple[str, str]]] = {}
        for r in read_tsv(work / "mixes"):
            if len(r) >= 4 and r[0] == "together":
                mix_by_thm.setdefault(r[3], []).append((r[1], r[2]))

        small_by_thm: dict[str, list[list[str]]] = {}
        small_summary: dict[str, tuple[int, int]] = {}
        alike: set[tuple[str, str]] = set()
        for idx, r in enumerate(read_tsv(work / "small")):
            if r[0] == "SMALL" and len(r) >= 4:
                small_summary[r[1]] = (int(r[2]), int(r[3]))
            elif r[0] in ("THROUGH", "LETS", "UNDECIDED") and len(r) >= 4:
                small_by_thm.setdefault(r[1], []).append(r)
            elif r[0] == "ALIKE" and len(r) >= 4 and (r[2], r[3]) not in alike:
                alike.add((r[2], r[3]))
                add(r[2], "proof/small-change", r[2], r[3], f"{r[2]}: {r[3]} (equivalent)", EQUIV_STATUS, f"alike-{idx}")

        for r in read_tsv(work / "proofs"):
            if len(r) < 6 or r[0] != "PROOF":
                continue
            thm, caught, verdict = r[1], int(r[3]), r[4]
            emitted_caught, had_failure = 0, False
            for idx, (desc, res) in enumerate(mix_by_thm.get(thm, [])):
                ap = apart_map.get((thm, desc))
                if res == "true" and ap and ap[0] == "SAME":
                    st = EQUIV_STATUS
                elif res == "true" or (ap and ap[0] == "WRONG"):
                    st, had_failure = {"Survived": {"ids": [thm]}}, True
                elif res == "false":
                    st, emitted_caught = {"Killed": {"ids": [thm]}}, emitted_caught + 1
                else:
                    st, had_failure = {"Undecided": f"{thm}: {desc}"}, True
                add(thm, "proof/useless-code", thm, desc, desc, st, f"mix-{idx}")
            add_caught(thm, caught - emitted_caught, "proof/useless-code", "useless-copy", "caught")

            lets_count = 0
            for idx, sr in enumerate(small_by_thm.get(thm, [])):
                kind, fn_name, edit = sr[0], sr[2], sr[3]
                if kind == "THROUGH":
                    st, had_failure = {"Survived": {"ids": [thm]}}, True
                elif kind == "LETS":
                    st, lets_count = {"Killed": {"ids": [sr[4] if len(sr) > 4 else thm]}}, lets_count + 1
                else:
                    st, had_failure = {"Undecided": f"{fn_name}: {edit}"}, True
                add(fn_name, "proof/small-change", fn_name, edit, f"{fn_name}: {edit}", st, f"small-{thm}-{idx}")
            if thm in small_summary:
                add_caught(thm, small_summary[thm][1] - lets_count, "proof/small-change", "small-change", "scaught")
            if verdict not in ("pass", "lemma, names no code") and not had_failure:
                st = {"Undecided": verdict} if verdict.startswith("undecided") else {"Survived": {"ids": [thm]}}
                add(thm, "proof/audit", thm, "<refused>", verdict, st, "audit")

    events: list[dict[str, object]] = [
        {
            "RunStarted": {
                "root": str(root),
                "generators": [
                    {
                        "name": TOOL_NAME,
                        "version": TOOL_VERSION,
                        "modelVersion": MODEL_VERSION,
                        "languages": ["lean"],
                        "suffixes": [".lean"],
                        "operators": [],
                        "schemata": False,
                    }
                ],
                "runner": {
                    "name": TOOL_NAME,
                    "version": TOOL_VERSION,
                    "modelVersion": MODEL_VERSION,
                    "perTestCoverage": False,
                    "testSelection": False,
                    "testAttribution": True,
                    "artifactHash": False,
                    "distinguishesBuild": True,
                },
            }
        },
        {"MutantsListed": {"total": len(results), "toRun": len(results), "files": files}},
        {
            "BaselineFinished": {
                "tests": [{"id": t, "name": t, "file": None, "baselineMillis": 0} for t in theorems],
                "coverage": None,
                "buildMillis": 0,
                "testMillis": wall_ms,
                "artifactHash": None,
            }
        },
        *[{"MutantFinished": r} for r in results],
        {"RunFinished": {"score": compute_score(results), "wallMillis": wall_ms}},
    ]
    out_path.parent.mkdir(parents=True, exist_ok=True)
    tmp = out_path.with_name(out_path.name + ".tmp")
    tmp.write_text("\n".join(json.dumps(e, separators=(",", ":")) for e in events) + "\n", encoding="utf-8")
    tmp.replace(out_path)


def main(argv: list[str]) -> int:
    if len(argv) < 7:
        print("usage: crush-events.py <work> <out> <root> <code_specs> <source> <wall_ms> [refusal]", file=sys.stderr)
        return 2
    emit_events(
        Path(argv[1]),
        Path(argv[2]),
        Path(argv[3]).resolve(),
        [c for c in argv[4].split(",") if c],
        argv[5],
        int(argv[6]),
        argv[7] if len(argv) > 7 else "",
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
