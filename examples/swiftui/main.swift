import AppKit
import GeckoView
import SwiftUI

struct ContentView: View {
    @ObservedObject var browser: GeckoBrowser
    @State private var address = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Back") { browser.session.goBack() }.disabled(!browser.canGoBack)
                Button("Forward") { browser.session.goForward() }.disabled(!browser.canGoForward)
                TextField("URL", text: $address).onSubmit { browser.load(address) }
                if browser.isLoading { ProgressView().controlSize(.small) }
            }
            .padding(8)
            GeckoWebView(session: browser.session)
        }
        .onReceive(browser.$url) { address = $0 }
    }
}

// Gecko owns the main run loop, so SwiftUI's App lifecycle is not used:
// the SwiftUI view is hosted in an NSWindow created once Gecko is ready.
let browser = GeckoBrowser()
var window: NSWindow?
let env = ProcessInfo.processInfo.environment
let gvOrigin = (env["GV_ORIGIN"]?.split(separator: ",").compactMap { Double($0) }).flatMap { $0.count == 2 ? CGPoint(x: $0[0], y: $0[1]) : nil } ?? CGPoint(x: 200, y: 200)
// Default page: the test page shipped in the bundle.
let url = env["GV_URL"] ?? Bundle.main.url(forResource: "test-page", withExtension: "html")?.absoluteString ?? "about:blank"

// GV_SIZE=WxH overrides the window size (the page view is shorter by the toolbar).
let size = (env["GV_SIZE"]?.split(separator: "x").compactMap { Double($0) }).flatMap { $0.count == 2 ? CGSize(width: $0[0], height: $0[1]) : nil }
    ?? CGSize(width: 900, height: 640)

GeckoRuntime.onReady = {
    browser.open()
    let w = NSWindow(
        contentRect: NSRect(origin: gvOrigin, size: size),
        styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    w.title = "GeckoView (SwiftUI example)"
    let host = NSHostingView(rootView: ContentView(browser: browser))
    w.contentView = host
    w.setFrameOrigin(gvOrigin)
    w.makeKeyAndOrderFront(nil)
    window = w
    browser.load(url)

    // Automation shared by all examples (click coordinates are relative to the page view, below the toolbar).
    if let at = env["GV_CLICK_AT"]?.split(separator: ",").compactMap({ Double($0) }), at.count == 2 {
        DispatchQueue.main.asyncAfter(deadline: .now() + (Double(env["GV_CLICK_AFTER"] ?? "") ?? 6)) {
            browser.session.click(atX: at[0], y: at[1])
            print("[example] clicked at \(at[0]),\(at[1])")
        }
    }
    if let snapshot = env["GV_SNAPSHOT"] {
        DispatchQueue.main.asyncAfter(deadline: .now() + (Double(env["GV_SNAPSHOT_AFTER"] ?? "") ?? 10)) {
            let ok = browser.session.saveSnapshot(to: URL(fileURLWithPath: snapshot))
            print("[example] snapshot \(ok ? "saved" : "FAILED"): \(snapshot)")
            exit(ok ? 0 : 1)
        }
    }

    if let shot = ProcessInfo.processInfo.environment["GV_SHOT"] {
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            let n = redPixels(in: host, savingTo: shot)
            print("[example] red pixels in SwiftUI-hosted view: \(n), url=\(browser.url), loading=\(browser.isLoading)")
            exit(n > 100 ? 0 : 1)
        }
    }
}

GeckoRuntime.main(argc: CommandLine.argc, argv: CommandLine.unsafeArgv)
