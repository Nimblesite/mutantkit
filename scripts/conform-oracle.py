"""Independent oracle for the conformance fixture [CONFORM-SUITE]: proves its expected survivors by splicing each
mutant from a generator reply into a fresh copy of the project and running the project's test command.

Usage: oracle.py <project> <reply.json>. Prints one line per surviving mutant, sorted.
"""

import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

DEADLINE_SECONDS = 30


def survives(project: Path, mutant: dict) -> bool:
    with tempfile.TemporaryDirectory() as scratch:
        copy = Path(scratch) / "project"
        shutil.copytree(project, copy)
        target = copy / mutant["file"]
        source = target.read_bytes()
        start, end = mutant["span"]["startByte"], mutant["span"]["endByte"]
        if source[start:end] != mutant["original"].encode():
            sys.exit(f"{mutant['id']}: original is not at its span")
        target.write_bytes(source[:start] + mutant["replacement"].encode() + source[end:])
        run = subprocess.run(["sh", "test.sh"], cwd=copy, capture_output=True, timeout=DEADLINE_SECONDS, check=False)
        return run.returncode == 0


def line(mutant: dict) -> str:
    span = mutant["span"]
    return f"{mutant['file']}:{span['startLine']}:{span['startColumn']} {mutant['operatorId']}: `{mutant['original']}` -> `{mutant['replacement']}`"


def main(project: Path, reply: Path) -> None:
    if subprocess.run(["sh", "test.sh"], cwd=project, capture_output=True, check=False).returncode != 0:
        sys.exit("red baseline: the fixture's tests fail unmutated")
    mutants = json.loads(reply.read_text(encoding="utf-8"))["Generated"]["mutants"]
    survivors = sorted(line(m) for m in mutants if survives(project, m))
    if len(survivors) == len(mutants):
        sys.exit("every mutant survived: the fixture's tests test nothing")
    print("\n".join(survivors))


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]))
