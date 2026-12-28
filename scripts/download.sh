#!/usr/bin/env bash
# Usage: download.sh <url> <sha256> <file>. Downloads one file and refuses it unless its SHA-256 is the pinned one. A file
# already there is checked again and not downloaded. A server that answers "busy" or drops the line is asked again: that
# says nothing about the code. Every download comes through here (.agents/rules/ci.md).
set -euo pipefail
url=$1 want=$2 file=$3
part=$file.part-$$
trap 'rm -f "$part"' EXIT
sha() { if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }
if [ ! -f "$file" ]; then
  curl -fsSL --retry 6 --retry-all-errors --retry-max-time 120 -o "$part" "$url"
  mv "$part" "$file"
fi
got=$(sha "$file")
[ "$got" = "$want" ] || { rm -f "$file"; echo "$url SHA-256 is $got, expected $want" >&2; exit 1; }
