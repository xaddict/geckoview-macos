# Plan: GeckoView for macOS (embeddable Gecko)

## Context
GeckoView is Mozilla's embedding layer, but it is Android-only. No upstream desktop embedding exists (XULRunner/GtkMozEmbed removed). The closest precedent is the iOS embedding work (bug 1945252, Firefox 145): window creation delegated to the host app, CoreAnimation rendering, Xcode test app. Goal: a macOS framework (`GeckoView.framework`) that a third-party AppKit/SwiftUI app can embed, exposing a GeckoView-like API (Runtime / Session / View + delegates).

Note: research was partly from docs only; items marked (verify) must be checked on searchfox before commit.

## Revision after Phase 0 discovery (supersedes the table below where they differ)
The tree already contains an **iOS GeckoView** (found in `firefox/`): `mobile/ios` (app dir, `--enable-application=mobile/ios`, `GeckoTestBrowser` Xcode project), `widget/uikit` (`nsWindow.mm`, `EventDispatcher.mm`, `GeckoViewSupport.h`, `IOSBridge.mm`), `toolkit/xre/IOSBootstrap.mm` (`MainProcessInit` -> `GetBootstrap()` -> `XRE_main`), and a ~1000-line Swift API (`GeckoRuntime`, `GeckoSession`, `GeckoView`, Navigation/Progress/Content/Permission delegates, `EventDispatcher.swift`). So the macOS work is a port of that, not a design from scratch:
- New `mobile/macos` app dir copying `mobile/ios/{moz.configure,app.mozbuild,moz.build}`; keep the **cocoa** toolkit (not uikit) for the mature `nsChildView`/IME/a11y, adding the embedding mode there.
- Swift API: copy `mobile/ios/GeckoTestBrowser/GeckoView/*.swift`, swap `UIView` -> `NSView` (e.g. `GeckoView.swift` constraint code is portable as-is).
- `EventDispatcher.mm`, `GeckoViewSupport.h`, `GeckoViewSwiftSupport.h`: reuse via an AppKit counterpart of `widget/uikit`'s bridge.
- iOS needs XPC-hosted child processes (`WebContent`, `Networking` extensions); macOS spawns normal helper processes, which removes that part of the work.
- Local build fixes already needed on this machine (Xcode 27): linker-detection patch in `build/moz.configure/toolchain.configure`, `cbindgen` via cargo, `--without-wasm-sandboxed-libraries` in `firefox/mozconfig` (must be undone before shipping).
- Phase 0 status: desktop arm64 build OK (~16 min); headless screenshot OK (use absolute paths + `file://` URL + fresh profile).

