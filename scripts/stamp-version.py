#!/usr/bin/env python3
"""[RELEASE-VERSION] The source says 0.0.0-dev everywhere; a release stamps its tag into the runner's tree, never into git.

stamp-version.py --check           every carrier says 0.0.0-dev
stamp-version.py <vX.Y.Z> [root]   write X.Y.Z into every carrier
"""

import pathlib
import re
import sys

DEV = "0.0.0-dev"
TAG = re.compile(r"v(\d+\.\d+\.\d+)")
# Where the version is written: the files, and the line around it. Each file has exactly one such line.
CARRIERS = (
    ("src/osprey/packages/*/osprey.toml", 'version = "{}"'),
    ("src/osprey/packages/engine/src/run.ospml", 'engineVersion () = "{}"'),
    ("src/osprey/packages/generator-[!s]*/src/operators.ospml", 'generatorVersion () = "{}"'),
    ("scripts/crush-events.py", 'TOOL_VERSION = "{}"'),
    ("shipwright.json", '    "version": "{}",'),
)


def carriers(root: pathlib.Path):
    for pattern, line in CARRIERS:
        files = sorted(root.glob(pattern))
        if not files:
            sys.exit(f"no file matches {pattern} [RELEASE-VERSION]")
        for file in files:
            yield file, line


def stamp(root: pathlib.Path, version: str) -> int:
    """Write version over the dev version, or only check that it is there when version is DEV."""
    texts = []
    for file, line in carriers(root):
        text = file.read_text(encoding="utf-8")
        if text.splitlines().count(line.format(DEV)) != 1:
            sys.exit(f"{file} does not say {line.format(DEV)!r} once [RELEASE-VERSION]")
        texts.append((file, text.replace(line.format(DEV), line.format(version))))
    if version != DEV:
        for file, text in texts:
            file.write_text(text, encoding="utf-8", newline="\n")
    return len(texts)


def main(argv: list[str]) -> None:
    root = pathlib.Path(argv[2] if len(argv) > 2 else pathlib.Path(__file__).parent.parent)
    tag = TAG.fullmatch(argv[1]) if len(argv) > 1 else None
    if argv[1:2] != ["--check"] and tag is None:
        sys.exit("usage: stamp-version.py --check | <vX.Y.Z> [root]")
    version = tag.group(1) if tag else DEV
    print(f"{stamp(root, version)} files say {version}")


main(sys.argv)
