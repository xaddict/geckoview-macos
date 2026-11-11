#!/bin/sh
# Acceptance test for a runtime package: builds a C consumer app using ONLY the package
# (headers, library, embed.sh, sign.sh), signs it with the hardened runtime, runs it on the test
# page and checks that the page was composited. Takes keyboard focus briefly; keep hands off.
#   test-package.sh [dist/GeckoView-...-macos-arm64]
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
PKG=${1:-$(ls -dt "$ROOT"/dist/GeckoView-*-macos-arm64 | head -1)}
PKG=$(cd "$PKG" && pwd)
T=$(mktemp -d)
APP=$T/Consumer.app
echo "package: $PKG"
echo "work dir: $T"

# 1. No development paths may leak into the shipped binaries.
leaks=$(for f in "$PKG/lib/libGeckoView.dylib" "$PKG/runtime/Contents/MacOS/XUL" "$PKG"/runtime/Contents/MacOS/*.dylib; do
  otool -L "$f" | tail -n +2 | awk '{print $1}' | grep -E '^/Users/|^/private/' || true
  otool -l "$f" | awk '/LC_RPATH/{r=1} r&&/path /{print $2; r=0}' | grep -E '^/Users/|^/private/' || true
done)
if [ -n "$leaks" ]; then echo "FAILED: development paths in binaries:" >&2; echo "$leaks" >&2; exit 1; fi
echo "ok: no development paths in load commands or rpaths"
badlinks=$(find "$PKG" -type l)
if [ -n "$badlinks" ]; then echo "FAILED: symlinks in the package (they would point into the build tree):" >&2; echo "$badlinks" | head -5 >&2; exit 1; fi
echo "ok: no symlinks in the package"

# 2. Build the consumer from the package alone.
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
clang -Wall -framework CoreFoundation -I "$PKG/include" -L "$PKG/lib" -lGeckoView -Wl,-rpath,@executable_path \
  "$ROOT/examples/c/main.c" -o "$APP/Contents/MacOS/Consumer"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Consumer</string>
<key>CFBundleIdentifier</key><string>org.example.consumer</string>
<key>CFBundleName</key><string>Consumer</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PL
"$PKG/bin/embed.sh" "$APP"
"$PKG/bin/sign.sh" "$APP" "${SIGN_IDENTITY:--}"

# 3. Run it and check that the page was composited.
GV_SHOT=$T/shot.png GV_URL=file://$ROOT/examples/common/hello.html MOZ_CRASHREPORTER_DISABLE=1 \
  timeout 60 "$APP/Contents/MacOS/Consumer" --no-remote --profile "$T/profile" > "$T/run.log" 2>&1 || {
    echo "FAILED: consumer exited with $?; log: $T/run.log" >&2; tail -5 "$T/run.log" >&2; exit 1; }
grep '^\[c\]' "$T/run.log" | sed 's#file://[^ ]*/#file://.../#' | sort | uniq -c
[ -s "$T/shot.png" ] || { echo "FAILED: no snapshot" >&2; exit 1; }
# The test page has a red heading on white: count red pixels in the snapshot (via an uncompressed BMP).
sips -s format bmp "$T/shot.png" --out "$T/shot.bmp" >/dev/null
red=$(python3 - "$T/shot.bmp" <<'PYEOF'
import struct, sys
d = open(sys.argv[1], "rb").read()
off = struct.unpack_from("<I", d, 10)[0]
w, h = struct.unpack_from("<ii", d, 18)
bpp = struct.unpack_from("<H", d, 28)[0] // 8
h = abs(h)
stride = (w * bpp + 3) // 4 * 4
n = 0
for y in range(0, h, 2):
    row = off + y * stride
    for x in range(0, w, 2):
        b, g, r = d[row + x * bpp], d[row + x * bpp + 1], d[row + x * bpp + 2]
        if r > 150 and g < 80 and b < 80:
            n += 1
print(n)
PYEOF
)
echo "red heading pixels in the snapshot: $red"
[ "$red" -gt 100 ] || { echo "FAILED: the snapshot does not show the page ($T/shot.png)" >&2; exit 1; }
echo "PASSED: consumer built from the package renders the test page ($T/shot.png)"
