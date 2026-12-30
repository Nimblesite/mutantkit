#!/usr/bin/env bash
# [RELEASE-WEBSITE] Puts the website together in the new folder $1: the pages of site/ beside the design system they use.
# There is nothing to compile. A link to a page, file or heading that isn't there fails it.
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:?usage: site.sh <new folder>}
mkdir -p "$(dirname "$out")"
mkdir "$out"
cp site/* docs/design/{mutantkit.css,guide.css,flight.svg} docs/assets/logo.svg docs/design/marks/fang.png "$out/"
python3 scripts/check-links.py "$out"
