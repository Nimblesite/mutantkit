#!/usr/bin/env python3
"""Every relative link in tracked Markdown must reach a file. Given a folder, every one in its pages must reach a file and its heading."""

from __future__ import annotations

import re
import sys
from pathlib import Path

from repo_files import ROOT, tracked

LINK = re.compile(r"(\]\(|(?:href|src)=\")(?!https?:|mailto:|#)([^)\"\s#]+)")


ANCHOR = re.compile(r'href="([^":#]*)#([^"]+)"')


def documents() -> list[Path]:
    return sorted(Path(sys.argv[1]).resolve().glob("**/*.html")) if len(sys.argv) > 1 else tracked("*.md")


def broken(document: Path) -> list[str]:
    return [target for _, target in LINK.findall(document.read_text(encoding="utf-8")) if not (document.parent / target).exists()]


def lost(page: Path) -> list[str]:
    """The links of a page to a heading that isn't there."""
    links = [(page.parent / target if target else page, anchor) for target, anchor in ANCHOR.findall(page.read_text(encoding="utf-8"))]
    return [f"{target.name}#{anchor}" for target, anchor in links if not target.exists() or f'id="{anchor}"' not in target.read_text(encoding="utf-8")]


def main() -> int:
    problems = [f"{document.relative_to(ROOT)}: {target}" for document in documents() for target in broken(document)]
    problems += [f"{document.relative_to(ROOT)}: {target}" for document in documents() if document.suffix == ".html" for target in lost(document)]
    problems += [] if documents() else ["no document to check"]
    print("\n".join(problems) if problems else f"{len(documents())} documents: every relative link resolves")
    return 1 if problems else 0


if __name__ == "__main__":
    raise SystemExit(main())
