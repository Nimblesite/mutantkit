#!/usr/bin/env bash
# [RELEASE-HOMEBREW] [RELEASE-SCOOP] Prints the Homebrew formula or the Scoop manifest of a release from its tag and its
# checked SHA256SUMS.
#   scripts/package-manifest.sh <homebrew|scoop> <vX.Y.Z> <SHA256SUMS>
set -euo pipefail
[[ $# = 3 && $1 =~ ^(homebrew|scoop)$ && $2 =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
  { echo "usage: package-manifest.sh <homebrew|scoop> <vX.Y.Z> <SHA256SUMS>" >&2; exit 2; }
version=${2#v} sums=$3
base=https://github.com/Nimblesite/mutantkit/releases/download/$2
programs=(mutantkit mutantkit-python mutantkit-ospreyast mutantkit-antt)
sum() {
  awk -v file="mutantkit-$version-$1.tar.gz" '$2 == file && $1 ~ /^[0-9a-f]+$/ && length($1) == 64 { n++; hash = $1 }
    END { if (n != 1) { print "SHA256SUMS does not name " file " once" > "/dev/stderr"; exit 1 } print hash }' "$sums"
}

homebrew() {
  mac=$(sum darwin-arm64)
  linux=$(sum linux-x64)
  cat <<RUBY
class Mutantkit < Formula
  desc "Mutation testing for any language and any test tool"
  homepage "https://github.com/Nimblesite/mutantkit"
  license "MIT"

  on_macos do
    on_arm do
      url "$base/mutantkit-$version-darwin-arm64.tar.gz"
      sha256 "$mac"
    end
  end

  on_linux do
    on_intel do
      url "$base/mutantkit-$version-linux-x64.tar.gz"
      sha256 "$linux"
    end
  end

  def install
    bin.install Dir["mutantkit*"]
  end

  test do
    %w[${programs[*]}].each do |program|
      assert_equal "#{program} #{version}", shell_output("#{bin}/#{program} --version").strip
    end
  end
end
RUBY
}

scoop() {
  windows=$(sum win32-x64)
  bins=$(printf '"%s.exe", ' "${programs[@]}")
  cat <<JSON
{
  "version": "$version",
  "description": "Mutation testing for any language and any test tool",
  "homepage": "https://github.com/Nimblesite/mutantkit",
  "license": "MIT",
  "notes": "MutantKit runs find, cp, stat, realpath, touch, cksum and perl: start it from Git Bash or MSYS2, whose tools come before System32 on PATH.",
  "architecture": {
    "64bit": {
      "url": "$base/mutantkit-$version-win32-x64.tar.gz",
      "hash": "$windows",
      "extract_dir": "mutantkit-$version-win32-x64"
    }
  },
  "bin": [${bins%, }]
}
JSON
}

"$1"
