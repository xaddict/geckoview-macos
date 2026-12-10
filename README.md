# GeckoView for macOS

A port of Mozilla's [GeckoView](https://firefox-source-docs.mozilla.org/mobile/android/geckoview/index.html)
embedding layer to macOS, so that other applications can embed the Gecko engine in an `NSView`.

> **Status: working prototype, not production-ready.** A host app can start Gecko, open a session,
> load real web pages (HTTPS, fonts, CSS), render them into a view it owns, and receive navigation
> events. Keyboard, mouse, clipboard shortcuts, IME composition and right-click link menus work.
> There is no packaged framework, no signing/notarization, and several features are missing
> (see [Known gaps](#known-gaps)). Everything here was built and tested on one machine
> (Apple silicon, macOS 27.2, Xcode 27.2).

All examples open the bundled test page (`examples/common/test-page.html`: long scrollable page with headings, links, anchors, HTML5 elements, every form control, buttons for alert/confirm/prompt/`<dialog>`/popover) by default (override with `GV_URL`).

## What you get

| Language | Binding | Example |
|---|---|---|
| Swift (AppKit) | `GeckoRuntime`, `GeckoSession`, `GeckoView: NSView`, delegates | `examples/swift` |
| SwiftUI | `GeckoWebView` (`NSViewRepresentable`), `GeckoBrowser` (`ObservableObject`) | `examples/swiftui` |
| Swift (AppKit) | a minimal browser: toolbar, status bar, settings, SQLite bookmarks | `examples/browser` |
| C | `gecko_view.h` (18 `gv_*` functions) | `examples/c` |
| Rust | `bindings/rust/gecko-view` (safe wrapper over the C ABI) | `examples/rust` |
| Python | `bindings/python/geckoview` (`ctypes`) | `examples/python` |

The Swift API is a port of the iOS GeckoView that already exists in the Firefox tree
(`mobile/ios`, `widget/uikit`). The C, Rust and Python bindings are thin layers over the Swift API.

## Repository layout

```
README.md                  this file (kept up to date after every step)
readme-simplified.md       the same story in plain, non-technical language
docs/PLAN.md               the original plan plus a detailed status log of every phase
patches/                   everything that changes inside the Firefox checkout
  firefox-geckoview-macos.patch   patch against patches/BASE_COMMIT (modified + new files)
  BASE_COMMIT                     the Firefox commit the patch was made against
  mozconfig.macos                 build configuration for the mobile/macos application
tools/
  setup.sh                 one-time: fetch Firefox at BASE_COMMIT, apply the patch, install mozconfig
  mach.sh                  runs firefox/mach for this application (picks Python >= 3.10, sets MOZCONFIG)
  make-patch.sh            regenerate the patch from firefox/ after you change anything there
  make_bundle.sh           assembles a runnable .app bundle from the build output (used by the examples)
  package.sh               builds the distributable runtime package (dist/GeckoView-*-macos-arm64{,.tar.gz})
  embed.sh, sign.sh        shipped inside the package: install the runtime into a host app / sign it
  test-package.sh          acceptance test: builds a consumer app from the package alone and checks pixels
  entitlements/            hardened-runtime entitlements for the host app and the helper processes
  MacOS-files*.txt/.in     which files go in Contents/MacOS (copied from Firefox's own bundle layout)
examples/                  swift/ swiftui/ browser/ c/ rust/ python/ + common/ (test page, snapshot + input helpers)
bindings/                  rust/gecko-view, python/geckoview (+ launcher.c)
spike/                     early experiments (headless host, Objective-C++ test host); not needed to use the API
dist/                      packages built by tools/package.sh (git-ignored)
firefox/                   the Firefox checkout (git-ignored; created by tools/setup.sh)
```

The changes inside `firefox/` are:

* `mobile/macos/` (new): the application directory (`--enable-application=mobile/macos`), the Swift API
  (`GeckoView/*.swift`), the C header (`GeckoView/include/gecko_view.h`) and its implementation (`CAPI.swift`).
* `widget/cocoa/geckoview/` (new): C++/Objective-C++ glue compiled into `XUL` for this application only:
  the event bus (`EventDispatcher`), `GeckoViewOpenWindow`, `MainProcessInit`, the `nsWindow` shim.
* Small edits to `widget/cocoa/nsCocoaWindow.{h,mm}` and a few build/component files, all guarded by
  `MOZ_BUILD_APP == 'mobile/macos'` / `MOZ_GECKOVIEW_MACOS`, so desktop Firefox and iOS builds are unaffected.

## Requirements

* A Mac with Apple silicon (arm64). Intel is untested. macOS 27.2 was used; other recent versions are untested.
* **Full Xcode** (27.2 was used), not only the Command Line Tools.
* About **40 GB of free disk** (source checkout ~6 GB, build output ~25 GB) and a fast machine:
  the first build took about 16 minutes here.
* `git`, and **Python 3.10 or newer** (macOS ships 3.9, which `mach` rejects).
  For the Python example you also need a Python built with a shared `libpython`.
* Rust (installed by `mach bootstrap` via rustup) and `cbindgen` (`cargo install cbindgen`).
* Network access for the first setup (Firefox source, toolchains) and for the examples' default URL.

## Setting it up on another Mac

1. **Install and prepare Xcode**
   ```sh
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   sudo xcodebuild -license accept
   sudo xcodebuild -runFirstLaunch
   ```
2. **Get this repository** and `cd` into it. Install a Python >= 3.10 if you don't have one
   (for example `brew install python@3.13`) and note its path; below it is `$PYTHON`.
3. **Fetch Firefox and apply the patch** (downloads ~6 GB):
   ```sh
   ./tools/setup.sh
   ```
   This creates `firefox/` at the commit in `patches/BASE_COMMIT`, applies
   `patches/firefox-geckoview-macos.patch` and copies `patches/mozconfig.macos` into it.
   If fetching a single commit by hash fails, clone the repository normally, `git checkout` that commit
   in `firefox/`, and re-run the script.
4. **Bootstrap the Firefox build toolchain**
   ```sh
   PYTHON=$PYTHON ./tools/mach.sh bootstrap --application-choice=browser
   cargo install cbindgen          # if configure later says it cannot find cbindgen
   ```
   Failures installing optional tools (`searchfox-cli`, `socorro-cli`, node tools) can be ignored.
5. **Build Gecko for `mobile/macos`** (long)
   ```sh
   PYTHON=$PYTHON ./tools/mach.sh build
   ```
   The result is `firefox/obj-macos/dist/bin/XUL` (the engine) plus helper apps.
6. **Build and run an example**
   ```sh
   ./examples/swift/build.sh
   firefox/obj-macos/dist/GeckoViewExample.app/Contents/MacOS/GeckoViewExample \
     --no-remote --profile "$(mktemp -d)"
   ```
   A window opens and loads the DuckDuckGo "user agent" page. `--profile` keeps the example away from any
   real Firefox profile; set `MOZ_CRASHREPORTER_DISABLE=1` to avoid crash-reporter noise.

Other examples: `examples/swiftui/build.sh`, `examples/c/build.sh`, `examples/rust/build.sh`, and
`PYTHON=$PYTHON examples/python/build.sh` (run it as
`<app>/Contents/MacOS/gv-python <app>/Contents/Resources/python/main.py --no-remote --profile <dir>`).
`examples/browser/build.sh` builds the minimal browser (see below). Each build script writes a `<Name>.app` into `firefox/obj-macos/dist/`.

### Why a bundle?

Gecko finds its resources from the running executable's location. The host executable must therefore live
in `<App>.app/Contents/MacOS` next to `XUL`, with the rest of the build output in `Contents/Resources`.
`tools/make_bundle.sh` assembles that layout. This is also why the Python example runs through
`bindings/python/launcher.c` (a bundle executable that loads `libpython` and calls `Py_BytesMain`).

### Known setup problems

* **`Python 3.10+ is required to run mach`**: set `PYTHON` to a newer interpreter (tools/mach.sh does this check).
* **`Failed to find an adequate linker` with Xcode 27**: Xcode 27's `ld` no longer prints what Firefox's configure
  looks for. The patch already contains a one-line fix in `build/moz.configure/toolchain.configure`.
* **`Cannot find wasm/WASI headers`**: `patches/mozconfig.macos` builds with `--without-wasm-sandboxed-libraries`.
  That disables RLBox sandboxing of some libraries and must be removed before shipping anything; try building
  without the flag first once your toolchain bootstrap succeeds.
* **mise/pyenv shim noise** such as `No version is set for shim: uv` during bootstrap is harmless.
* The first run of `mach` creates `~/.mozbuild` and may add `~/.mozbuild/bin` to your shell profile.

## Using the API

All calls must be made on the **main thread**, which Gecko owns. `GeckoRuntime.main` / `gv_run` start Gecko and
run the application event loop; they return only when Gecko quits, so open your session from the ready callback.
Create windows and views only from `GeckoRuntime.onReady`: anything that touches AppKit earlier (even `NSWindow()`) makes a
plain `NSApplication`, and Gecko's `GeckoNSApplication` subclass cannot take its place (symptom: `-[NSApplication didLaunch]:
unrecognized selector` at start-up, a swallowed exception that leaves Gecko's native event handling off). `GeckoRuntime.main` prints a warning in that case.
SwiftUI's `App` lifecycle cannot be used; host the SwiftUI view in an `NSHostingView` instead (see `examples/swiftui`).

```swift
let session = GeckoSession()
session.progressDelegate = myProgressDelegate        // all delegate methods are optional
GeckoRuntime.onReady = {
    session.open()
    let view = GeckoView(frame: .zero); view.session = session
    window.contentView = view
    session.load("https://example.org")
}
GeckoRuntime.main(argc: CommandLine.argc, argv: CommandLine.unsafeArgv)
```

```c
#include "gecko_view.h"
static void ready(void* ud) {
  gv_session* s = gv_session_create();
  gv_session_open(s);
  gv_session_show_in_window(s, 900, 640, "GeckoView");   // or gv_session_view(s) for an NSView*
  gv_session_load_uri(s, "https://example.org");
}
int main(int argc, char** argv) { return gv_run(argc, argv, ready, NULL); }
```

See each example's `main.*` for callbacks, snapshots and the Rust/Python equivalents.

### Page dialogs (prompts)

`GeckoSession.promptDelegate` answers what pages ask for: JavaScript `alert`/`confirm`/`prompt`, HTTP sign-in,
`<select>` dropdowns, file/color/date inputs and blocked popups/redirects. Every method of `PromptDelegate` is
optional and declines by default (a page waiting for an answer would otherwise hang). Two ways to use it:

```swift
session.promptDelegate = DefaultPromptDelegate()      // standard AppKit dialogs, ready to use
// or implement the ones you care about:
struct MyPrompts: PromptDelegate {
    func onTextPrompt(session: GeckoSession, prompt: TextPrompt) async -> TextPromptResult? { TextPromptResult(text: "Ada") }
    func onFilePrompt(session: GeckoSession, prompt: FilePrompt) async -> [URL]? { [URL(fileURLWithPath: "/tmp/a.txt")] }
}
```

`GeckoSession` always installs do-nothing navigation and prompt delegates until you set your own. This matters:
Gecko blocks a page waiting for the app to answer `window.open`/`target=_blank` (new-session requests) and
`alert()`, so with no listener at all the page's JavaScript would hang forever.

From C, Rust and Python call `gv_session_use_default_prompts` / `Session::use_default_prompts()` /
`Session.use_default_prompts()` before opening the session. Return `nil` to cancel a prompt.

## How it works

* **Startup**: `MainProcessInit` (in `XUL`) fetches Gecko's bootstrap object and calls `XRE_main` with the bundle's
  `application.ini`. Gecko then owns the main thread and the `NSApplication` event loop. A survival count
  (`nsAppStartup::Run`) keeps it running when no window exists yet.
* **Windows**: `GeckoViewOpenWindow` opens GeckoView's chrome window (`chrome://geckoview/content/geckoview.xhtml`)
  as an *embedded* `nsCocoaWindow`: it keeps a hidden holder `NSWindow` that is never shown, and its content
  `ChildView` is handed to the host, which places it in its own view hierarchy. While embedded, the widget takes its
  screen rectangle, scale factor and key/active state from the **host** window (registered with Gecko's
  `WindowDataMap`), never from the holder.
* **Events**: JS modules (`mobile/shared/modules/geckoview`) talk to the app over an event bus
  (`EventDispatcher`, C++ here, Swift on the other side). The Swift dispatcher queues messages until Gecko reports
  `chrome-document-loaded` for the window; sending earlier (before that) silently loses them.
* **Preferences** (`mobile/macos/app/mobile.js`): popup blocker on (`dom.disable_open_during_load`, as on Android),
  Firefox's HTML color picker off (`dom.forms.html_color_picker.enabled`, so color inputs reach the app's prompt
  delegate), and right-click does not select the word under the pointer (`ui.mouse.right_click.select_under_cursor`,
  so link context menus reach `onContextMenu`).
* **Process model**: unchanged from desktop Firefox (content, GPU and other helper processes are spawned from the
  bundle). Compositing uses WebRender with native Core Animation layers.

## Packaging and distribution

`tools/package.sh` turns a finished Gecko build into a self-contained **runtime package**
(`dist/GeckoView-<date>-<firefox commit>-macos-arm64/` plus a `.tar.gz` and SHA-256; about 300 MB, 112 MB compressed):

```
runtime/Contents/{MacOS,Resources}   Gecko engine (XUL), helper apps, resources (symlinks resolved, test tools removed)
lib/libGeckoView.dylib               C ABI + Swift API implementation
include/gecko_view.h                 the C API
swift/                               GeckoView.swiftmodule (same Swift compiler only) and the Swift sources
Package.swift  Sources/  XUL.xcframework   the package directory is also a Swift package (see below)
entitlements/*.plist  bin/embed.sh  bin/sign.sh  README.txt  LICENSE-MPL-2.0.txt  VERSION
```

**It is not a `.framework`.** Gecko locates its helper processes and resources relative to the running executable,
so the runtime has to be merged into the *host app's own bundle* (your executable in `Contents/MacOS`, Gecko's
resources in `Contents/Resources`). Using the package from an app:

