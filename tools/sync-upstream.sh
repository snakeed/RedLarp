#!/usr/bin/env bash
# Rebuilds our AMD branch on the newest upstream LARP.
#
#   tools/sync-upstream.sh [branch]      rebuild (default: the current branch)
#   bash .git/sync-upstream/sync-upstream.sh --continue   after a conflict
#   bash .git/sync-upstream/sync-upstream.sh --abort      give up
# (during a sync the branch being built has no tools/ copy of this script,
# so it runs the one kept beside the sync's state; the conflict message
# prints the exact command)
#   tools/sync-upstream.sh --plan [branch]  only say what a rebuild would do
#
# Base: origin/amd-test (upstream's AMD line), with origin/main merged on top
# when amd-test is behind it. Then our own commits ("the stack": what the
# branch has that neither origin/amd-test nor origin/main has) are picked
# again, in order, except those upstream already has (same subject, or same
# patch). The old tip is kept as refs/sync-backup/<branch>/<date>.
#
# Nothing is pushed. See docs/fork-sync.md for the whole procedure.
#
# Env: UPSTREAM (default origin), UPSTREAM_AMD (amd-test), UPSTREAM_MAIN
# (main), SYNC_TEST=0 to skip `cargo test --workspace`, SYNC_MAIN=0 to
# leave origin/main out (upstream's AMD line only, as its -amd releases ship:
# the conservative build).
set -euo pipefail

UPSTREAM=${UPSTREAM:-origin}
AMD="$UPSTREAM/${UPSTREAM_AMD:-amd-test}"
MAIN="$UPSTREAM/${UPSTREAM_MAIN:-main}"
GITDIR=$(git rev-parse --git-dir)
STATE="$GITDIR/sync-upstream"
WORK=sync-upstream/work
# The branch being built has no copy of this script until our stack is
# picked: a sync in progress runs the copy kept beside its state.
SELF="$STATE/sync-upstream.sh"
RESUME="bash \"$SELF\" --continue"

say() { printf '\n== %s\n' "$*"; }
die() { printf 'sync-upstream: %s\n' "$*" >&2; exit 1; }

# A conflict that rerere resolved from an earlier sync needs no hand.
resolved_by_rerere() {
    [ -z "$(git diff --name-only --diff-filter=U)" ] || return 1
    git add -A >/dev/null
    return 0
}

# Picks the commits listed in $STATE/todo, one per line, removing each as it lands.
pick_rest() {
    while [ -s "$STATE/todo" ]; do
        c=$(head -n1 "$STATE/todo")
        if ! git cherry-pick --allow-empty "$c" >/dev/null 2>&1; then
            if resolved_by_rerere; then
                GIT_EDITOR=true git cherry-pick --continue >/dev/null
                echo "  rerere resolved: $(git log -1 --format=%s "$c")"
            else
                say "conflict picking $(git log -1 --format='%h %s' "$c")"
                git diff --name-only --diff-filter=U | sed 's/^/  /'
                echo "Resolve, 'git add' the files, then: $RESUME"
                exit 1
            fi
        fi
        sed -i '1d' "$STATE/todo"
        echo "$c" >>"$STATE/applied"
    done
}

