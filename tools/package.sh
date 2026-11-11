#!/bin/sh
# Builds a self-contained runtime package from the mobile/macos build output:
#   dist/GeckoView-<version>-macos-arm64/  and  dist/GeckoView-<version>-macos-arm64.tar.gz
# Needs the Gecko build (tools/mach.sh build) to be finished. Version defaults to <date>-<firefox base commit>.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
SRC=$ROOT/firefox/obj-macos/dist/bin
BASE=$(cut -c1-7 "$ROOT/patches/BASE_COMMIT")
VERSION=${VERSION:-$(date +%Y%m%d)-$BASE}
NAME=GeckoView-$VERSION-macos-arm64
OUT=$ROOT/dist/$NAME

[ -f "$SRC/XUL" ] || { echo "no Gecko build found in $SRC; run tools/mach.sh build first" >&2; exit 1; }
"$ROOT/examples/build-lib.sh"
B=$ROOT/examples/build

mkdir -p "$ROOT/dist"
rm -rf "${OUT:?}"
mkdir -p "$OUT/runtime/Contents/MacOS" "$OUT/runtime/Contents/Resources" "$OUT/lib" "$OUT/include" \
  "$OUT/swift/sources" "$OUT/bin" "$OUT/entitlements"

# Runtime: the same MacOS/Resources split Firefox uses, minus test and developer-only programs.
# dist/bin is a tree of symlinks into the source and object directories, so everything is copied
# with -L (dereferenced); a package full of absolute links would only work on this machine.
EXCLUDES="--exclude Test* --exclude gtest --exclude cppunittests --exclude gvhost2 --exclude certutil
  --exclude http3server --exclude ssltunnel --exclude updater.app --exclude xpcshell --exclude pk12util
  --exclude *Server --exclude GenerateOCSPResponse --exclude ShowSSEConfig --exclude WriteArgument
  --exclude fix_stacks.py --exclude dependentlibs.list.gtest"
copy() {  # rsync exit 23 = some files vanished/unreadable (dangling links); tolerated, checked below
  # shellcheck disable=SC2086
  rsync -aL $EXCLUDES "$@" || [ $? -eq 23 ]
}
copy --exclude-from="$HERE/MacOS-files.txt" "$SRC/" "$OUT/runtime/Contents/Resources/"
copy --include-from="$HERE/MacOS-files.txt" --exclude '*' "$SRC/" "$OUT/runtime/Contents/MacOS/"
copy --include-from="$HERE/MacOS-files-copy.in" --exclude '*' "$SRC/" "$OUT/runtime/Contents/MacOS/"
if [ -n "$(find "$OUT/runtime" -type l)" ]; then
  echo "FAILED: symlinks remain in the runtime" >&2; find "$OUT/runtime" -type l | head -5 >&2; exit 1
fi

# Local symbols are not needed at run time; exported symbols stay. Stripping invalidates the
# signature, so re-sign ad hoc to keep the package runnable (sign.sh replaces it with yours).
if [ -z "$NO_STRIP" ]; then
  for f in "$OUT"/runtime/Contents/MacOS/XUL "$OUT"/runtime/Contents/MacOS/*.dylib; do
    strip -x "$f" 2>/dev/null || true
    codesign --force --sign - "$f" >/dev/null 2>&1 || true
  done
fi

# Library, headers, Swift module and sources, entitlements, scripts
cp "$B/libGeckoView.dylib" "$OUT/lib/"
cp "$ROOT"/firefox/mobile/macos/GeckoView/include/*.h "$OUT/include/"
cp -R "$B/GeckoView.swiftmodule" "$OUT/swift/" 2>/dev/null || cp "$B"/GeckoView.swift* "$OUT/swift/" 2>/dev/null || true
cp -R "$B/support" "$OUT/swift/support"
cp "$ROOT"/firefox/mobile/macos/GeckoView/*.swift "$OUT/swift/sources/"
cp "$ROOT"/firefox/mobile/macos/GeckoView/GeckoViewSupport/module.modulemap "$OUT/swift/sources/"
# SwiftPM package (the package directory itself is the Swift package): Swift sources + the C support module
# as source targets, and XUL as a binary target. A SwiftPM executable looks for XUL next to itself
# (rpath @loader_path), which is where bin/embed.sh puts it inside your .app.
mkdir -p "$OUT/Sources/GeckoView" "$OUT/Sources/GeckoViewSupport/include"
cp "$ROOT"/firefox/mobile/macos/GeckoView/*.swift "$OUT/Sources/GeckoView/"
cp "$B/support/GeckoViewSwiftSupport.h" "$B/support/MacBootstrap.h" "$B/support/gecko_view_types.h" \
  "$ROOT/firefox/mobile/macos/GeckoView/GeckoViewSupport/module.modulemap" "$OUT/Sources/GeckoViewSupport/include/"
echo "// SwiftPM needs one source file in a C target; the target only carries the module map and headers." \
  > "$OUT/Sources/GeckoViewSupport/GeckoViewSupport.c"
# XCFramework written by hand (xcodebuild -create-xcframework needs plug-ins that are not always installed).
# The library is a hard link of the runtime's XUL so the archive stores it once.
XCF=$OUT/XUL.xcframework
mkdir -p "$XCF/macos-arm64"
ln "$OUT/runtime/Contents/MacOS/XUL" "$XCF/macos-arm64/libXUL.dylib"
cat > "$XCF/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>AvailableLibraries</key><array><dict>
<key>LibraryIdentifier</key><string>macos-arm64</string>
<key>LibraryPath</key><string>libXUL.dylib</string>
<key>SupportedArchitectures</key><array><string>arm64</string></array>
<key>SupportedPlatform</key><string>macos</string>
</dict></array>
<key>CFBundlePackageType</key><string>XFWK</string>
<key>XCFrameworkFormatVersion</key><string>1.0</string>
</dict></plist>
PL
cp "$HERE/Package.swift.in" "$OUT/Package.swift"
cp "$HERE"/entitlements/*.plist "$OUT/entitlements/"
cp "$HERE/embed.sh" "$HERE/sign.sh" "$OUT/bin/"
cp "$ROOT/firefox/LICENSE" "$OUT/LICENSE-MPL-2.0.txt"
cp "$HERE/package-readme.txt" "$OUT/README.txt"
echo "$VERSION (Firefox base commit $(cat "$ROOT/patches/BASE_COMMIT"))" > "$OUT/VERSION"

( cd "$ROOT/dist" && tar -czf "$NAME.tar.gz" "$NAME" && shasum -a 256 "$NAME.tar.gz" > "$NAME.tar.gz.sha256" )
du -sh "$OUT" "$ROOT/dist/$NAME.tar.gz" | sed "s#$ROOT/##"
echo "package: dist/$NAME"
