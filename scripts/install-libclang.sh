#!/usr/bin/env bash
# Installs libclang's headers and library on a Linux runner [CI-PHASES]. A mirror that hangs is given up on after a minute
# and asked again, so it never uses up the job.
set -euo pipefail

apt() { sudo timeout --kill-after=5 "$1" apt-get -o Acquire::Retries=3 -o Acquire::http::Timeout=15 -o Acquire::https::Timeout=15 "${@:2}"; }

for try in 1 2 3 4; do
  apt 60 update -qq && apt 120 install -y --no-install-recommends libclang-dev && exit 0
  echo "libclang: try $try failed" >&2
  sleep $((try * 5))
done
echo "libclang: four tries failed" >&2
exit 1