1. Link against `lib/libGeckoView.dylib` with an `@executable_path` rpath
   (`clang -I include -L lib -lGeckoView -Wl,-rpath,@executable_path main.c -o MyApp.app/Contents/MacOS/MyApp`;
   Swift: `-I swift -I swift/support`, `import GeckoView`).
2. Give `MyApp.app` an `Info.plist`, then run `bin/embed.sh MyApp.app`.
3. Run `bin/sign.sh MyApp.app [identity]` (ad hoc by default). This step is mandatory, because binaries are not valid
   unsigned on Apple silicon. It signs inside-out with the hardened runtime and the entitlements in `entitlements/`.
4. Run it with `--no-remote --profile <empty dir>`.

`tools/test-package.sh [package]` does exactly this with the C example, using only the package, and checks that the
page was composited (it counts red pixels of the test heading) and that no symlinks or development paths leak into the
package. It passed on the current package. It takes keyboard focus for ~30 s.

### SwiftPM, Rust crate and Python wheel

All three are built from the runtime package and tested with a consumer that uses nothing else
(`tools/test-swiftpm.sh`, `tools/test-rust-crate.sh`, `tools/test-wheel.sh`; each embeds the runtime, signs ad hoc, runs
the test page and checks a snapshot was written). In every case the Gecko runtime still has to end up inside the app
bundle (see above), so the package manager only supplies the *code*; `bin/embed.sh` supplies the *engine*.

