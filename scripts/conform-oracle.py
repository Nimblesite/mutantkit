"""Independent oracle for the conformance fixture [CONFORM-SUITE]: proves its expected survivors by splicing each
mutant from a run's events.jsonl into a fresh copy of the project and running the project's test command.

Usage: conform-oracle.py <project> <events.jsonl> [--build <cmd...>] [--test <cmd...>].
Prints one line per surviving mutant, sorted.
"""

import json
import shutil
import subprocess
import sys
import tempfile
from collections.abc import Iterator
from contextlib import contextmanager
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


@contextmanager
def scratch_copy(project: Path) -> Iterator[Path]:
    with tempfile.TemporaryDirectory() as scratch:
        yield Path(shutil.copytree(project, Path(scratch) / "project"))


def survives(project: Path, mutant: dict, build: list[str] | None, test: list[str]) -> bool:
    with scratch_copy(project) as copy:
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


def mutants_from_events(events_path: Path) -> list[dict]:
    mutants = []
    for raw in events_path.read_text(encoding="utf-8").splitlines():
        if not raw.strip():
            continue
        event = json.loads(raw)
        finished = event.get("MutantFinished")
        if finished is not None and not (isinstance(finished["status"], dict) and "Ignored" in finished["status"]):
            mutants.append(finished["mutant"])
    return mutants


def main(argv: list[str]) -> None:
    project, events_path = Path(argv[0]), Path(argv[1])
    build, test = parse_commands(argv[2:])
    with scratch_copy(project) as copy:
        if build is not None and subprocess.run(build, cwd=copy, capture_output=True, check=False).returncode != 0:
            sys.exit("red baseline: the fixture's build fails unmutated")
        if subprocess.run(test, cwd=copy, capture_output=True, check=False).returncode != 0:
            sys.exit("red baseline: the fixture's tests fail unmutated")
    mutants = mutants_from_events(events_path)
    survivors = sorted(line(m) for m in mutants if survives(project, m, build, test))
    if len(survivors) == len(mutants):
        sys.exit("every mutant survived: the fixture's tests test nothing")
    print("\n".join(survivors))


if __name__ == "__main__":
    main(sys.argv[1:])
