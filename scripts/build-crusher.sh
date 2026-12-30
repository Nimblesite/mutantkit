#!/usr/bin/env bash
# [PROVER-BINARY] Compiles the Lean check in src/lean to programs. Interpreted, Lean takes longer to read them than to run them.
#   scripts/build-crusher.sh <folder>
# The folder gets bin/ (one program for each question), lib/ (the modules that those programs load again) and VERSION. A folder
# that holds the build of these very sources is left as it is.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$1"
out=$(cd "$1" && pwd)
lean=$("$here/scripts/pinned-lean.sh")
case "$lean" in */*) PATH=$(dirname "$lean"):$PATH ;; esac
PATH=$(lean --print-prefix)/bin:$PATH # `lean` alone can be a wrapper with no compiler beside it
sources=("$here"/src/lean/*.lean)
want=$(cat "$here/scripts/pins" "$0" "${sources[@]}" | git hash-object --stdin)
[ "$(cat "$out/BUILD" 2> /dev/null || true)" != "$want" ] || exit 0
if command -v flock > /dev/null 2>&1; then
  exec 9> "$out/.build.lock"
  flock 9
  [ "$(cat "$out/BUILD" 2> /dev/null || true)" != "$want" ] || exit 0
fi

work=$(mktemp -d "$out/.work.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$out/bin" "$out/lib" "$work/bin"
cp "${sources[@]}" "$work/"

cd "$work"
export LEAN_PATH=$work
libraries=(Sampling Useless Copies Inputs Judge Edits)
programs=(Breaks Audit Compiles Stated Holes Crush Apart Beside Small Unique)
for module in "${libraries[@]}"; do lean -o "$module.olean" -c "$module.c" "$module.lean" >&2; done
printf '%s\n' "${programs[@]}" | xargs -P 3 -I{} lean -c {}.c {}.lean >&2
printf '%s\n' "${libraries[@]}" "${programs[@]}" | xargs -P 4 -I{} leanc -O2 -c -o {}.o {}.c
# Lean worker threads default to an 8 MB stack regardless of `ulimit -s`; raise to 64/128 MB (demand-paged) for deep terms.
cat > stack.c << 'EOF'
#if !defined(_WIN32)
#include <stddef.h>
extern void _ZN4lean7lthread21set_thread_stack_sizeEm(size_t);
__attribute__((constructor)) static void mutantkit_worker_stack(void) {
#if defined(__APPLE__)
  _ZN4lean7lthread21set_thread_stack_sizeEm(64UL * 1024UL * 1024UL);
#else
  _ZN4lean7lthread21set_thread_stack_sizeEm(128UL * 1024UL * 1024UL);
#endif
}
#endif
EOF
leanc -O2 -c -o stack.o stack.c
# The programs load the proofs as Lean does, so they use the toolchain's own libraries and find each other's names at run time.
# macOS takes DYLD_LIBRARY_PATH away from whatever /usr/bin/xargs starts, so there each program holds the path itself.
rpath=()
[ "$(uname -s)" != Darwin ] || rpath=(-Wl,-rpath,"$(lean --print-prefix)/lib/lean")
for program in "${programs[@]}"; do
  objects=(stack.o)
  while read -r module; do objects+=("$module.o"); done < <(needs() {
    sed -n 's/^import //p' "$1.lean" | while read -r one; do [ ! -f "$one.c" ] || { echo "$one"; needs "$one"; }; done; }; needs "$program" | sort -u)
  lower=$(tr '[:upper:]' '[:lower:]' <<< "$program")
  leanc -rdynamic ${rpath[@]+"${rpath[@]}"} -o "$work/bin/$lower" "$program.o" "${objects[@]}" -lleanshared_1 -lleanshared -lInit_shared
  mv -f "$work/bin/$lower" "$out/bin/$lower"
done
for olean in Sampling.olean Useless.olean; do
  cp "$olean" "$work/$olean.stage"
  mv -f "$work/$olean.stage" "$out/lib/$olean"
done
lean --version | sed -E 's/.*version ([0-9.]+).*/\1/' > "$work/LEAN_VERSION"
mv -f "$work/LEAN_VERSION" "$out/lib/LEAN_VERSION"
echo "$want" > "$work/BUILD"
mv -f "$work/BUILD" "$out/BUILD"
