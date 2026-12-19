#!/usr/bin/env python3
"""The model and the engine name no language and no test tool outside comments [ARCH-ROLES].

Usage: check-neutral.py [file...]. With no files, checks every tracked file under the neutral roots.
"""

from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NEUTRAL_ROOTS = ("docs/models", "src/osprey/packages/model", "src/osprey/packages/engine")
COMMENT = {".td": "#", ".toml": "#", ".osp": "//", ".ospml": "//"}
"""How a line comment starts, per extension. A neutral file of another kind fails until its rule is added here."""
NAMED = frozenset(
    {
        "dart",
        "flutter",
        "osprey",
        "python",
        "rust",
        "java",
        "kotlin",
        "swift",
        "golang",
        "javascript",
        "typescript",
        "csharp",
        "fsharp",
        "ruby",
        "php",
        "scala",
        "haskell",
        "elixir",
        "erlang",
        "clojure",
        "cpp",
        "pytest",
        "jest",
        "junit",
        "xunit",
        "nunit",
        "mocha",
        "vitest",
        "rspec",
        "cargo",
        "npm",
        "gradle",
        "maven",
        "pitest",
        "stryker",
        "treesitter",
    }
)
"""Languages and test tools. They belong to generators, runners and presets, never to the engine or the model."""
WORD = re.compile(r"[A-Z]+(?![a-z])|[A-Z]?[a-z]+|\d+")


def words(code: str) -> list[str]:
    """Each identifier split on case and separators, lower-cased, plus each adjacent pair joined (`TreeSitter`)."""
    parts = [w.lower() for w in WORD.findall(code)]
    return parts + [a + b for a, b in zip(parts, parts[1:], strict=False)]


def findings(path: Path) -> list[str]:
    marker = COMMENT.get(path.suffix)
    if marker is None:
        return [f"{path}: no comment rule for {path.suffix or 'files without an extension'}; add one to COMMENT"]
    found = []
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        named = sorted(set(words(line.split(marker, 1)[0])) & NAMED)
        found += [f"{path}:{number}: names {name}" for name in named]
    return found


def tracked() -> list[Path]:
    listed = subprocess.run(["git", "ls-files", "-co", "--exclude-standard", *NEUTRAL_ROOTS], cwd=ROOT, capture_output=True, text=True, check=True).stdout
    return [ROOT / name for name in listed.splitlines() if (ROOT / name).is_file()]


def main(argv: list[str]) -> int:
    files = [Path(a) for a in argv] or tracked()
    found = [f for path in files for f in findings(path)]
    print("\n".join(found) or f"{len(files)} neutral files: no language or test tool named")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
