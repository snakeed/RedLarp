#!/usr/bin/env bash
# Packages the current release build as a test UPDATE zip.
#
#   tools/package-test.sh <name> [previous-ref]
#
#   <name>          e.g. v1.1.11-amd-redlarp-test1 (see docs/fork-sync.md for
#                   the naming); the zip is larp-<name>-windows-amd-UPDATE.zip
#   [previous-ref]  the build this one replaces, for the cache label
#                   (default: the last -amd tag)
#
# PACKAGE_NOTES=<file> adds that file's text to the LEIA-ME. Commits titled
# "PR #N: ..." or ending in "(#N)" (third-party PRs picked for a test build) are listed apart
# from our own changes; a PR reverted in the branch ('Revert "PR #N: ...')
# is left out of that list.
#
# The upstream base the LEIA-ME names and the stack is counted from:
# origin/amd-test when the branch has it, else the -amd tag the branch is
# built on (a base frozen at a tag while amd-test moved on, docs/fork-sync.md
# rule 6). PACKAGE_BASE=<ref> overrides it.
#
# Build first: cargo build --release -p larp, after removing
# target/shader-replace when switching branches (build.rs does not delete
# replacements a branch no longer has). Output: ../larp-amd-builds/<name>/.
set -euo pipefail

name=${1:?usage: tools/package-test.sh <name> [previous-ref]}
root=$(git rev-parse --show-toplevel)
cd "$root"
prev=${2:-$(git describe --tags --abbrev=0 --match 'v*-amd' HEAD)}
exe=target/release/larp.exe
replace=target/shader-replace
[ -f "$exe" ] || { echo "no $exe: cargo build --release -p larp" >&2; exit 1; }
[ -d "$replace" ] || { echo "no $replace" >&2; exit 1; }
[ "$exe" -nt "$(git rev-parse --git-dir)/HEAD" ] || echo "warning: $exe is older than the last checkout; rebuild?" >&2

if git diff --quiet "$prev" HEAD -- crates/larp-shader crates/larp-gpu/src/shader_cache.rs shaders; then
    cache="NONE ou PARTIAL (nenhuma mudanca no tradutor nem nos shaders substitutos desde $prev)"
else
    cache="FULL em relacao a $prev: o primeiro inicio recompila os shaders. Nao apague a pasta cache\\."
fi

if [ -n "${PACKAGE_BASE:-}" ]; then
    upstream=$PACKAGE_BASE
elif git merge-base --is-ancestor origin/amd-test HEAD; then
    upstream=origin/amd-test
else
    upstream=$(git describe --tags --abbrev=0 --match 'v*-amd' --match 'v*-amd.*' --exclude '*-redlarp*' HEAD)
fi
amd=$(git describe --tags "$upstream" 2>/dev/null || git rev-parse --short "$upstream")
# The newest main release each side has: more in HEAD than in amd-test means
# main was merged on top (the newer build).
main_release() { git describe --tags --abbrev=0 --match 'v[0-9]*.[0-9]*.[0-9]*' --exclude '*-*' "$1" 2>/dev/null || echo "?"; }
main_in=$(main_release HEAD)
if [ "$main_in" != "$(main_release "$upstream")" ]; then
    base="upstream amd-test ($amd) + main $main_in (ainda sem -amd oficial)"
else
    base="so upstream amd-test ($amd); main ate $main_in, como na linha AMD do upstream"
fi
# Ours: neither fork-only, nor a third-party PR ("PR #N: <title>", or an
# upstream commit picked as merged, its title ending in "(#N)"), nor the
# revert of one.
stack=$(git log --reverse --no-merges --format='  - %s' HEAD ^"$upstream" ^origin/main \
    | grep -v -e '^  - fork:' -e '^  - PR #' -e '^  - Revert "PR #' -e ' (#[0-9]*)$' || true)
# Third-party upstream PRs picked for testing, one line per PR, with its
# first commit's title.
prs=$(git log --reverse --no-merges --format='%s' HEAD ^"$upstream" ^origin/main \
    | sed -n -e 's/^PR #\([0-9]*\): \(.*\)/\1 \2/p' -e 's/^\([^R].*\) (#\([0-9]*\))$/\2 \1/p' \
    | awk '!seen[$1]++ { n = $1; $1 = ""; print "  - #" n ":" $0 }')
for n in $(git log --no-merges --format='%s' HEAD ^"$upstream" ^origin/main | sed -n 's/^Revert "PR #\([0-9]*\):.*/\1/p'); do
    prs=$(printf '%s\n' "$prs" | grep -v "^  - #$n:" || true)
done
# PACKAGE_NOTES=<file>: text added to the LEIA-ME as is (switches, tests).
notes=
if [ -n "${PACKAGE_NOTES:-}" ]; then
    notes=$(cat "$PACKAGE_NOTES")
fi

out="$root/../larp-amd-builds/$name"
rm -rf "$out"
mkdir -p "$out/stage/bin"
cp "$exe" "$out/stage/bin/"
cp -r "$replace" "$out/stage/bin/shader-replace"
sha=$(sha256sum "$exe" | cut -d' ' -f1)
cat >"$out/stage/LEIA-ME-$name.txt" <<EOF
RedLarp $name (UPDATE) - Windows, AMD Radeon - build de TESTE

Commit: $(git rev-parse --short HEAD) (branch $(git branch --show-current), codeberg.org/snaked/RedLarp)
Base: $base
Mudancas RedLarp:
$stack
${prs:+
PRs de terceiros incluidos para teste (gamingwithhomie/larp):
$prs
}${notes:+
$notes
}
Cache: $cache

Instalar: extraia por cima de uma pasta Larp\\ AMD existente (substitui
bin\\larp.exe e bin\\shader-replace\\).

SHA-256 bin\\larp.exe: $sha
EOF
zip="larp-$name-windows-amd-UPDATE.zip"
(cd "$out/stage" && powershell.exe -NoProfile -Command "Compress-Archive -Path * -DestinationPath '..\\$zip' -Force")
rm -rf "$out/stage"
echo "$out/$zip"
sha256sum "$out/$zip"