* **SwiftPM.** The unpacked package directory is a Swift package (`Package.swift`): the Swift API and its C support
  module are source targets, XUL is a binary target (`XUL.xcframework`, a hard link of `runtime/.../XUL`, so the archive
  stores it once). Unpack it as `GeckoView/` and add `.package(path: "../GeckoView")` plus the product `GeckoView`.
  `swift build`, copy the executable to `MyApp.app/Contents/MacOS`, `bin/embed.sh`, `bin/sign.sh`. A remote
  `.binaryTarget(url:checksum:)` also works once the XUL xcframework is zipped and hosted
  (`swift package compute-checksum`); that and a tagged release are not done. The XCFramework Info.plist is written by
  `package.sh` (`xcodebuild -create-xcframework` needs Xcode plug-ins that may require `xcodebuild -runFirstLaunch`).
* **Rust crate `gecko-view`** (`bindings/rust/gecko-view`, `cargo package` works). It links `libGeckoView.dylib` from
  `GECKOVIEW_PREFIX=<package dir>` (or `GECKOVIEW_LIB_DIR`); the crate cannot ship the 300 MB engine, so a consumer's
  `build.rs` links XUL and sets the rpath (see `examples/rust/build.rs` and the crate README). Not published to
  crates.io.
* **Python wheel `geckoview`** (`tools/make-wheel.py [package] [--version]`, platform tag
  `py3-none-macosx_11_0_arm64`, 107 MB). It contains the ctypes bindings and a ready app bundle
  (`geckoview/_app/GeckoView.app`: launcher, `libGeckoView.dylib`, the runtime). After `pip install`, run scripts with
  `geckoview-run script.py [--no-remote --profile <dir>]` (or `python -m geckoview_run`): it starts the bundle's
  launcher, which embeds the interpreter you started it with (needs a Python with a shared libpython, e.g. mise/pyenv
  `--enable-shared`, not Apple's 3.9 or a static build). The wheel is above PyPI's default 100 MB file limit and is
  not published.

Things an embedder must know:

* **The host executable needs entitlements** (`entitlements/host.plist`: `allow-jit`, `disable-library-validation`),
  because Gecko's main process (JavaScript JIT) runs inside it. Camera, microphone and location need their own
  entitlements and `Info.plist` usage strings.
* The helper entitlements disable library validation too, so ad-hoc signed packages run. With one Developer ID team
  Firefox's production builds do not need it for the content and GPU helpers; tightening this is untested.
* Gecko's resources are copied into your `Contents/Resources`; avoid file-name clashes there.
* **Notarization is untested** (no Apple developer credentials were available): sign with a Developer ID identity
  (`bin/sign.sh MyApp.app "Developer ID Application: ..."`), zip, then `xcrun notarytool submit ... --wait` and
  `xcrun stapler staple MyApp.app`. Gatekeeper behavior on a second machine (quarantine) is also untested.
* Not provided yet: universal (arm64 + x86_64) binaries. `libGeckoView.dylib` is built for macOS 11+ (same as XUL); only
  the build machine's macOS has been tried.
* The package contains the crash reporter and Firefox's telemetry defaults, and was built with
  `--without-wasm-sandboxed-libraries`; review all three before shipping.

## Testing

The Swift example contains self-tests that inject real `NSEvent`s through `NSWindow.sendEvent` and read results
back from the page or the compositor. They take keyboard focus and briefly use the clipboard (restored afterwards),
so **do not type or scroll in the test window while they run**. Run the built example as above with:

| Variable | Effect |
|---|---|
| `GV_URL=<url>` | page to load (default: the bundled test page) |
| `GV_SHOT=<file.png>` | after ~8 s, read the page from the compositor, save a PNG, exit 0 if it contains the red test heading |
| `GV_INPUT_TEST=1` (+ `GV_URL=file://$PWD/examples/common/input-test.html`) | typed text, key events, mouse click position |
| `GV_EDIT_TEST=1` (same page) | Cmd+A/C/V with clipboard, IME composition and commit, IME candidate-window position |
| `GV_PROMPT_TEST=1` (+ `GV_PROMPT_FILE=<a file>`, `GV_URL=file://$PWD/examples/common/prompt-test.html`) | a scripted `PromptDelegate` answers alert, confirm, prompt, `<select>` (injected click) and a file input |
| `GV_DEFAULT_PROMPT_TEST=1` (same page) | `DefaultPromptDelegate`: the alert, confirm and prompt appear as `NSAlert` sheets on the window, are dismissed like a user would, and the page gets the answers |
| `GV_DIALOGS_TEST=1` (+ `GV_URL=file://$PWD/examples/common/dialogs-test.html`) | the remaining `DefaultPromptDelegate` dialogs, driven like a user: blocked popup, multi-select, date picker, color picker, file panel (cancelled), `<select>` menu |
| `GV_AUTH_TEST=1` (+ `GV_URL=http://127.0.0.1:8765/` while `python3 examples/common/auth-server.py 8765` runs) | HTTP Basic sign-in sheet, filled in and accepted by the server |
| `GECKOVIEW_LOG_PROMPTS=1`, `GV_PRINT_TITLES=1` | debugging: print every prompt message from Gecko / every page title change |
| `GV_PAGE_TEST=1` (+ `GV_URL=file://$PWD/examples/common/test-page.html?auto=alert,confirm,prompt,dialog,popover`) | the test page: layout, alert/confirm/prompt, `<dialog>`, popover, `window.open()` (blocked), anchor links (12 checks) |
| `GV_SIZE=WxH` | window size (default 900x640; Swift 900x600) |
| `GV_ORIGIN=x,y` | window origin in screen coordinates (negative x puts it on a display left of the main one; the Swift, SwiftUI, browser and C-ABI windows honour it) |
| `GV_CLICK_AT=x,y` `GV_CLICK_AFTER=s` | click the page at view coordinates after s seconds (`GeckoSession.click(atX:y:)`) |
| `GV_SNAPSHOT=<png>` `GV_SNAPSHOT_AFTER=s` | save the composited page after s seconds (`GeckoSession.saveSnapshot(to:)`), then exit |
| `GV_GAPS_TEST=1` (same page) | undo, Tab/Shift+Tab, drag selection, right-click on a link; also tries hover/cursor (see below) |

`examples/run-all.sh <url> <outdir> [x,y] [click-after] [snapshot-after]` runs one URL in all five examples in turn and saves `<outdir>/<example>.png`.
`examples/run-manual.sh` opens the input test page with a live event log for manual checks.
The C, Rust and Python examples accept `GV_SHOT` too and save a snapshot of the composited page.

## Known gaps

Verified manually or by test where marked; everything else is untested.

* **Hover and cursor changes cannot be verified by event injection** (Gecko tracks the real pointer); the
  `GV_GAPS_TEST` hover/cursor checks therefore fail by design. Check them by hand with `examples/run-manual.sh`.
  Scrolling with a real mouse/trackpad works (confirmed by hand); injected wheel events do not reach the page.
* **Prompts**: implemented and tested with a scripted delegate (alert, confirm, text, `<select>`, file) and with the
  default AppKit dialogs (alert, confirm, text, blocked popup, multi-select, date picker, color picker, file panel
  cancel, `<select>` menu item, HTTP sign-in). Not covered: choosing a file in the open panel (only cancel is
  tested), the blocked-redirect prompt, week inputs (declined), and the "save login?" prompt Gecko sends after
  a sign-in (`Autocomplete:Save:Login`, not handled, so it is declined). The `<select>` menu item was chosen by calling
  the menu item's action, not by a real mouse click.
* Drag and drop, text selection handles/menus, accessibility, printing, downloads, fullscreen: untested.
* Real (non-injected) IME input and multi-display / mixed-DPI setups: untested.
* **Packaging**: a runtime package with embed/sign tooling exists (see above) and passes its acceptance test with an
  ad-hoc hardened-runtime signature. Developer ID signing, notarization, Gatekeeper on another machine, universal binaries and Intel are untested (SwiftPM, the crate and the wheel work from a local package).
* **Security**: the content process is sandboxed (`security.sandbox.content.level` 3 in `mobile.js`; `tools/check-sandbox.sh <App.app>` checks it) and the updater is compiled out. Still open: the build disables wasm-sandboxed libraries (see above); Remote Settings and a connectivity check still contact Mozilla at idle; the crash reporter and data-reporting code are compiled in (no telemetry upload); no App Sandbox for the host; Developer ID signing without `disable-library-validation`.
* **Window moved between displays**: a window created on a 1x display and then dragged onto a 2x display keeps a stale size (the page lays out at half the window; the same window created on the 2x display is fine). Found with `GV_ORIGIN`, not fixed.
* The dialogs test (colour picker, file panel) and, less often, the edit and scripted-prompt tests fail intermittently when other apps are being used at the same time (they need the app to stay frontmost). `GV_PAGE_TEST` can crash inside `exit()` at the very end (after all checks).

* Several things are intentionally minimal: the hidden holder window (a full window-less mode would touch ~200
  uses of the `NSWindow` in `nsCocoaWindow.mm`), and the `nsAppStartup` keep-alive.

## Keeping the patch current

After changing anything inside `firefox/`, run `./tools/make-patch.sh` and commit `patches/`. The patch is the
source of truth for other machines; `firefox/` itself is not tracked.

## Updating to a newer Firefox

The project is pinned to one Firefox commit (`patches/BASE_COMMIT`); our work is the patch on top of it. To move to a newer
commit, branch or tag (default `main`):

```sh
tools/rebase.sh <sha | branch | tag>
```

It (1) refreshes the patch from `firefox/` and saves it with the old `BASE_COMMIT` and the upstream changes in the
paths this port is copied from (`mobile/ios`, `widget/uikit`, `mobile/shared`, `widget/cocoa`) under
`patches/previous/<old-base>/`, (2) fetches the new commit and resets `firefox/` to it (build output in `obj-macos/` is
kept), (3) re-applies the patch with `git apply --3way` and leaves conflicts as markers, and (4) writes the new commit
to `patches/BASE_COMMIT`. Then, by hand:

1. Resolve conflicts (`git -C firefox status`). The likeliest places are `widget/cocoa/nsCocoaWindow.mm`/`.h` and
   `nsMenuBarX.mm` (the embedded-window changes), then `build/moz.configure/toolchain.configure`.
2. Read `patches/previous/<old-base>/upstream-drift-*.diff`: upstream changes in the code the Swift API and the
   `widget/cocoa/geckoview` bridge were ported from, and in the JS modules (`mobile/shared/modules/geckoview`) that define
   the `GeckoView:*` events and prompt messages. Those do not conflict with the patch but can break it at run time.
3. `tools/make-patch.sh`, then `tools/mach.sh build` (expect a long build). If it stops with "The CLOBBER file has been
   updated", run `tools/mach.sh clobber` (this deletes the build output, so the next build is a full one, about 13 min)
   and build again. If `mach` cannot create its Python environments because `uv` is a mise shim without a version, put a
   real `uv` first on `PATH` and delete the half-made `~/.mozbuild/srcdirs/firefox-*/_virtualenvs`. Then rebuild the library and every example (`examples/*/build.sh`; stale bundles keep an old `libGeckoView.dylib`).
4. Run the tests (Testing section), `tools/package.sh`, `tools/test-package.sh`, `tools/test-swiftpm.sh`,
   `tools/test-rust-crate.sh` and `tools/test-wheel.sh`; re-run `benchmarks.md` if scores matter.
5. Update this README (changelog, versions such as the user agent) and `docs/PLAN.md`.

To go back, restore `patches/previous/<old-base>/` over `patches/` and run `tools/setup.sh` in a fresh checkout.
Done twice for real: `d4a9923` to `main` at `622cf82` (162.0a1, 2026-11-11), then to `6cd7e92` (164.0a1, 2026-12-04). Both
patches applied cleanly (no conflicts). The first move changed 10 files in the watched paths (Cocoa menu code,
`tabs.json`, `GeckoViewContent.sys.mjs`), the second about 30 (`widget/cocoa` menus, text input, window and toolkit code,
picture-in-picture and prompt JS). The old patches and bases are kept in `patches/previous/d4a992332269/` and
`patches/previous/622cf8213c7d/`.

### The minimal browser example (`examples/browser`)

An AppKit app with a top bar (Home, Back, Forward, URL field, Bookmark, Bookmarks; all with SF Symbols icons), a status
bar that floats over the bottom left of the page and shows the link under the pointer, and a **Settings…** menu item
(Cmd+,) for the home URL (default `https://duckduckgo.com`, stored in `UserDefaults`).

* Bookmarks live in SQLite: `~/Library/Application Support/GeckoViewBrowser/bookmarks.sqlite` (`GV_BROWSER_DIR`
  overrides the folder), table `bookmarks(id, key, url, title, added)`. Uses the system `sqlite3`; no dependencies.
* The Bookmark button is a star that is filled when the open page is bookmarked. The check is strict on the URL without
  query and fragment (`key`), so `/a?x=1` and `/a` are the same bookmark. Clicking it again removes the bookmark.
* The Bookmarks button opens a table with Title, URL, Added date and a trash button per row.
* The status bar needed a new event: `ContentDelegate.onLinkHover(session:url:)` (`url` is `nil` when the pointer leaves
  the link). It comes from a `mouseover` listener in `ContentDelegateChild.sys.mjs`.
* Test: `GV_SELFTEST=1 GV_URL=file://.../examples/common/test-page.html GV_SELFTEST_DIR=<dir> GV_BROWSER_DIR=<dir>`
  clicks the Bookmark button twice and prints the database state; it also writes `browser.png` and `bookmarks.png`.
  Verified: add, query-variant match, remove, persistence, and link hover into the status bar (`GV_HOVER_AT=x,y`
  hovers a point of the page view first; 3 of 3 runs).
* Hover bug found with this example: Gecko's mouse-tracking area lived in its hidden holder window, so hover, `:hover`
  and cursor changes only worked while Gecko's view was the first responder (as in the other examples after a click),
  not when the focus was in a toolbar field. `ChildView` now installs its own tracking area when embedded
  (`updateTrackingAreas` in `widget/cocoa/nsCocoaWindow.mm`). Not re-checked with a real mouse by me; the cursor change
  on links is the thing to confirm.

## Changelog

Newest first. This file is updated after every step.

* **2026-12-10** – Security hardening of the browser example and runtime. (1) Content sandbox on: `security.sandbox.content.level` 3 (the engine default was 0, so renderers were unsandboxed); `-sbLevel 3` now appears on the content process, `tools/check-sandbox.sh` checks it. Non-packaged builds crashed at the first content process without repo/objdir paths in `Info.plist`; `nsMacUtilsImpl.cpp` now falls back to the app bundle, so dev bundles and packages work. (2) Updater compiled out for `mobile/macos` (`update-programs.configure`): `aus5.mozilla.org` is no longer contacted. (3) Browser example: `bookmarks.sqlite` is `0600` in a `0700` directory; a `PermissionDelegate` asks via `NSAlert` for location and notifications and denies everything else (not yet exercised by a test). (4) `GV_ORIGIN` to place test windows on a chosen display. Verified on the built-in display: all examples render; input, page (12/12), default-prompt tests pass; edit, scripted-prompt and dialogs tests pass except the intermittent failures noted under Known gaps; package, SwiftPM, Rust crate and wheel tests pass and the package contains no updater; browser self-test (bookmarks) and `check-sandbox.sh` pass. Not run: benchmarks.
* **2026-12-04** – Rebased onto upstream `main` (`6cd7e92`, 164.0a1) with `tools/rebase.sh`: clean apply, patch unchanged
  (4314 lines). About 30 files changed upstream in the watched paths, mostly `widget/cocoa`. Upstream bumped `CLOBBER`, so
  the build needed `tools/mach.sh clobber` and a full rebuild (13 min); `mach` also needed a real `uv` on `PATH`. All six
  examples rebuild; Swift, SwiftUI, C, Rust and Python render the test page and save a snapshot; browser self-test
  (bookmarks, settings), link hover with the status bar (3/3 runs) and Cmd+Q (quits in about 1 s) pass; a fresh package
  (129 MB tar.gz, wheel 116 MB) passes `test-package.sh`, `test-swiftpm.sh`, `test-rust-crate.sh` and `test-wheel.sh`.
  Not re-run: the benchmarks.

* **2026-11-11** – Rebased onto upstream `main` (`622cf82`, 162.0a1) with `tools/rebase.sh`: clean apply, full rebuild
  (about 12 min), all six examples rebuild; the Swift, SwiftUI, C and Rust examples render the test page and save a
  snapshot; the browser self-test (bookmarks, settings) passes. Also checked on the new base: link hover and the
  status bar (3/3 runs), Cmd+Q (quits in about 1 s), and `tools/test-package.sh`, `test-swiftpm.sh`, `test-rust-crate.sh`
  and `test-wheel.sh` on a fresh package. Not re-run: the benchmarks.
  Upstream changed how `GeckoViewContent` tracks active/focused sessions (`primary` now follows `SetActive`).

* **2026-11-11** – Crash-reporter panic (`failed to acquire Glean store`): the app's `application.ini` said `Name=Firefox`, so
  its per-user data folder was `~/Library/Application Support/Firefox/Crash Reports`, the same folder as a real Firefox
  (macOS refused access, the crash-ping helper panicked). `mobile/macos/moz.configure` now sets `MOZ_APP_BASENAME` to
  `GeckoView` (`Name=GeckoView`, `RemotingName=geckoview-default`), so the data folder is
  `~/Library/Application Support/GeckoView`. Needed a reconfigure and a large rebuild; all examples rebuilt. A 30 s run on
  nu.nl shows no panic. Host apps that want their own folder can set `MOZ_APP_BASENAME` in their build.

* **2026-11-11** – Settings window: label above the input, 32 pt padding, the input is pinned between the left and right
  padding so it never leaves the window (a long home URL scrolls inside it). `GV_SELFTEST=1` renders it to `settings.png`.

* **2026-11-11** – Quit (Cmd+Q, app menu) did nothing: Gecko replaces `-[NSApplication terminate:]` with a stub that only
  posts the will-terminate notification and skips `applicationShouldTerminate:`, where Gecko's shutdown starts. The
  embedded build (`MOZ_GECKOVIEW_MACOS`) no longer replaces it, so the host quits through native AppKit; the process now
  exits about a second after Cmd+Q. Debug aids in `examples/browser`: `GV_LOG_EVENTS=1` (key and terminate log),
  `GV_WATCH_FRAME=1` (window, view and field sizes whenever one changes), `GV_CLICK_AT="x,y@seconds;..."` (clicks in the
  page view).

* **2026-11-11** – The browser window widened while scrolling nu.nl (after accepting its cookie banner). Not a Gecko
  resize: the floating status label had its default compression resistance (750), which is above the 490 that lets
  AutoLayout grow a window, so every long link URL under the pointer raised the window's minimum width. The label now has
  compression resistance 250, may use the full width minus 8 pt margins, and truncates the middle with an ellipsis. Reproduced with scripted scrolling and `GV_WATCH_FRAME=1`; after the fix the
  window stays at its size while the status text still follows the links.

* **2026-11-11** – Gecko no longer adds its own "Quit" item to the host's application menu (`nsMenuBarX.mm`, embedded
  build only); the browser example now has a single Quit (Cmd+Q). `GV_DUMP_MENU=1` with `GV_SELFTEST=1` prints the menu.

