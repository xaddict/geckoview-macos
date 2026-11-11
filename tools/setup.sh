#!/bin/sh
# One-time setup on a new Mac: fetches Firefox at the commit in patches/BASE_COMMIT into ./firefox,
# applies patches/firefox-geckoview-macos.patch and installs the mozconfig.
# Needs: git, a Python >= 3.10 for mach later on. See README.md for the full list.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
BASE=$(cat "$ROOT/patches/BASE_COMMIT")
REMOTE=${FIREFOX_REMOTE:-https://github.com/mozilla-firefox/firefox}

if [ -d "$ROOT/firefox/.git" ]; then
  echo "firefox/ already exists; skipping the fetch"
else
  git init "$ROOT/firefox"
  git -C "$ROOT/firefox" remote add origin "$REMOTE"
  # Fetching a single commit, blobless, keeps the download small (about 6 GB checked out).
  git -C "$ROOT/firefox" fetch --depth 1 --filter=blob:none origin "$BASE"
  git -C "$ROOT/firefox" checkout --quiet FETCH_HEAD
fi

cd "$ROOT/firefox"
if git apply --check "$ROOT/patches/firefox-geckoview-macos.patch" 2>/dev/null; then
  git apply "$ROOT/patches/firefox-geckoview-macos.patch"
  echo "applied patches/firefox-geckoview-macos.patch"
else
  echo "patch does not apply cleanly (already applied, or firefox/ is not at $BASE)" >&2
fi
cp "$ROOT/patches/mozconfig.macos" "$ROOT/firefox/mozconfig.macos"
echo "next: tools/mach.sh bootstrap --application-choice=browser, then tools/mach.sh build"