### Phase 1 status (done in `firefox/`)
- `mobile/macos/` app dir + `mozconfig.macos` (`--enable-application=mobile/macos`, objdir `obj-macos`); configure passes.
- Duplicate-contract fixes gated on `MOZ_BUILD_APP == 'mobile/macos'`: `dom/push`, `toolkit/components/prompts`, `toolkit/components/passwordmgr` (GeckoView versions win), `widget/cocoa/components.conf` (native file/color pickers dropped).
- `widget/cocoa/geckoview/` (new, mobile/macos only): `EventDispatcher.{h,mm}` (copied from uikit, CoreFoundation-only), `GeckoViewSupport.h`, `GeckoViewSwiftSupport.h` (UIView->NSView), `CocoaBridge.{h,mm}` (`nsCocoaGeckoViewBridge`, `GeckoViewSetRuntime()` exported for the host app instead of `IOSBootstrap.mm`'s global). `widget/moz.build` exports `EventDispatcherBase` + `nsIGeckoViewBridge.idl` for mobile/macos.
- **Current build blocker (= Phase 2 entry point):** `mobile/shared/components/geckoview/GeckoViewHistory.cpp` needs `mozilla/widget/nsWindow.h` with `nsWindow::From(nsIWidget*)` and `GetEventDispatcher()`. Cocoa has no `nsWindow`; the embedded view (`nsChildView`) must own an `EventDispatcher` and implement `GeckoViewOpenWindow()` (iOS version: `widget/uikit/nsWindow.mm`).

### Phase 2 status (spike level, in `firefox/` + `spike/`)
- Works: `mobile/macos` builds; `XUL` exports `GeckoViewSetRuntime` / `GeckoViewOpenWindow`; test host `spike/host2.mm` (bundle via `spike/make_bundle.sh`) boots Gecko, `GeckoViewOpenWindow` returns a window whose `ChildView` is re-parented into a host `NSWindow`, host sends `GeckoView:LoadUri`, and `PageStart`/`LocationChange`/`PageStop` return through the C++ `EventDispatcher` to the host.
- Design used: `nsCocoaWindow` stays the widget; for windows created while `gCreateEmbeddedWindows` is set it keeps a never-shown holder `NSWindow` (`mIsEmbedded`, `Show()` skips ordering/activation policy). `nsWindow` shim (`widget/cocoa/geckoview/`) maps widget -> `EventDispatcher`.
- Other changes: `nsAppStartup::Run` holds a survival count for `MOZ_GECKOVIEW_MACOS` (no startup window); `mobile/macos/app/mobile.js` has no `toolkit.defaultChromeURI` (DefaultCLH would open a stray window).
- RESOLVED - page renders in the embedded view (verified by reading the compositor IOSurface of the host-owned view, saved as `spike/embedded-view.png`: red heading + text on white). Root causes of the blank window: (1) host dispatched `GeckoView:LoadUri`/`SetActive` before the window's JS registered listeners, so Gecko dropped them - the dispatcher must be activated on `chrome-document-loaded` (added `ChromeLoadedObserver` in `widget/cocoa/geckoview/GeckoViewWindow.mm`, mirrors iOS `nsAppShell`; the Swift dispatcher queues until `activate`); (2) embedded windows reported occlusion, deactivating the chrome BrowsingContext; (3) resize recursion / size ownership. The empty-`SetLayers` symptom was just an empty page (nothing loaded yet), not a compositor fault; desktop baseline had 6 layers/frame.
- Swift API DONE (first cut): `firefox/mobile/macos/GeckoView/*.swift` (ported from `mobile/ios/.../GeckoView`: `GeckoView: NSView`, `GeckoSession`, delegates, `GeckoRuntime.main/onReady`) + `GeckoViewSupport/module.modulemap`; XUL exports `MainProcessInit` (`widget/cocoa/geckoview/MacBootstrap.{h,mm}`, reads `Contents/Resources/application.ini`). `examples/swift/build.sh` builds `libGeckoView.dylib` + example app + bundle; run with `GV_URL=... GV_SHOT=out.png <app>/Contents/MacOS/GeckoViewExample --no-remote --profile <dir>`: Progress delegate fires once per event and the embedded view contains the page (1900 red pixels, PNG `examples/swift/swift-example.png`). Port changes vs iOS: view-ownership assertion relaxed (starts in holder window), duplicate listener registration removed from `GeckoSession.init`, desktop UA/viewport defaults. Not done: SwiftUI `NSViewRepresentable` wrapper (trivial, untested), C ABI + Rust/Python bindings, `.framework`/XCFramework packaging.
- SwiftUI DONE: `GeckoWebView: NSViewRepresentable` + `GeckoBrowser: ObservableObject` (url, isLoading, canGoBack/Forward) in `mobile/macos/GeckoView/GeckoWebView.swift`; `NavigationDelegate` now has default implementations. `examples/swiftui` (address bar, back/forward, progress, hosts the SwiftUI view in an `NSHostingView` created from `GeckoRuntime.onReady`; SwiftUI `App` lifecycle cannot be used because Gecko owns the main run loop) verified by compositor-surface read: page rendered, `url` updated, `isLoading` false. Shared lib build: `examples/build-lib.sh`.
- C ABI DONE: `firefox/mobile/macos/GeckoView/include/gecko_view.h` (+ `gecko_view_types.h`, the only header in the Swift clang module) implemented as `@_cdecl` over the Swift API in `CAPI.swift`; 14 exported `gv_*` symbols in `libGeckoView.dylib` (`gv_run`, session create/destroy/open/close/load/reload/stop/back/forward/set_active, callbacks struct with `struct_size`, `gv_session_view` (NSView*), `gv_session_show_in_window`, `gv_session_save_snapshot`). `examples/c` (pure C, no ObjC) opens the DuckDuckGo user-agent page; real site renders (networking + TLS + fonts OK), snapshot `examples/c/c-example.png`. Rust/Python bindings can now be thin wrappers over this header (ctypes/bindgen).
- Rust + Python DONE: C ABI gained `gv_main_after` (16 `gv_*` symbols). `bindings/rust/gecko-view` (safe wrapper: `run`, `main_after`, `Session` with closure callbacks, `!Send`) + `examples/rust`; `bindings/python/geckoview` (ctypes, `CDLL` so callbacks can re-enter) + `bindings/python/launcher.c` (bundle executable that dlopens libpython and calls `Py_BytesMain`, needed because Gecko finds resources from the executable's bundle) + `examples/python`. All four examples (Swift, SwiftUI, C, Rust, Python) default to the DuckDuckGo user-agent URL and each saved a snapshot of the rendered page. Rust build.rs hardcodes the XUL path; Python build needs `PYTHON=<python3.14 shared build>`; both are dev-only. Not yet: crates.io/PyPI packaging, wheels, universal binaries.
- Input VERIFIED (basic): `ChildView` mouse/key/scroll handling works unchanged in a host-owned `NSWindow`. `examples/swift` with `GV_INPUT_TEST=1 GV_URL=file://.../examples/common/input-test.html` injects `NSEvent`s via `NSWindow.sendEvent` (scroll via `ChildView.scrollWheel`) and reads the page's `document.title` through `ContentDelegate.onTitleChange`: typed text, key events, click at exact page coordinates, scroll all OK. Library changes: `GeckoView` accepts first responder and forwards it to Gecko's view; `ContentDelegate` got default implementations. NOTE: the test activates the app, so real keystrokes during the run land in the test page. Untested: IME/composition, Cmd shortcuts + clipboard, right-click/context menu, drag and drop, cursor changes, text selection, popup/dropdown positions (Gecko derives screen offsets from the hidden holder window), Escape/Tab focus traversal out of the view.
- IME + shortcuts DONE and verified (`GV_EDIT_TEST=1`, `examples/swift`): Cmd+A/C/V (clipboard round-trip), Right arrow, IME composition via `NSTextInputClient` (`compstart`, `compupdate=にほん`, `compend=日本`, commit), and the IME candidate rect lands on the text field. Root causes fixed in `widget/cocoa/nsCocoaWindow.mm` (all `#ifdef MOZ_GECKOVIEW_MACOS`): (1) Gecko never knew its window was key, so IME/focus stayed disabled - `ChildView viewDidMoveToWindow` -> `EmbeddedViewMovedToWindow()` registers the host window with `WindowDataMap` (Gecko's embedder key-state hook) and activates if already key; `becomeFirstResponder` activates inside an already-key window; (2) geometry came from the hidden holder window - `GetClientCocoaRect`/`UpdateBounds`/`GetScreenBounds`/`ComputeBackingScaleFactor` now use the host view's real screen rect and the host window's scale (fixes IME candidate position, expected to fix popup/context-menu placement and Retina scale on other displays - the latter untested).
- CORRECTION: an earlier "scroll: OK" was NOT valid. The test window was being scrolled by hand while the test ran; hands-off, injected wheel events (CGEvent-derived NSEvents) never reach the page. Real mouse/trackpad scrolling works (user-confirmed). Synthetic scroll removed from the automated test. Untested: Cmd+Z undo, right-click/context menu, drag and drop, cursor changes, text selection by dragging, Tab/Escape focus traversal, popups/dropdowns, multi-display scale, real (non-injected) IME.
- PACKAGING DONE (first cut): `tools/package.sh` -> self-contained runtime package (symlinks dereferenced, test tools removed, symbols stripped; 298 MB, 112 MB tar.gz), `tools/embed.sh`, `tools/sign.sh` (hardened runtime + `tools/entitlements/*.plist`), `tools/test-package.sh` (consumer built from the package alone, pixel-checked: 1900 red pixels). Not a .framework: Gecko resolves helpers/resources from the executable's bundle, so the runtime is merged into the host app. Found: dist/bin is absolute symlinks (earlier bundles were machine-bound); ad-hoc signing needs disable-library-validation on helpers; snapshot picked the white layer on ties. Untested: Developer ID, notarization, Gatekeeper elsewhere, SwiftPM/XCFramework/wheel/crate, universal/Intel.
- PROMPTS DONE: `PromptDelegate` + `DefaultPromptDelegate` (AppKit), `gv_session_use_default_prompts` (17 gv_* symbols) + Rust/Python wrappers. Verified: scripted delegate 6/6 (alert, confirm, text, select, file), real NSAlert sheets 5/5. Fixed: BoxArray null crash (inherited from iOS), file prompt result must be POSIX paths. Untested: default select menu, multi-select, NSOpenPanel, color/date pickers, auth, popup/redirect prompts.
- DIALOGS TESTED: blocked popup, multi-select, date picker, color picker, file panel (cancel), `<select>` menu, HTTP sign-in all pass with the real AppKit dialogs. Found/fixed: window.open/alert hang when no navigation/prompt delegate (GeckoSession installs null delegates), popup blocker pref off and HTML color picker pref on in mobile.js. Untested: choosing a file in NSOpenPanel, redirect prompt, week input, Autocomplete:Save:Login prompt.
- Still open: input events (mouse, keyboard, IME), focus/key-window with the holder `NSWindow`, display scale/occlusion API driven by the host view, resize/live-resize, replacing `nsAppStartup` survival hack with an observer like iOS `nsAppShell`, real packaging (`spike/make_bundle.sh` is scaffolding), Swift API (reuse `mobile/ios/.../GeckoView/*.swift` with `NSView`), restore wasm sandboxing.
- Earlier (superseded) note: actual pixels in the host view (in-process layer snapshot is blind to compositor IOSurfaces; `screencapture` is black without Screen Recording permission), input events, resize/scale/occlusion, key-window/focus behaviour with the holder `NSWindow` (209 `mWindow` uses in `nsCocoaWindow.mm` assume a real window). Next: confirm visually, then input/IME, then replace holder window with proper window-less mode.

## Architecture (reuse vs replace)
GeckoView layers: Java API -> Java front-end -> JNI -> C++ front-end (`widget/android`) -> JS modules -> Gecko core.

| Layer | Android | macOS port |
|---|---|---|
| Public API | Java (`GeckoRuntime`, `GeckoSession`, `GeckoView`) | **New** Swift/ObjC API: `GeckoRuntime`, `GeckoSession`, `GeckoView: NSView`, delegates |
| Bridge/JNI | `@WrapForJNI`, `widget/android/jni` | **New** thin ObjC++ bridge; `GeckoBundle` <-> `NSDictionary` |
| EventDispatcher | Java/C++/JS bus per session | **Reuse JS + C++ side**, replace transport (ObjC++ instead of JNI) |
| Widget | `widget/android/nsWindow` | **Adapt** `widget/cocoa` (`nsChildView`) to host-supplied NSView |
| JS modules/actors | `mobile/shared/modules/geckoview` | **Reuse as-is** (portable; depend on EventDispatcher/Messaging, not Android) |
| Startup comps | `mobile/shared/components/geckoview` | Reuse; stub Android-only (push, share) |
| Core | Gecko | Unchanged |

## Phases

### Phase 0 - Feasibility spike (2-3 wks)
- Study the 22 patches of bug 1945252; list what is reusable for AppKit.
- Build desktop Firefox on macOS arm64 locally (`./mach bootstrap`, `./mach build`) to prove the toolchain.
- Spike: launch Gecko with `widget/headless` driven from a tiny ObjC++ host; load a page, screenshot. Proves embedding startup (init, profile dir, XPCOM) without Cocoa work.
- Exit: go/no-go on widget approach.

### Phase 1 - New application target
- Add app dir (e.g. `mobile/macos/`) registered in `moz.configure`/`--enable-project` (verify mechanism); mozconfig, `moz.build`, branding.
- Output: `GeckoView.framework` with helper apps (`plugin-container`-style) in the bundle layout `GeckoChildProcessHost` expects.
- Package JS modules (reuse `mobile/shared/modules/geckoview`) into omni.ja.

### Phase 2 - Widget: host-supplied NSView
- In `widget/cocoa`: add an embedding mode where `nsChildView` attaches to a view provided by the embedder; window creation delegated (mirror iOS patch).
- Wire WebRender -> CALayer on that view; resize, scale factor/display changes, occlusion.
- Input: mouse, keyboard, scroll, IME (`NSTextInputClient`), drag/drop, context menu, cursor.
- Accessibility (NSAccessibility) deferred to Phase 5 but not blocked.

### Phase 3 - Bridge and API
- ObjC++ `EventDispatcher` transport; `GeckoBundle`<->`NSDictionary` converters (analog of `widget/android/jni/GeckoBundleUtils`).
- `GeckoSession` handlers keyed by event names (e.g. `GeckoView:PageStart`) - copy the `GeckoSessionHandler` pattern.
- MVP delegates: Navigation, Progress, Content, Permission, Prompt. Then: History, Scroll, Selection/ContextMenu, ContentBlocking, Print, Media.
- Swift-friendly API (nullability, async/await wrappers for `GeckoResult`).

### Phase 4 - Process model, sandbox, signing
- Verify child launch/Mach bootstrap works from an arbitrary host app bundle.
- Entitlements per helper (JIT, unsigned executable memory, library validation) - posix_spawn'd helpers do not inherit them (bug 1576733).
- Seatbelt sandbox profiles (`security/sandbox/mac`, verify) paths for embedder bundle layout.
- Hardened runtime + notarization pipeline; document App Store limitations.

### Phase 5 - Parity and hardening
- Extensions (`GeckoViewWebExtension`), autofill, remote debugging, session store, prefs/settings API.
- Accessibility, crash reporter, telemetry opt-out by default.
- Universal binary: build arm64 and x86_64 separately and merge.

### Phase 6 - Delivery
- Sample app (SwiftUI + AppKit), XCFramework/SPM binary distribution, API baseline file (like `api.txt`) for lint.
- CI: build, smoke tests (load page, navigation events), API lint.
- Upstream strategy: talk to Mozilla (iOS embedding owners) early; MPL requires publishing modified MPL files.

## Risks
- No upstream support; iOS port is the only precedent and keeps changing -> maintain a rebase cadence, minimize patch surface in `widget/cocoa`.
- Bundle layout/Mach IPC assumptions in `GeckoChildProcessHost`.
- Entitlements weaken hardened runtime; App Store viability unclear.
- `nsChildView` input/IME/a11y is large.
- Full builds only (no artifact builds for a new app); expect hours per build.

## Verification
- Phase 0: headless spike prints loaded page title and a screenshot.
- Phase 2/3: sample app shows a page in an NSView; typing, scrolling, IME work; Navigation/Progress delegates fire for load, redirect, error.
- Phase 4: `codesign --verify --deep --strict` and notarization succeed; content process sandboxed (check via `sandbox_check`/crash on denied syscall test).
- Regression: run `./mach test` subsets (mochitest-plain) with the embedding app where possible.

## Language bindings and usage examples (proposed API, nothing here exists yet)
Design choice: a stable **C ABI** (`GeckoView/gecko_view.h`, `gv_*` functions, opaque handles, callback structs) is the base layer, implemented in ObjC++ inside the framework. Swift/SwiftUI get a native wrapper (`GeckoRuntime`, `GeckoSession`, `GeckoView: NSView`); Rust and Python bind to the C ABI. This keeps one implementation and lets every language reach the same features. Event payloads cross the C ABI as UTF-8 JSON (mirrors `GeckoBundle`).

### C
```c
#include <GeckoView/gecko_view.h>

static void on_page_stop(gv_session *s, bool ok, void *ud) { printf("loaded ok=%d\n", ok); }

int main(void) {
  gv_runtime *rt = gv_runtime_create(&(gv_runtime_opts){ .profile_dir = "/tmp/gv-profile" });
  gv_session *s  = gv_session_create(rt);
  gv_progress_delegate pd = { .on_page_stop = on_page_stop, .user_data = NULL };
  gv_session_set_progress_delegate(s, &pd);
  gv_session_open(s);
  gv_session_load_uri(s, "https://example.com");
  gv_runtime_run(rt);          // pumps the main run loop (or call from NSApplication)
}
// In an AppKit app: NSView *v = gv_view_create(s); [window.contentView addSubview:v];
```

### Swift (AppKit)
```swift
import GeckoView

let runtime = GeckoRuntime(profileURL: profileDir)
let session = GeckoSession()
session.navigationDelegate = self      // onLocationChange, onLoadRequest(...) -> .allow/.deny
session.progressDelegate = self        // onPageStart / onPageStop / onProgressChange
session.open(runtime: runtime)

let view = GeckoView(frame: .zero)
view.session = session
window.contentView?.addSubview(view)
try await session.load(URL(string: "https://example.com")!)
```

### SwiftUI
```swift
struct GeckoWebView: NSViewRepresentable {
    let session: GeckoSession
    func makeNSView(context: Context) -> GeckoView { let v = GeckoView(); v.session = session; return v }
    func updateNSView(_ v: GeckoView, context: Context) {}
}

struct ContentView: View {
    @StateObject var browser = BrowserModel()   // owns GeckoRuntime + GeckoSession, publishes url/title/progress
    var body: some View {
        VStack {
            TextField("URL", text: $browser.address).onSubmit { browser.load() }
            ProgressView(value: browser.progress)
            GeckoWebView(session: browser.session)
        }
    }
}
```

### Rust (`gecko-view-sys` via bindgen on the C header, plus safe `gecko-view` crate)
```rust
use gecko_view::{Runtime, Session};

fn main() -> anyhow::Result<()> {
    let rt = Runtime::new("/tmp/gv-profile")?;
    let mut s = Session::new(&rt);
    s.on_page_stop(|ok| println!("loaded ok={ok}"));
    s.open()?;
    s.load_uri("https://example.com")?;
    rt.run();   // for GUI hosts (winit/tao), use s.native_view() -> *mut NSView and attach it
    Ok(())
}
```

### Python (ctypes/cffi over `libGeckoView.dylib`; PyObjC for the NSView)
```python
import geckoview as gv

rt = gv.Runtime(profile_dir="/tmp/gv-profile")
s = gv.Session(rt)

@s.on_page_stop
def _(ok): print("loaded", ok)

s.open(); s.load_uri("https://example.com")

# GUI: embed in a PyObjC window
from AppKit import NSWindow
window.contentView().addSubview_(s.view())   # s.view() returns NSView via objc.objc_object
rt.run()
```

Work items added: `gecko_view.h` + versioning policy, ObjC++ implementation, `GeckoView` Swift overlay, `gecko-view-sys`/`gecko-view` crates, `geckoview` Python package (wheel, ctypes), and one runnable example per language in `examples/` doubling as CI smoke tests (load a local page, assert `on_page_stop` fires).

## Open decisions (see approval)
- Fork/out-of-tree patchset vs upstream-oriented in-tree app dir.
- Swift-first vs ObjC-first public API.
- SwiftPM / Rust crate / Python wheel DONE (2026-11-10): package dir is a Swift package (Sources/, hand-written XUL.xcframework hard-linked to XUL, Package.swift); crate packageable via GECKOVIEW_PREFIX; `tools/make-wheel.py` builds py3-none-macosx_11_0_arm64 with `geckoview-run`. libGeckoView now targets macOS 11. Tests: tools/test-swiftpm.sh, test-rust-crate.sh, test-wheel.sh pass. Not published (crates.io/PyPI/remote binaryTarget), wheel > PyPI default size limit.
- MINIMAL BROWSER DONE (2026-11-11): `examples/browser` (AppKit; toolbar with icons, floating link-hover status bar, Settings window for the home URL, SQLite bookmarks, bookmarks table). New engine event `GeckoView:LinkHover` -> `ContentDelegate.onLinkHover`. Bookmark add/remove/persistence and link hover verified by `GV_SELFTEST`. Hover fix: embedded `ChildView` gets its own NSTrackingArea (the window-level one lives in the hidden holder window), so hover/cursor work without first-responder focus.
- REBASED (2026-12-04): base is upstream `main` `6cd7e92` (164.0a1); earlier bases (`d4a9923`, `622cf82`) are in `patches/previous/`. Patch applies cleanly; all examples, hover, Cmd+Q and the four package tests pass. Upstream bumps `CLOBBER` from time to time, which forces a full rebuild (see `AGENTS.md`).
- HARDENED (2026-12-10): content sandbox level 3, updater compiled out, browser example permission prompts and private bookmark file; `tools/check-sandbox.sh`. Open: wasm sandboxing, Developer ID + notarization, window dragged between 1x and 2x displays keeps a stale size.
