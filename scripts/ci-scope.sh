#!/usr/bin/env bash
# [CI-PHASES] Reads the changed files, one on each line, and prints `code=false` when every one is a page of the website, which
# no build, test or proof reads. Anything else, or no file at all, is `code=true`: when in doubt, everything runs.
set -euo pipefail
changed=$(cat)
if [ -n "$changed" ] && ! grep -qv '^site/' <<< "$changed"; then echo code=false; else echo code=true; fi
