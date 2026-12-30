#!/usr/bin/env bash
# [RELEASE-HOMEBREW] Prints the Homebrew formula of a release from its tag and its checked SHA256SUMS.
#   scripts/homebrew-formula.sh <vX.Y.Z> <SHA256SUMS>
set -euo pipefail
[[ $# = 2 && $1 =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "usage: homebrew-formula.sh <vX.Y.Z> <SHA256SUMS>" >&2; exit 2; }
version=${1#v} sums=$2
base=https://github.com/Nimblesite/mutantkit/releases/download/$1
sum() {
  awk -v file="mutantkit-$version-$1.tar.gz" '$2 == file && $1 ~ /^[0-9a-f]+$/ && length($1) == 64 { n++; hash = $1 }
    END { if (n != 1) { print "SHA256SUMS does not name " file " once" > "/dev/stderr"; exit 1 } print hash }' "$sums"
}
mac=$(sum darwin-arm64)
linux=$(sum linux-x64)
cat <<RUBY
class Mutantkit < Formula
  desc "Mutation testing for any language and any test tool"
  homepage "https://github.com/Nimblesite/mutantkit"
  version "$version"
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
    %w[mutantkit mutantkit-python mutantkit-ospreyast mutantkit-antt].each do |program|
      assert_equal "#{program} #{version}", shell_output("#{bin}/#{program} --version").strip
    end
  end
end
RUBY
