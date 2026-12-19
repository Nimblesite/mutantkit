#!/usr/bin/env python3
"""Every spec ID and research key cited anywhere is defined in docs/specs, and no spec ID is defined twice [DOCS-SPEC-IDS]."""

from __future__ import annotations

import re
import subprocess
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SLUG = r"[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)+"
DEFINED = re.compile(rf"^#+ .*\[({SLUG})\]\s*$", re.MULTILINE)
CITED = re.compile(rf"\[({SLUG})\]")
FOREIGN = {
    "GROUP-TOPIC",
    "PLAN-MAP",
    "CI-PUSH-LOCK",
    "REPO-NO-ARTIFACTS",
    "CI-LINT",
    "CI-PHASES",
    "TMC-SYNC",
    "FAILURE-EXPLICIT",
    "DOCS-SPEC-IDS",
    "COVERAGE-RATCHET",
}
"""Workflow rules defined by AGENTS.md, docs/plans/README.md and the skills, not by the product specs."""
OSPREY = re.compile(r"^(BUILTIN|TESTING|TARGET|RUN|FFI|EXPAND)-")
NAME = r"[A-Z][A-Za-z]+(?:19|20)\d\d[ab]?"
KEY = re.compile(rf"\[({NAME})\]")
"""A research key as cited: `[Offutt1996]`."""
KEY_ROW = re.compile(rf"^\| ({NAME}) \|", re.MULTILINE)


def texts(pattern: str) -> dict[str, str]:
    listed = subprocess.run(["git", "ls-files", "-co", "--exclude-standard", pattern], cwd=ROOT, capture_output=True, text=True, check=True).stdout
    return {name: (ROOT / name).read_text(encoding="utf-8") for name in listed.splitlines() if (ROOT / name).is_file()}


def known(found: str, defined: Counter[str]) -> bool:
    return found in defined or found in FOREIGN or bool(OSPREY.match(found))


def missing(pattern: re.Pattern[str], accept, where: str) -> list[str]:
    cited = sorted({(name, found) for name, text in texts("*.md").items() for found in pattern.findall(text)})
    return [f"{name}: [{found}] is not defined in {where}" for name, found in cited if not accept(found)]


def main() -> int:
    defined = Counter(found for text in texts("docs/specs/*.md").values() for found in DEFINED.findall(text))
    keys = set(KEY_ROW.findall((ROOT / "docs/specs/research.md").read_text(encoding="utf-8")))
    problems = [f"defined {count} times: [{name}]" for name, count in defined.items() if count > 1]
    problems += missing(CITED, lambda found: known(found, defined), "docs/specs")
    problems += missing(KEY, keys.__contains__, "docs/specs/research.md")
    print("\n".join(problems) if problems else f"{len(defined)} spec IDs and {len(keys)} research keys: each defined once, every citation resolves")
    return 1 if problems else 0


if __name__ == "__main__":
    raise SystemExit(main())
