#!/bin/sh
# Builds a Rust consumer from the PACKAGED gecko-view crate (cargo package) plus a runtime package only,
# embeds, signs and runs it on the test page, and checks that a snapshot was written.
#   test-rust-crate.sh [dist/GeckoView-...-macos-arm64]
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
PKG=${1:-$(ls -dt "$ROOT"/dist/GeckoView-*-macos-arm64 | head -1)}
PKG=$(cd "$PKG" && pwd)
export PATH="$HOME/.cargo/bin:$PATH"
T=$(mktemp -d)
(cd "$ROOT/bindings/rust/gecko-view" && cargo package --allow-dirty --no-verify --target-dir "$T/pkg-target" >/dev/null 2>&1)
tar -xzf "$T"/pkg-target/package/gecko-view-*.crate -C "$T"
CRATE=$(ls -d "$T"/gecko-view-*/)
mkdir -p "$T/app/src"
cat > "$T/app/Cargo.toml" <<TOML
[package]
name = "consumer"
version = "0.1.0"
edition = "2021"
[dependencies]
gecko-view = { path = "$CRATE" }
TOML
cp "$ROOT/examples/rust/build.rs" "$T/app/build.rs"
cp "$ROOT/examples/rust/src/main.rs" "$T/app/src/main.rs"
(cd "$T/app" && GECKOVIEW_PREFIX=$PKG GECKOVIEW_XUL=$PKG/runtime/Contents/MacOS/XUL cargo build --release 2>&1 | tail -25)
APP=$T/Consumer.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$T/app/target/release/consumer" "$APP/Contents/MacOS/consumer"
cp "$ROOT"/examples/common/test-page*.html "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>consumer</string>
<key>CFBundleIdentifier</key><string>org.example.rustconsumer</string>
<key>CFBundleName</key><string>Consumer</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PL
"$PKG/bin/embed.sh" "$APP"
"$PKG/bin/sign.sh" "$APP" "${SIGN_IDENTITY:--}"
GV_SNAPSHOT=$T/shot.png MOZ_CRASHREPORTER_DISABLE=1 timeout 90 "$APP/Contents/MacOS/consumer" --no-remote --profile "$T/profile" > "$T/run.log" 2>&1 \
  || { echo "FAILED: exit $?; log $T/run.log" >&2; tail -5 "$T/run.log" >&2; exit 1; }
grep -a '^\[rust\]' "$T/run.log" | sed 's#file://[^ ]*/#file://.../#'
[ -s "$T/shot.png" ] || { echo "FAILED: no snapshot" >&2; exit 1; }
echo "ok: rust crate consumer rendered; snapshot $T/shot.png"
