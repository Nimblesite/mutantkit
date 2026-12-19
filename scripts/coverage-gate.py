#!/usr/bin/env python3
"""Phase 3 of [CI-PHASES]: line coverage per toolchain never falls below its floor in coverage-floors.json.

Usage: coverage-gate.py <floors.json> <rust.lcov> <osprey.json>... One Osprey report per test project; a line counts as hit
when any report hit it. Only product code counts: an Osprey file under a package's `src/` or `cli/`, never a test. Matching
zero product lines is a failure. A floor only goes up: raise it when a run beats it. Every Osprey line still missed is listed.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path


def rust_percent(lcov: Path) -> float | None:
    pairs = [line.split(":", 1) for line in lcov.read_text(encoding="utf-8").splitlines() if line.startswith(("LF:", "LH:"))]
    found = sum(int(v) for k, v in pairs if k == "LF")
    hit = sum(int(v) for k, v in pairs if k == "LH")
    if found == 0:
        print(f"rust: {lcov} matched 0 lines")
        return None
    return 100.0 * hit / found


PRODUCT = re.compile(r"(^|/)packages/[^/]+/(src|cli)/")


def osprey_percent(reports: list[Path]) -> float | None:
    hits: dict[tuple[str, str], bool] = {}
    for report in reports:
        for name, f in json.loads(report.read_text(encoding="utf-8"))["files"].items():
            norm = name.replace("\\", "/")
            if PRODUCT.search(norm):
                for line, n in f["lines"].items():
                    hits[norm, line] = hits.get((norm, line), False) or n > 0
    if not hits:
        print("osprey: coverage reports matched 0 product lines")
        return None
    for name, line in sorted(k for k, hit in hits.items() if not hit):
        print(f"osprey: missed {name}:{line}")
    return 100.0 * sum(hits.values()) / len(hits)


def main(argv: list[str]) -> int:
    if len(argv) < 3:
        print(__doc__)
        return 2
    floors = json.loads(Path(argv[0]).read_text(encoding="utf-8"))
    actual = {"rust": rust_percent(Path(argv[1])), "osprey": osprey_percent([Path(a) for a in argv[2:]])}
    if any(v is None for v in actual.values()):
        return 1
    low = [f"{name}: {actual[name]:.2f}% is below its floor {floors[name]:.2f}%" for name in sorted(floors) if actual[name] < floors[name]]
    print("\n".join(low or [f"{name}: {actual[name]:.2f}% (floor {floors[name]:.2f}%)" for name in sorted(floors)]))
    return 1 if low else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
