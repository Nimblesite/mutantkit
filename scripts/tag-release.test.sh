#!/usr/bin/env bash
# [RELEASE-DISPATCH] tag-release.sh against a GitHub that answers what each case plants: it tags one good commit, and
# refuses everything else before it writes anything, an existing tag before it asks GitHub for more. Prints "<n> cases, <m> failed".
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/gh" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$CALLS"
case "$*" in
  *matching-refs*) printf '%s\n' "$TAGS" ;;
  *compare*) echo "$PLACE" ;;
  *runs\?head_sha="$GREEN"\&*) printf 'failure\nsuccess\n' ;;
  *runs*) echo failure ;;
esac
EOF
cp "$here/tag-release.sh" "$work/"
cat > "$work/release-version.sh" <<'EOF'
#!/usr/bin/env bash
exit "$REPORTED"
EOF
chmod +x "$work/gh" "$work/release-version.sh"
good=1111111111111111111111111111111111111111
cases=0 failed=0
# run <what> <words expected in the output> <tag> <VAR=value>...
run() {
  local what=$1 words=$2 tag=$3 out code wrote; shift 3
  : > "$work/calls"
  out=$(env PATH="$work:$PATH" CALLS="$work/calls" GITHUB_REPOSITORY=o/r GITHUB_REF=refs/heads/main GITHUB_SHA=$good TAG="$tag" \
    TAGS= PLACE=ahead GREEN=$good REPORTED=0 "$@" bash "$work/tag-release.sh" 2>&1); code=$?
  wrote=$(grep -c -- '-X POST' "$work/calls")
  cases=$((cases + 1))
  local want=1 posts=0; case $words in "$tag is"*) want=0 posts=2 ;; esac
  if [ "$code" != "$want" ] || [ "$wrote" != "$posts" ] || [[ "$out" != *"$words"* ]]; then
    failed=$((failed + 1)); echo "FAIL $what: exit $code, $wrote writes: $out"
  fi
}
run "a commit with green CI" "v1.2.3 is $good" v1.2.3
grep -qF "git/refs -f ref=refs/tags/v1.2.3 -f sha=$good" "$work/calls" || { failed=$((failed + 1)); echo "FAIL the tag names another commit"; }
grep -qF "release.yml/dispatches -f ref=v1.2.3 " <<< "$(tail -1 "$work/calls")" || { failed=$((failed + 1)); echo "FAIL the release does not run on the tag"; }
run "main's own head" "v1.2.3 is $good" v1.2.3 PLACE=identical
run "a longer version that starts the same" "v1.2.3 is $good" v1.2.3 TAGS=refs/tags/v1.2.30
run "a tag that exists" "exists already" v1.2.3 "TAGS=refs/tags/v1.2.30"$'\n'"refs/tags/v1.2.3"
run "a tag that exists, with everything else wrong" "exists already" v1.2.3 TAGS=refs/tags/v1.2.3 GITHUB_REF=refs/heads/other PLACE=diverged GREEN=none
[ "$(wc -l < "$work/calls")" -eq 1 ] || { failed=$((failed + 1)); echo "FAIL the tag is not the first check"; }
run "a commit that isn't on main" "not on main (diverged)" v1.2.3 PLACE=diverged
run "a commit ahead of main" "not on main (behind)" v1.2.3 PLACE=behind
run "red CI" "CI hasn't passed" v1.2.3 GREEN=none
run "a tag that is not the commit's version" "is not the version" v1.2.3 REPORTED=1
run "another branch" "Start this on main" v1.2.3 GITHUB_REF=refs/heads/other
for tag in 1.2.3 v1.2 v1.2.3-rc1 'v1.2.3;id' ''; do run "the tag '$tag'" "is not a version" "$tag"; done
echo "$cases cases, $failed failed"
[ "$failed" = 0 ]
