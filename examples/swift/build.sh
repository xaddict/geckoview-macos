#!/bin/sh
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
"$HERE/../build-lib.sh"
B=$HERE/../build
XUL=$ROOT/firefox/obj-macos/dist/bin/XUL
swiftc -swift-version 5 -I "$B" -I "$B/support" -L "$B" -lGeckoView \
  -Xlinker -rpath -Xlinker @executable_path "$XUL" \
  -o "$B/GeckoViewExample" "$HERE/main.swift" "$HERE/../common/Snapshot.swift" "$HERE/../common/InputDriver.swift"
"$ROOT/tools/make_bundle.sh" GeckoViewExample "$B/GeckoViewExample" "$B/libGeckoView.dylib"
