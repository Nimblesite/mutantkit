#!/usr/bin/env bash
# Usage: fetch-pinned.sh <url> <sha256> <dir>. Downloads a release archive (.tar.gz or .tar.zst), refuses it unless its SHA-256 is
# the pinned one, and unpacks it into <dir> once; a later call finds <dir> and downloads nothing. Every pinned tool
# MutantKit installs comes through here (.agents/rules/ci.md).
set -euo pipefail
url=$1 want=$2 dir=$3

[ -d "$dir" ] && exit 0
mkdir -p "$(dirname "$dir")"
fetch="${dir}.fetch-$$"
part="${dir}.part-$$"
trap 'rm -rf "$fetch" "$part"' EXIT
mkdir -p "$fetch"
curl -fsSL -o "$fetch/archive" "$url"
if command -v sha256sum >/dev/null; then
  got=$(sha256sum "$fetch/archive" | cut -d' ' -f1)
else
  got=$(shasum -a 256 "$fetch/archive" | cut -d' ' -f1)
fi
[ "$got" = "$want" ] || { echo "$url SHA-256 is $got, expected $want" >&2; exit 1; }
mkdir -p "$part"
tar -xf "$fetch/archive" -C "$part"
mv "$part" "$dir"
