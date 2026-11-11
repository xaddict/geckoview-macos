#!/bin/sh
# Builds the Swift API (firefox/mobile/macos/GeckoView/*.swift) into examples/build/libGeckoView.dylib.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
GECKO=$ROOT/firefox
OBJ=$GECKO/obj-macos
B=$HERE/build
mkdir -p "$B/support"
cp "$GECKO/mobile/macos/GeckoView/GeckoViewSupport/module.modulemap" "$B/support/"
cp "$GECKO/mobile/macos/GeckoView/include/"*.h "$B/support/"
cp "$OBJ/dist/include/GeckoView/GeckoViewSwiftSupport.h" "$OBJ/dist/include/GeckoView/MacBootstrap.h" "$B/support/"
# Same deployment target as XUL (macOS 11), so the library does not demand the build machine's OS.
swiftc -target arm64-apple-macos11.0 -emit-library -emit-module -module-name GeckoView -swift-version 5 \
  -I "$B/support" -Xlinker -install_name -Xlinker @rpath/libGeckoView.dylib \
  -Xlinker -rpath -Xlinker @executable_path "$OBJ/dist/bin/XUL" \
  -o "$B/libGeckoView.dylib" "$GECKO"/mobile/macos/GeckoView/*.swift
