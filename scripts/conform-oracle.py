"""Independent oracle for the conformance fixture [CONFORM-SUITE]: proves its expected survivors by splicing each
mutant from a generator reply into a fresh copy of the project and running the project's test command.

Usage: conform-oracle.py <project> <reply.json> [--build <cmd...>] [--test <cmd...>].
Prints one line per surviving mutant, sorted.
"""

import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

DEADLINE_SECONDS = 30


def parse_commands(argv: list[str]) -> tuple[list[str] | None, list[str]]:
    build: list[str] | None = None
    test: list[str] = []
    mode: str | None = None
    for arg in argv:
        if arg == "--build":
            build, mode = [], "build"
        elif arg == "--test":
            test, mode = [], "test"
        elif mode == "build" and build is not None:
            build.append(arg)
        elif mode == "test":
            test.append(arg)
        else:
            sys.exit(f"unexpected argument: {arg}")
    return build or None, test or ["sh", "test.sh"]


def survives(project: Path, mutant: dict, build: list[str] | None, test: list[str]) -> bool:
    with tempfile.TemporaryDirectory() as scratch:
        copy = Path(scratch) / "project"
        shutil.copytree(project, copy)
        target = copy / mutant["file"]
        source = target.read_bytes()
        start, end = mutant["span"]["startByte"], mutant["span"]["endByte"]
        if source[start:end] != mutant["original"].encode():
            sys.exit(f"{mutant['id']}: original is not at its span")
        target.write_bytes(source[:start] + mutant["replacement"].encode() + source[end:])
        if build is not None and subprocess.run(build, cwd=copy, capture_output=True, timeout=DEADLINE_SECONDS, check=False).returncode != 0:
            return False
        run = subprocess.run(test, cwd=copy, capture_output=True, timeout=DEADLINE_SECONDS, check=False)
        return run.returncode == 0


def line(mutant: dict) -> str:
    span = mutant["span"]
    return f"{mutant['file']}:{span['startLine']}:{span['startColumn']} {mutant['operatorId']}: `{mutant['original']}` -> `{mutant['replacement']}`"


def main(argv: list[str]) -> None:
    project, reply = Path(argv[0]), Path(argv[1])
    build, test = parse_commands(argv[2:])
    if build is not None and subprocess.run(build, cwd=project, capture_output=True, check=False).returncode != 0:
        sys.exit("red baseline: the fixture's build fails unmutated")
    if subprocess.run(test, cwd=project, capture_output=True, check=False).returncode != 0:
        sys.exit("red baseline: the fixture's tests fail unmutated")
    mutants = json.loads(reply.read_text(encoding="utf-8"))["Generated"]["mutants"]
    survivors = sorted(line(m) for m in mutants if survives(project, m, build, test))
    if len(survivors) == len(mutants):
        sys.exit("every mutant survived: the fixture's tests test nothing")
    print("\n".join(survivors))


if __name__ == "__main__":
    main(sys.argv[1:])