* **2026-11-11** – Fixed the `-[NSApplication didLaunch]: unrecognized selector` exception: the browser example built its
  windows before Gecko started, which created a plain `NSApplication`. It now creates them in `onReady`;
  `GeckoRuntime.main` warns when `NSApplication` already exists as a plain one. The other examples never had it.

* **2026-11-11** – Fixed hover, `:hover` and cursor changes for an embedded view when it is not the first responder
  (tracking area on the embedded `ChildView`); removed the unused-variable warnings in `NavigationDelegate.swift`.

* **2026-11-11** – New example `examples/browser` (minimal browser, see above) and `ContentDelegate.onLinkHover`.
  The repository is now under git, committed in tiers (docs, patch, tools, bindings, spikes, examples one by one).

* **2026-11-11** – `tools/rebase.sh` and the README section "Updating to a newer Firefox". Dry run on a scratch copy: the
  patch applies cleanly to upstream `main` (`33abb90`); not built.

* **2026-11-11** – All three benchmarks re-run in all five examples on current builds with identical page sizes
  (round 2 in [benchmarks.md](benchmarks.md); the SwiftUI Speedometer outlier 24.3 was a stale bundle, re-run as 36.3).
  MotionMark ran at 60 fps this time (120 fps in round 1), so its two rounds are not comparable.

