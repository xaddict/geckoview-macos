#!/bin/sh
# Builds a Swift consumer that depends on the runtime package as a SwiftPM package (and nothing else),
# embeds the runtime, signs it, runs it on the test page and checks that a snapshot was written.
#   test-swiftpm.sh [dist/GeckoView-...-macos-arm64]
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
PKG=${1:-$(ls -dt "$ROOT"/dist/GeckoView-*-macos-arm64 | head -1)}
PKG=$(cd "$PKG" && pwd)
T=$(mktemp -d)
ln -s "$PKG" "$T/GeckoView"   # SwiftPM names a local package after its directory
mkdir -p "$T/app/Sources/consumer"
cat > "$T/app/Package.swift" <<'SW'
// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "consumer",
    platforms: [.macOS(.v11)],
    dependencies: [.package(path: "../GeckoView")],
    targets: [.executableTarget(name: "consumer", dependencies: [.product(name: "GeckoView", package: "GeckoView")])])
SW
cat > "$T/app/Sources/consumer/main.swift" <<'SW'
import AppKit
import GeckoView

let session = GeckoSession()
session.promptDelegate = DefaultPromptDelegate()
let env = ProcessInfo.processInfo.environment
GeckoRuntime.onReady = {
    session.open()
    let view = GeckoView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
    view.session = session
    let w = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 900, height: 600), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    w.contentView = view
    w.makeKeyAndOrderFront(nil)
    session.load(env["GV_URL"] ?? Bundle.main.url(forResource: "test-page", withExtension: "html")?.absoluteString ?? "about:blank")
    DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
        let ok = session.saveSnapshot(to: URL(fileURLWithPath: env["GV_SNAPSHOT"] ?? "/tmp/snapshot.png"))
        print("[swiftpm] snapshot \(ok ? "saved" : "FAILED")")
        exit(ok ? 0 : 1)
    }
}
GeckoRuntime.main(argc: CommandLine.argc, argv: CommandLine.unsafeArgv)
SW
(cd "$T/app" && swift build -c release 2>&1 | tail -15)
APP=$T/Consumer.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$T/app/.build/release/consumer" "$APP/Contents/MacOS/consumer"
cp "$ROOT"/examples/common/test-page*.html "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>consumer</string>
<key>CFBundleIdentifier</key><string>org.example.swiftpmconsumer</string>
<key>CFBundleName</key><string>Consumer</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PL
"$PKG/bin/embed.sh" "$APP"
"$PKG/bin/sign.sh" "$APP" "${SIGN_IDENTITY:--}" >/dev/null 2>&1
GV_SNAPSHOT=$T/shot.png MOZ_CRASHREPORTER_DISABLE=1 timeout 90 "$APP/Contents/MacOS/consumer" --no-remote --profile "$T/profile" > "$T/run.log" 2>&1 \
  || { echo "FAILED: exit $?; log $T/run.log" >&2; tail -8 "$T/run.log" >&2; exit 1; }
grep -a '^\[swiftpm\]' "$T/run.log"
[ -s "$T/shot.png" ] || { echo "FAILED: no snapshot" >&2; exit 1; }
echo "ok: SwiftPM consumer rendered; snapshot $T/shot.png"
