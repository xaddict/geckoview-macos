#!/bin/sh
# Moves the project to a newer Firefox commit:  rebase.sh <commit-sha | branch | tag>   (default: main)
#
# 1. refreshes patches/firefox-geckoview-macos.patch from firefox/ and keeps a copy of it, BASE_COMMIT and the
#    upstream changes in the paths the port is copied from, in patches/previous/<old-base>/
# 2. fetches the new commit, resets firefox/ to it (tracked edits are in the patch; build output is untracked and kept)
# 3. re-applies the patch with a 3-way merge; conflicts are left as markers for you to resolve
# 4. writes the new commit to patches/BASE_COMMIT
# When it reports a clean apply, or after you resolved conflicts, run tools/make-patch.sh, then rebuild (see README,
# "Updating to a newer Firefox"). To go back: tools/rebase.sh <old-base> restores that Firefox commit, then apply the
# saved patch from patches/previous/<old-base>/.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
FF=$ROOT/firefox
REMOTE=${FIREFOX_REMOTE:-https://github.com/mozilla-firefox/firefox}
WANT=${1:-main}
OLD=$(cat "$ROOT/patches/BASE_COMMIT")

[ -d "$FF/.git" ] || { echo "no $FF; run tools/setup.sh first" >&2; exit 1; }

# Resolve a branch or tag name to a commit; a full SHA is used as is.
case $WANT in
  [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]*) NEW=$WANT ;;
  *) NEW=$(git ls-remote "$REMOTE" "refs/heads/$WANT" "refs/tags/$WANT" | head -1 | cut -f1) ;;
esac
[ -n "$NEW" ] || { echo "cannot resolve '$WANT' on $REMOTE" >&2; exit 1; }
[ "$NEW" != "$OLD" ] || echo "note: $NEW is already the base; this re-applies the patch on a clean tree"

# 1. Save everything that is needed to come back.
SAVE=$ROOT/patches/previous/$(echo "$OLD" | cut -c1-12)
mkdir -p "$SAVE"
"$HERE/make-patch.sh" >/dev/null
cp "$ROOT/patches/firefox-geckoview-macos.patch" "$ROOT/patches/BASE_COMMIT" "$SAVE/"
echo "saved the current patch and base in ${SAVE#"$ROOT"/}"

# 2. Fetch both commits (the old one is needed for the 3-way merge) and move to the new one.
git -C "$FF" cat-file -e "$OLD^{commit}" 2>/dev/null || git -C "$FF" fetch --depth 1 --filter=blob:none origin "$OLD"
git -C "$FF" fetch --depth 1 --filter=blob:none origin "$NEW"
NEW=$(git -C "$FF" rev-parse FETCH_HEAD)
DRIFT_PATHS="mobile/ios widget/uikit mobile/shared widget/cocoa"
# shellcheck disable=SC2086
git -C "$FF" diff "$OLD" "$NEW" -- $DRIFT_PATHS > "$SAVE/upstream-drift-to-$(echo "$NEW" | cut -c1-12).diff" || true
echo "upstream changes in the paths the port is copied from:"
# shellcheck disable=SC2086
git -C "$FF" diff --stat "$OLD" "$NEW" -- $DRIFT_PATHS | tail -15
git -C "$FF" reset --hard --quiet "$NEW"
rm -rf "$FF/mobile/macos" "$FF/widget/cocoa/geckoview"   # new files of the patch; they come back with it
cp "$ROOT/patches/mozconfig.macos" "$FF/mozconfig.macos"
echo "$NEW" > "$ROOT/patches/BASE_COMMIT"

# 3. Re-apply.
if git -C "$FF" apply --3way "$SAVE/firefox-geckoview-macos.patch"; then
  echo "patch applied cleanly on $NEW"
else
  echo >&2
  echo "patch applied with conflicts on $NEW. Resolve them in $FF (git -C $FF status; look for <<<<<<<)." >&2
fi
echo "then: review ${SAVE#"$ROOT"/}/upstream-drift-*.diff, tools/make-patch.sh, tools/mach.sh build, rebuild the examples, run the tests"