* **2026-11-10** – Benchmarks: Speedometer 3.1, JetStream 3.0 and MotionMark 1.3.2 run in all five examples; scores in
  [benchmarks.md](benchmarks.md). New `GV_SIZE=WxH` (all examples) sets the window size. Found: example bundles carry
  their own copy of `libGeckoView.dylib`, so a stale bundle silently uses an old `saveSnapshot` (cropped 1024x512
  images); rebuild the examples after changing the Swift API. The SwiftUI example's page view is the window minus its
  toolbar. The SwiftUI Speedometer score was re-run on the current build (36.3 ± 2.2; the earlier 24.3 came from a stale bundle); with a current build the same click points work for SwiftUI as for the other examples.

* **2026-11-10** – SwiftPM, Rust crate and Python wheel. `tools/package.sh` now also lays out a Swift package
  (`Package.swift`, `Sources/`, hand-written `XUL.xcframework`); `bindings/rust/gecko-view` is packageable
  (`GECKOVIEW_PREFIX`, README, `cargo package`); `tools/make-wheel.py` builds a `py3-none-macosx_11_0_arm64` wheel
  with `geckoview-run`; the launcher takes `GV_PYTHONHOME`/`GV_LIBPYTHON` at run time. Each is tested from a clean
  consumer (`tools/test-swiftpm.sh`, `test-rust-crate.sh`, `test-wheel.sh`), all passing. Fixed along the way:
  `libGeckoView.dylib` was built for the build machine's macOS (27.2); now `-target arm64-apple-macos11.0`. Stale
  dist packages lacked `gv_session_click` (rebuild with `tools/package.sh`). `GECKOVIEW_LOG_SNAPSHOT=1` prints the
  layer tree when a snapshot fails (a blank page such as `about:blank` has no compositor layers and fails).

