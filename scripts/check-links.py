#!/usr/bin/env python3
"""Every relative link in tracked Markdown must reach a file."""

from __future__ import annotations

import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LINK = re.compile(r"(\]\(|(?:href|src)=\")(?!https?:|mailto:|#)([^)\"\s#]+)")


def documents() -> list[Path]:
    listed = subprocess.run(["git", "ls-files", "-co", "--exclude-standard", "*.md"], cwd=ROOT, capture_output=True, text=True, check=True).stdout
    return [ROOT / name for name in listed.splitlines() if (ROOT / name).is_file()]


def broken(document: Path) -> list[str]:
    return [target for _, target in LINK.findall(document.read_text(encoding="utf-8")) if not (document.parent / target).exists()]


def main() -> int:
    problems = [f"{document.relative_to(ROOT)}: {target}" for document in documents() for target in broken(document)]
    print("\n".join(problems) if problems else f"{len(documents())} documents: every relative link resolves")
    return 1 if problems else 0


if __name__ == "__main__":
    raise SystemExit(main())
