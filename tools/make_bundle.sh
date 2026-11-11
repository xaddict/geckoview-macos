#!/bin/sh
# Assembles a runnable Gecko app bundle from the mobile/macos build output:
#   make_bundle.sh <AppName> <executable> [extra files for Contents/MacOS ...]
# Gecko locates its resources from the executable's own bundle, so the host executable has to
# live in <AppName>.app/Contents/MacOS next to XUL, with the rest in Contents/Resources.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
SRC=$ROOT/firefox/obj-macos/dist/bin
NAME=${1:?usage: make_bundle.sh AppName executable [extra files...]}
EXE=${2:?usage: make_bundle.sh AppName executable [extra files...]}
shift 2
APP=$ROOT/firefox/obj-macos/dist/$NAME.app

# Start from a clean bundle; the path is always <objdir>/dist/<AppName>.app.
rm -rf "${APP:?}"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Everything not listed in MacOS-files.txt is a resource (the list is Firefox's own bundle layout).
# dist/bin is a tree of symlinks into the source/object directories; -L copies the real files so the
# bundle can be moved and signed. (rsync exit 23 = dangling links, tolerated.)
rsync -aL --exclude 'Test*' --exclude gtest --exclude cppunittests --exclude gvhost2 \
  --exclude-from="$HERE/MacOS-files.txt" "$SRC/" "$APP/Contents/Resources/" || [ $? -eq 23 ]
rsync -aL --include-from="$HERE/MacOS-files.txt" --exclude '*' "$SRC/" "$APP/Contents/MacOS/" || [ $? -eq 23 ]
rsync -aL --include-from="$HERE/MacOS-files-copy.in" --exclude '*' "$SRC/" "$APP/Contents/MacOS/" || true
# The examples open this page by default (test-page.html links to test-page-2.html).
cp "$ROOT"/examples/common/test-page.html "$ROOT"/examples/common/test-page-2.html "$APP/Contents/Resources/" 2>/dev/null || true
cp "$EXE" "$APP/Contents/MacOS/$(basename "$EXE")"
for f in "$@"; do cp "$f" "$APP/Contents/MacOS/"; done
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$(basename "$EXE")</string>
<key>CFBundleIdentifier</key><string>org.example.$NAME</string>
<key>CFBundleName</key><string>$NAME</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PL
echo "$APP"