* **2026-11-10** – Housekeeping: HTTP sign-in fields now span the dialog width (they were tiny pills in a fixed
  280 pt accessory). New test page `examples/common/test-page.html` (+ `test-page-2.html`) is the default URL in all
  five examples (`GV_PAGE_TEST` 12/12). Added `GeckoSession.click`/`saveSnapshot` (snapshot composites all compositor
  layers), `gv_session_click` (18 `gv_*` symbols) and `examples/run-all.sh`. **Speedometer 3.1** (one example at a
  time, 900x640 view, Apple silicon): Swift 33.6 ±2.1, SwiftUI 24.3 ±1.8, C 28.2 ±1.9, Rust 31.7 ±2.2,
  Python 30.2 ±2.1 (first probe run: C 32.0 ±3.6); the spread is run-to-run noise, not an API difference.
  **User agent** on DuckDuckGo (Swift, C, Python): `Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:162.0)
  Gecko/20100101 Firefox/162.0`; the SwiftUI and Rust snapshots of that page came out blank although the page loaded
  (snapshot quirk, still to investigate). The Python example must be built with a shared-libpython Python
  (`PYTHON=$(mise where python@3.14.10)/bin/python3`).

* **2026-11-10** – Remaining dialogs tested with real AppKit dialogs: blocked popup, multi-select, date picker, color
  picker, file panel, `<select>` menu and HTTP sign-in all pass (`GV_DIALOGS_TEST`, `GV_AUTH_TEST`). Bugs found: a
  page calling `window.open`/`alert` hung forever when the app had set no navigation/prompt delegate (sessions now
  install null delegates); the popup blocker was off and the HTML color picker on, which bypassed the app's prompt
  delegate (prefs set in `mobile.js`). Added `GECKOVIEW_LOG_PROMPTS` / `GV_PRINT_TITLES` debug switches.

