GeckoView for macOS - runtime package (arm64)
===============================================

Contents
  runtime/Contents/{MacOS,Resources}   the Gecko engine (XUL), helper apps and resources
  lib/libGeckoView.dylib               the C ABI and the Swift API implementation
  include/gecko_view.h                 the C API (gecko_view_types.h is included by it)
  swift/GeckoView.swiftmodule, swift/support
                                       Swift module for the same Swift compiler that built it;
                                       swift/sources has the Swift sources to compile yourself
  entitlements/*.plist                 hardened-runtime entitlements Gecko needs
  bin/embed.sh, bin/sign.sh            install the runtime into your app / sign it
  Package.swift, Sources/, XUL.xcframework
                                       this directory is also a Swift package (unpack as GeckoView/ and add
                                       .package(path: "../GeckoView"), product GeckoView; still run bin/embed.sh)
  VERSION, LICENSE-MPL-2.0.txt

How to use it
  1. Link your app against lib/libGeckoView.dylib with an @executable_path rpath, e.g. in C
       clang -I include -L lib -lGeckoView -Wl,-rpath,@executable_path main.c -o MyApp.app/Contents/MacOS/MyApp
     (Swift: add  -I swift -I swift/support  and  import GeckoView.)
  2. Create MyApp.app with Contents/Info.plist and your executable in Contents/MacOS.
  3. bin/embed.sh MyApp.app      copies the runtime and libGeckoView.dylib into the bundle.
  4. bin/sign.sh MyApp.app       signs everything (ad hoc by default; pass a Developer ID identity
                                 as the second argument for distribution). Always run it after
                                 embed.sh: binaries are not valid unsigned on Apple silicon.
  5. Run  MyApp.app/Contents/MacOS/MyApp --no-remote --profile <empty directory>

Notes
  * Gecko finds its helper processes and resources relative to the running executable, so the
    runtime is merged into YOUR bundle; your executable must live in Contents/MacOS.
  * Gecko's resources land in Contents/Resources; avoid clashing file names there.
  * The host executable needs the entitlements in entitlements/host.plist (JIT, library validation).
    Camera, microphone and location also need their entitlements and Info.plist usage strings.
  * Everything must be called from the main thread (see the README of the repository).
  * Not notarized. Notarize your signed app yourself (xcrun notarytool submit ...).
  * This build disables wasm-sandboxed libraries and keeps Firefox's crash reporter and telemetry
    defaults; review both before shipping.