finish() {
    target=$(cat "$STATE/target")
    git branch -f "$target" HEAD
    git switch -q "$target"
    git branch -D -q "$WORK"
    if [ "${SYNC_TEST:-1}" != 0 ]; then
        say "cargo test --workspace"
        if ! cargo test --workspace --no-fail-fast 2>&1 | grep -E '^test result|FAILED|panicked|^error' | sort | uniq -c; then
            echo "(no test output)"
        fi
    fi
    say "report"
    echo "Branch $target now: $(git log -1 --format='%h %s')"
    if [ "${SYNC_MAIN:-1}" = 0 ]; then
        echo "Base: $(git describe --tags "$AMD" 2>/dev/null || git rev-parse --short "$AMD") only (SYNC_MAIN=0)"
    else
        echo "Base: $(git describe --tags "$AMD" 2>/dev/null || git rev-parse --short "$AMD") + $(git describe --tags "$MAIN" 2>/dev/null || git rev-parse --short "$MAIN")"
    fi
    if [ -s "$STATE/absorbed" ]; then
        echo; echo "Upstream already has these (dropped from the stack; close their PRs if open):"
        sed 's/^/  - /' "$STATE/absorbed"
    fi
    echo; echo "Our stack on top of upstream:"
    if [ "${SYNC_MAIN:-1}" = 0 ]; then
        git log --reverse --no-merges --format='  %h %s' "$target" "^$AMD"
    else
        git log --reverse --no-merges --format='  %h %s' "$target" "^$AMD" "^$MAIN"
    fi
    echo; echo "Old tip kept as $(cat "$STATE/backup")"
    echo "Not pushed. A new branch: git push -u codeberg $target; git push fork $target"
    echo "(an already published one needs --force-with-lease: see docs/fork-sync.md, rule 5)"
    rm -rf "$STATE"
}

case "${1:-}" in
--abort)
    [ -d "$STATE" ] || die "no sync in progress"
    git cherry-pick --abort 2>/dev/null || git merge --abort 2>/dev/null || true
    git switch -q "$(cat "$STATE/target")"
    git branch -D -q "$WORK" 2>/dev/null || true
    rm -rf "$STATE"
    echo "sync aborted"
    exit 0
    ;;
--continue)
    [ -d "$STATE" ] || die "no sync in progress"
    SYNC_MAIN=$(cat "$STATE/sync_main" 2>/dev/null || echo 1)
    if git rev-parse -q --verify CHERRY_PICK_HEAD >/dev/null; then
        GIT_EDITOR=true git cherry-pick --continue >/dev/null
        # The commit just resolved is the todo's first line.
        head -n1 "$STATE/todo" >>"$STATE/applied"
        sed -i '1d' "$STATE/todo"
    elif git rev-parse -q --verify MERGE_HEAD >/dev/null; then
        git commit -q --no-edit
    fi
    pick_rest
    finish
    exit 0
    ;;
--plan) PLAN=1; shift ;;
-*) die "unknown option $1" ;;
esac

[ -d "$STATE" ] && die "a sync is in progress: $RESUME (or --abort)"
[ -z "$(git status --porcelain --untracked-files=no)" ] || die "the working tree has changes; commit or stash them first"

target=${1:-$(git branch --show-current)}
[ -n "$target" ] || die "not on a branch; name the branch to rebuild"
git rev-parse -q --verify "refs/heads/$target" >/dev/null || die "no branch $target"

if [ -n "${PLAN:-}" ]; then
    git fetch -q "$UPSTREAM"
    STATE=$(mktemp -d)
    trap 'rm -rf "$STATE"' EXIT
else
# Remember conflict resolutions across syncs.
git config rerere.enabled true
git config rerere.autoupdate true

say "fetch $UPSTREAM"
git fetch -q "$UPSTREAM"

mkdir -p "$STATE"
echo "$target" >"$STATE/target"
backup="refs/sync-backup/$target/$(date +%Y%m%d-%H%M%S)"
git update-ref "$backup" "$target"
echo "$backup" >"$STATE/backup"
echo "${SYNC_MAIN:-1}" >"$STATE/sync_main"
cp "$0" "$SELF"
fi
: >"$STATE/todo"; : >"$STATE/applied"; : >"$STATE/absorbed"

if [ "${SYNC_MAIN:-1}" = 0 ]; then
    # The base is amd-test alone, so only what amd-test has is upstream's
    # for this build: a commit of ours that upstream took into main only
    # (merged or recreated) is still ours to pick. What the branch got by
    # merging main (the merges' second parents) is not ours.
    say "our stack ($target minus $AMD and the main it merged)"
    merged_main=$(git rev-list --merges "$target" "^$AMD" | sed 's/^\(.*\)$/^\1^2/')
    upstream_subjects=$(git log --format=%s "$AMD")
    absorbed_by_patch=$(git cherry "$AMD" "$target" | sed -n 's/^- //p')
    # shellcheck disable=SC2086 # one ^<merge>^2 per word
    stack=$(git rev-list --reverse --no-merges "$target" "^$AMD" $merged_main)
