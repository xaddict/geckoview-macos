#!/bin/sh
# Opens the Swift example on the input test page for manual checks (hover, cursor changes,
# scrolling, right-click, drag and drop). The page shows the events it receives in the corner.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
[ -x "$ROOT/firefox/obj-macos/dist/GeckoViewExample.app/Contents/MacOS/GeckoViewExample" ] || "$HERE/swift/build.sh"
GV_URL=file://$HERE/common/input-test.html \
  exec "$ROOT/firefox/obj-macos/dist/GeckoViewExample.app/Contents/MacOS/GeckoViewExample" \
  --no-remote --profile "$(mktemp -d)"