* **2026-11-10** – Page dialogs: `PromptDelegate` (alert, confirm, text, auth, `<select>`, color, date/time, file,
  popup, redirect; declining defaults) and `DefaultPromptDelegate` with AppKit UI; `gv_session_use_default_prompts`
  plus Rust/Python wrappers. Scripted-delegate test passes 6/6 and the default-dialog test 5/5. Fixed on the way:
  a crash in the JS-to-Swift conversion whenever a message contained an array with `null` (inherited from the iOS
  code; broke the `confirm` prompt and likely other events), file prompts must return POSIX paths (not URLs), and the
  default delegate now attaches sheets to a visible window even when it is not key yet. Added `readme-simplified.md`
  (plain-language explanation). The IME candidate-position check failed once during a regression run and passed on
  every rerun; treated as interference from real input during that run.
* **2026-11-10** – Packaging: `tools/package.sh` (self-contained runtime package, symlinks resolved, test tools
  removed, local symbols stripped), `embed.sh`/`sign.sh` with hardened-runtime entitlements, and
  `tools/test-package.sh` (consumer built from the package alone: passes, 1900 red heading pixels). Found and fixed
  along the way: the unpacked build output is a tree of absolute symlinks, so earlier bundles only worked on the
  build machine (`make_bundle.sh` and the package now dereference them); helper processes need
  `disable-library-validation` for ad-hoc signatures (GPU helper launch timed out otherwise);
  `gv_session_save_snapshot` now prefers the topmost surface (it could return the white background layer).

* **2026-11-10** – Input gaps: undo, Tab/Shift+Tab traversal, drag selection and link context menu (`onContextMenu`
  with `linkUri`) verified; `GeckoView` now enables `acceptsMouseMovedEvents`; right-click no longer selects the word
  under the cursor (`ui.mouse.right_click.select_under_cursor=false`); fixed `ContextElement.linkUri` key bug
  inherited from iOS. Hover/cursor/scroll need a real pointer and are listed as manual checks. Made all scripts
  location-independent, added `tools/` (setup, mach wrapper, patch generation), `patches/`, and this README.
* **2026-11-10** – IME and shortcuts: Gecko now follows the host window's key state and geometry (IME composition,
  commit and candidate position verified; Cmd+A/C/V verified). Corrected an earlier claim that synthetic scrolling worked.
* **2026-11-09** – Input events (typed text, keys, click), Rust and Python bindings, C ABI, SwiftUI wrapper,
  Swift API, embedded `NSView` rendering, `mobile/macos` application target, desktop build baseline.