else
    say "our stack ($target minus $AMD and $MAIN)"
    upstream_subjects=$(git log --format=%s "$AMD" "$MAIN")
    absorbed_by_patch=$(git cherry "$AMD" "$target" | sed -n 's/^- //p'; git cherry "$MAIN" "$target" | sed -n 's/^- //p')
    stack=$(git rev-list --reverse --no-merges "$target" "^$AMD" "^$MAIN")
fi
upstream_bare=$(sed -E 's/ \(#[0-9]+\)$//' <<<"$upstream_subjects")
# A commit and its revert, both in the stack, cancel out: neither is picked.
pairs=" "
for c in $stack; do
    r=$(git log -1 --format=%B "$c" | sed -n 's/^This reverts commit \([0-9a-f]\{7,40\}\).*/\1/p' | head -n1)
    [ -n "$r" ] || continue
    r=$(git rev-parse -q --verify "$r^{commit}" || true)
    if [ -n "$r" ] && grep -q "$r" <<<"$stack"; then
        pairs="$pairs$r $c "
    fi
done
for c in $stack; do
    s=$(git log -1 --format=%s "$c")
    # A third-party PR picked for a test build is titled "PR #N: <title>";
    # upstream merges it as "<title>" or "<title> (#N)".
    bare=$(sed -E 's/^PR #[0-9]+: //; s/ \(#[0-9]+\)$//' <<<"$s")
    if [[ "$pairs" == *" $c "* ]]; then
        echo "  reverted in the stack, dropped: $s"
    elif grep -Fxq -- "$s" <<<"$upstream_subjects" || grep -Fxq -- "$bare" <<<"$upstream_bare" ||
        grep -q "^$c" <<<"$absorbed_by_patch"; then
        echo "  upstream has: $s"
        echo "$s" >>"$STATE/absorbed"
    else
        echo "  ours: $s"
        echo "$c" >>"$STATE/todo"
    fi
done

if [ -n "${PLAN:-}" ]; then
    say "plan"
    echo "Base would be $AMD ($(git describe --tags "$AMD" 2>/dev/null))"
    [ "${SYNC_MAIN:-1}" = 0 ] && echo "without $MAIN (SYNC_MAIN=0)"
    [ "${SYNC_MAIN:-1}" = 0 ] || git merge-base --is-ancestor "$MAIN" "$AMD" || echo "with $MAIN ($(git describe --tags "$MAIN" 2>/dev/null)) merged on top: $(git rev-list --count --no-merges "$MAIN" "^$AMD") commits amd-test lacks"
    echo "$(wc -l <"$STATE/todo") of our commits would be picked again."
    exit 0
fi

say "base: $AMD"
git switch -q -C "$WORK" "$AMD"
if [ "${SYNC_MAIN:-1}" = 0 ]; then
    echo "  $MAIN left out (SYNC_MAIN=0)"
elif ! git merge-base --is-ancestor "$MAIN" "$AMD"; then
    echo "  $AMD is behind $MAIN: merging it"
    if ! git merge -q --no-edit -m "Merge $MAIN ($(git describe --tags "$MAIN" 2>/dev/null || git rev-parse --short "$MAIN")) into $AMD" "$MAIN"; then
        if resolved_by_rerere; then
            git commit -q --no-edit
            echo "  rerere resolved the merge"
        else
            say "conflict merging $MAIN"
            git diff --name-only --diff-filter=U | sed 's/^/  /'
            echo "Resolve, 'git add' the files, then: $RESUME"
            exit 1
        fi
    fi
fi

say "picking our stack"
pick_rest
finish
