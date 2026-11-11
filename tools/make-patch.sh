#!/bin/sh
# Regenerates patches/firefox-geckoview-macos.patch from the working tree in firefox/.
# The patch is against the commit in patches/BASE_COMMIT and contains modified files plus the new
# directories firefox/mobile/macos and firefox/widget/cocoa/geckoview. Run it after every change
# to firefox/ (build output, logs and mozconfig files are not included).
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
OUT=$ROOT/patches/firefox-geckoview-macos.patch
mkdir -p "$ROOT/patches"
cd "$ROOT/firefox"
BASE=$(cat "$ROOT/patches/BASE_COMMIT" 2>/dev/null || git rev-parse HEAD)
git rev-parse --verify "$BASE^{commit}" >/dev/null
{
  git diff "$BASE" -- . ':(exclude)obj-*' ':(exclude)artifacts'
  for f in $(git ls-files --others --exclude-standard -- mobile/macos widget/cocoa/geckoview); do
    git diff --no-index -- /dev/null "$f" || true
  done
} > "$OUT"
echo "$BASE" > "$ROOT/patches/BASE_COMMIT"
echo "wrote $OUT ($(wc -l < "$OUT") lines, base $BASE)"
