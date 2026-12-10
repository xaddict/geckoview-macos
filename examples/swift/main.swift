import AppKit
import GeckoView

final class Progress: ProgressDelegate {
    func onPageStart(session: GeckoSession, url: String) { print("[example] page start: \(url)") }
    func onPageStop(session: GeckoSession, success: Bool) { print("[example] page stop, success=\(success)") }
}

final class Content: ContentDelegate {
    var onTitle: ((String) -> Void)?
    var onContextMenu: ((String) -> Void)?
    var lastTitle = ""
    func onTitleChange(session: GeckoSession, title: String) {
        lastTitle = title
        if ProcessInfo.processInfo.environment["GV_PRINT_TITLES"] != nil { print("[example] title: \(title)") }
        onTitle?(title)
    }
    func onContextMenu(session: GeckoSession, screenX: Int, screenY: Int, element: ContextElement) {
        onContextMenu?("link=\(element.linkUri ?? "-") type=\(element.type)")
    }
}

let progress = Progress()
let content = Content()
let scriptedPrompts = ScriptedPrompts()
let defaultPrompts = DefaultPromptDelegate()
let session = GeckoSession()
session.progressDelegate = progress
session.contentDelegate = content
if ProcessInfo.processInfo.environment["GV_PROMPT_TEST"] != nil || ProcessInfo.processInfo.environment["GV_PAGE_TEST"] != nil {
    scriptedPrompts.fileToChoose = URL(fileURLWithPath: ProcessInfo.processInfo.environment["GV_PROMPT_FILE"] ?? "/dev/null")
    session.promptDelegate = scriptedPrompts
} else if ProcessInfo.processInfo.environment["GV_NO_PROMPT_UI"] == nil {
    session.promptDelegate = defaultPrompts
}
var window: NSWindow?
let env = ProcessInfo.processInfo.environment
let gvOrigin = (env["GV_ORIGIN"]?.split(separator: ",").compactMap { Double($0) }).flatMap { $0.count == 2 ? CGPoint(x: $0[0], y: $0[1]) : nil } ?? CGPoint(x: 200, y: 200)
// Default page: the test page shipped in the bundle.
let url = env["GV_URL"] ?? Bundle.main.url(forResource: "test-page", withExtension: "html")?.absoluteString ?? "about:blank"

// GV_SIZE=WxH overrides the window size.
let size = (env["GV_SIZE"]?.split(separator: "x").compactMap { Double($0) }).flatMap { $0.count == 2 ? CGSize(width: $0[0], height: $0[1]) : nil }
    ?? CGSize(width: 900, height: 600)

GeckoRuntime.onReady = {
    session.open()
    let view = GeckoView(frame: NSRect(origin: .zero, size: size))
    view.session = session
    view.autoresizingMask = [.width, .height]

    let w = NSWindow(
        contentRect: NSRect(origin: gvOrigin, size: size),
        styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    w.title = "GeckoView (Swift example)"
    w.contentView = view
    w.setFrameOrigin(gvOrigin)
    w.makeKeyAndOrderFront(nil)
    window = w

    session.load(url)

    // Automation shared by all examples: GV_CLICK_AT="x,y" [GV_CLICK_AFTER=6] clicks at a point of the page,
    // GV_SNAPSHOT=file.png [GV_SNAPSHOT_AFTER=10] saves the page as a PNG and exits.
    if let at = env["GV_CLICK_AT"]?.split(separator: ",").compactMap({ Double($0) }), at.count == 2 {
        DispatchQueue.main.asyncAfter(deadline: .now() + (Double(env["GV_CLICK_AFTER"] ?? "") ?? 6)) {
            session.click(atX: at[0], y: at[1])
            print("[example] clicked at \(at[0]),\(at[1])")
        }
    }
    if let snapshot = env["GV_SNAPSHOT"] {
        DispatchQueue.main.asyncAfter(deadline: .now() + (Double(env["GV_SNAPSHOT_AFTER"] ?? "") ?? 10)) {
            let ok = session.saveSnapshot(to: URL(fileURLWithPath: snapshot))
            print("[example] snapshot \(ok ? "saved" : "FAILED"): \(snapshot)")
            exit(ok ? 0 : 1)
        }
    }

    if ProcessInfo.processInfo.environment["GV_PAGE_TEST"] != nil {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            runPageTest(window: w, view: view) { ok in exit(ok ? 0 : 1) }
        }
    }
    if ProcessInfo.processInfo.environment["GV_DIALOGS_TEST"] != nil {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            runDialogsTest(window: w, view: view) { ok in exit(ok ? 0 : 1) }
        }
    }
    if ProcessInfo.processInfo.environment["GV_AUTH_TEST"] != nil {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            runAuthTest(window: w) { ok in exit(ok ? 0 : 1) }
        }
    }
    if ProcessInfo.processInfo.environment["GV_DEFAULT_PROMPT_TEST"] != nil {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            runDefaultPromptTest(window: w) { ok in exit(ok ? 0 : 1) }
        }
    }
    if ProcessInfo.processInfo.environment["GV_PROMPT_TEST"] != nil {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            runPromptTest(window: w, view: view, scripted: scriptedPrompts) { ok in exit(ok ? 0 : 1) }
        }
    }
    if ProcessInfo.processInfo.environment["GV_GAPS_TEST"] != nil {
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            runGapsTest(window: w, view: view) { ok in exit(ok ? 0 : 1) }
        }
    }
    if ProcessInfo.processInfo.environment["GV_EDIT_TEST"] != nil {
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            runEditTest(window: w, view: view) { ok in exit(ok ? 0 : 1) }
        }
    }
    if ProcessInfo.processInfo.environment["GV_INPUT_TEST"] != nil {
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            runInputTest(window: w, view: view) { ok in exit(ok ? 0 : 1) }
        }
    }

    if let shot = ProcessInfo.processInfo.environment["GV_SHOT"] {
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            let n = redPixels(in: view.layer!, savingTo: shot)
            print("[example] red pixels in embedded view: \(n)")
            exit(n > 100 ? 0 : 1)
        }
    }
}

// Input test (GV_INPUT_TEST=1, with GV_URL=file://.../input-test.html): injects NSEvents through
// NSWindow.sendEvent, the same path real events take, and checks what the page reports.
func runInputTest(window w: NSWindow, view: GeckoView, done: @escaping (Bool) -> Void) {
    guard let cv = view.subviews.first else { return done(false) }
    var title = ""
    content.onTitle = { title = $0; print("[input] page title: \(title)") }

    func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {  // page coordinates, top-left origin
        cv.convert(NSPoint(x: x, y: cv.isFlipped ? y : cv.bounds.height - y), to: nil)
    }
    func mouse(_ type: NSEvent.EventType, _ p: NSPoint) {
        let e = NSEvent.mouseEvent(
            with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        w.sendEvent(e)
    }
    func key(_ ch: String, _ code: UInt16) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let e = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: w.windowNumber, context: nil, characters: ch, charactersIgnoringModifiers: ch,
                isARepeat: false, keyCode: code)!
            w.sendEvent(e)
        }
    }
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
    _ = w.makeFirstResponder(view)
    print("[input] key window: \(w.isKeyWindow), first responder: \(String(describing: w.firstResponder))")

    func step(_ delay: Double, _ f: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: f)
    }
    step(0.5) { key("h", 4); key("i", 34) }
    step(1.5) { mouse(.mouseMoved, point(170, 220)); mouse(.leftMouseDown, point(170, 220)); mouse(.leftMouseUp, point(170, 220)) }
    step(4.5) {
        // Scrolling is not covered here: injected wheel events do not reach Gecko, but real
        // trackpad/mouse scrolling in the window was confirmed manually.
        let results = [
            ("typed text", title.contains("input=hi")),
            ("key events", title.contains("key:h") && title.contains("key:i")),
            ("mouse click", title.contains("click@170,220")),
        ]
        for (name, ok) in results { print("[input] \(name): \(ok ? "OK" : "FAILED")") }
        done(results.allSatisfy { $0.1 })
    }
}

// Edit test (GV_EDIT_TEST=1): keyboard shortcuts + clipboard, and IME composition driven through
// NSTextInputClient the way an input method does. Saves and restores the plain-text clipboard.
func runEditTest(window w: NSWindow, view: GeckoView, done: @escaping (Bool) -> Void) {
    guard let cv = view.subviews.first, let ime = cv as? NSTextInputClient else { return done(false) }
    var title = ""
    content.onTitle = { title = $0 }
    let pb = NSPasteboard.general
    let savedClipboard = pb.string(forType: .string)
    pb.clearContents()

    func key(_ ch: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            w.sendEvent(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code)!)
        }
    }
    func step(_ delay: Double, _ f: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: f)
    }
    let none = NSRange(location: NSNotFound, length: 0)
    var candidateRect = NSRect.zero
    var clipboardAfterCopy: String?

    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
    _ = w.makeFirstResponder(view)

    step(0.5) { key("a", 0); key("b", 11); key("c", 8) }
    step(1.5) { key("a", 0, .command) }                                            // select all
    step(2.0) { key("c", 8, .command) }                                            // copy
    step(2.5) { clipboardAfterCopy = pb.string(forType: .string) }
    step(2.6) { key(String(UnicodeScalar(NSEvent.SpecialKey.rightArrow.rawValue)!), 124, [.numericPad, .function]) }
    step(3.1) { key("v", 9, .command) }                                            // paste
    step(4.0) {
        ime.setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0), replacementRange: none)
        print("[edit] after setMarkedText: hasMarkedText=\(ime.hasMarkedText()) markedRange=\(ime.markedRange()) selectedRange=\(ime.selectedRange())")
    }
    step(4.3) {
        print("[edit] active=\(NSApp.isActive) key=\(w.isKeyWindow) frontmost=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?")")
        candidateRect = ime.firstRect(forCharacterRange: NSRange(location: 0, length: 3), actualRange: nil)
    }
    step(4.6) {
        ime.insertText("日本", replacementRange: none)
        print("[edit] after insertText: hasMarkedText=\(ime.hasMarkedText())")
    }
    step(7.5) {
        // The page's text field is at (20,20) 300x30 in page coordinates.
        let fieldInView = NSRect(x: 20, y: cv.isFlipped ? 20 : cv.bounds.height - 50, width: 300, height: 30)
        let expected = w.convertToScreen(cv.convert(fieldInView, to: nil))
        let near = expected.insetBy(dx: -40, dy: -40)
        let results: [(String, Bool)] = [
            ("copy puts selection on clipboard", clipboardAfterCopy == "abc"),
            ("paste inserts it (input=abcabc)", title.contains("input=abcabc")),
            ("IME composition events", title.contains("compstart") && title.contains("compupdate=にほん")),
            ("IME commit", title.contains("compend=日本") && title.contains("input=abcabc日本")),
            ("IME candidate rect on the field", near.contains(candidateRect.origin)),
        ]
        print("[edit] title: \(title)")
        print("[edit] clipboard after copy: \(String(describing: clipboardAfterCopy))")
        print("[edit] candidate rect: \(candidateRect), field on screen: \(expected)")
        for (name, ok) in results { print("[edit] \(name): \(ok ? "OK" : "FAILED")") }
        pb.clearContents()
        if let savedClipboard { pb.setString(savedClipboard, forType: .string) }
        done(results.allSatisfy { $0.1 })
    }
}

// Gaps test (GV_GAPS_TEST=1): undo, Tab focus traversal, cursor changes, drag selection and the
// context-menu event, all injected as NSEvents. Hands off the mouse and keyboard while it runs.
func runGapsTest(window w: NSWindow, view: GeckoView, done: @escaping (Bool) -> Void) {
    guard let cv = view.subviews.first else { return done(false) }
    let d = InputDriver(window: w, content: cv)
    var title = ""
    var contextMenus: [String] = []
    content.onTitle = { title = $0 }
    content.onContextMenu = { contextMenus.append($0) }
    var cursors: [String: Bool] = [:]
    func cursorIs(_ name: String, _ c: NSCursor) {
        let cur = NSCursor.current
        print("[gaps] cursor probe \(name): current hotSpot=\(cur.hotSpot) size=\(cur.image.size) pointingHand hotSpot=\(NSCursor.pointingHand.hotSpot) iBeam hotSpot=\(NSCursor.iBeam.hotSpot) arrow hotSpot=\(NSCursor.arrow.hotSpot)")
        cursors[name] = cur == c
    }

    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
    _ = w.makeFirstResponder(view)

    d.step(0.5) { d.key("a", 0); d.key("b", 11); d.key("c", 8) }
    d.step(1.3) { d.key("z", 6, .command) }                               // undo
    d.step(2.0) { d.key("\t", 48) }                                       // Tab -> button
    d.step(2.6) { d.key("\u{19}", 48, .shift) }                           // Shift+Tab -> field
    d.step(3.2) { d.hover(440, 150) }                         // over cursor:pointer
    d.step(3.7) { cursorIs("pointing hand over a cursor:pointer element", .pointingHand) }
    d.step(3.8) { d.hover(100, 352) }                         // over text
    d.step(4.3) { cursorIs("I-beam over text", .iBeam) }
    d.step(4.4) { d.hover(170, 250) }                         // plain area
    d.step(4.9) { cursorIs("arrow over plain content", .arrow) }
    d.step(5.0) { d.mouse(.rightMouseDown, 380, 272); d.mouse(.rightMouseUp, 380, 272) }   // before any text is selected
    d.step(6.0) { d.mouse(.leftMouseDown, 22, 352); d.mouse(.leftMouseDragged, 120, 352); d.mouse(.leftMouseDragged, 260, 352); d.mouse(.leftMouseUp, 260, 352) }
    d.step(8.0) {
        let results: [(String, Bool)] = [
            ("undo (inputType historyUndo)", title.contains(":historyUndo")),
            ("Tab moves focus to the button", title.contains("focus:b")),
            ("Shift+Tab moves focus back", title.range(of: "focus:b.*focus:field", options: .regularExpression) != nil),
        ] + cursors.sorted { $0.key < $1.key }.map { ($0.key, $0.value) } + [
            ("hover reaches the page (mouseover)", title.contains("over:pointer") && title.contains("over:text")),
            ("drag selects text", title.contains("sel=select this")),
            ("contextmenu DOM event", title.contains("contextmenu@380,272")),
            ("onContextMenu delegate for a link", contextMenus.contains { $0.contains("https://example.org/") }),
        ]
        print("[gaps] title: \(title)")
        print("[gaps] context menus: \(contextMenus)")
        for (name, ok) in results { print("[gaps] \(name): \(ok ? "OK" : "FAILED")") }
        done(results.allSatisfy { $0.1 })
    }
}

// Prompt test (GV_PROMPT_TEST=1, with GV_URL=file://.../prompt-test.html): a scripted PromptDelegate answers
// JavaScript dialogs, a <select> and a file input (the last two are triggered by injected clicks).
final class ScriptedPrompts: PromptDelegate {
    var seen: [String] = []
    var fileToChoose = URL(fileURLWithPath: "/dev/null")
    func onAlertPrompt(session: GeckoSession, prompt: AlertPrompt) async -> Bool {
        seen.append("alert:\(prompt.message ?? "")")
        return false
    }
    func onButtonPrompt(session: GeckoSession, prompt: ButtonPrompt) async -> ButtonPromptResult? {
        seen.append("button:\(prompt.message ?? ""):\(prompt.buttons.map { $0.title })")
        return ButtonPromptResult(role: .positive)
    }
    func onTextPrompt(session: GeckoSession, prompt: TextPrompt) async -> TextPromptResult? {
        seen.append("text:\(prompt.message ?? ""):default=\(prompt.defaultValue ?? "")")
        return TextPromptResult(text: "typed")
    }
    func onChoicePrompt(session: GeckoSession, prompt: ChoicePrompt) async -> [String]? {
        seen.append("choice:\(prompt.choices.compactMap { $0.label })")
        return [prompt.choices[1].id]
    }
    func onFilePrompt(session: GeckoSession, prompt: FilePrompt) async -> [URL]? {
        seen.append("file:\(prompt.mode)")
        return [fileToChoose]
    }
}

func runPromptTest(window w: NSWindow, view: GeckoView, scripted: ScriptedPrompts, done: @escaping (Bool) -> Void) {
    guard let cv = view.subviews.first else { return done(false) }
    let d = InputDriver(window: w, content: cv)
    var title = ""
    content.onTitle = { title = $0 }
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
    _ = w.makeFirstResponder(view)
    func click(_ x: CGFloat, _ y: CGFloat) { d.mouse(.leftMouseDown, x, y); d.mouse(.leftMouseUp, x, y) }
    d.step(5) { click(60, 112) }      // opens the <select>
    d.step(7) { click(50, 215) }      // opens the file chooser
    d.step(10) {
        let results: [(String, Bool)] = [
            ("alert reaches the delegate", scripted.seen.contains("alert:hello alert")),
            ("page continues after alert", title.contains("alert-done")),
            ("confirm: positive button -> true", title.contains("confirm=true")),
            ("prompt: text returned to the page", title.contains("prompt=typed") && scripted.seen.contains("text:your name?:default=default")),
            ("select: choice reaches the page", title.contains("select=b") && scripted.seen.contains("choice:[\"one\", \"two\", \"three\"]")),
            ("file input: chosen file reaches the page", title.contains("file=hello.html")),
        ]
        print("[prompt] title: \(title)")
        print("[prompt] delegate saw: \(scripted.seen)")
        for (name, ok) in results { print("[prompt] \(name): \(ok ? "OK" : "FAILED")") }
        done(results.allSatisfy { $0.1 })
    }
}

// Default-dialog test (GV_DEFAULT_PROMPT_TEST=1, with GV_URL=file://.../prompt-test.html): the page's alert, confirm
// and prompt must appear as NSAlert sheets on the window; the test presses their first button like a user would.
func runDefaultPromptTest(window w: NSWindow, done: @escaping (Bool) -> Void) {
    var title = ""
    content.onTitle = { title = $0 }
    var sheets: [String] = []
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
    func texts(_ v: NSView) -> [String] {
        (v as? NSTextField).map { [$0.stringValue] } ?? [] + v.subviews.flatMap(texts)
    }
    func poll(_ remaining: Int) {
        if let sheet = w.attachedSheet {
            let strings = texts(sheet.contentView!).filter { !$0.isEmpty }
            sheets.append(strings.joined(separator: " / "))
            w.endSheet(sheet, returnCode: .alertFirstButtonReturn)   // the default (first) button
        }
        if remaining > 0 && sheets.count < 3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { poll(remaining - 1) }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                let results: [(String, Bool)] = [
                    ("three sheets appeared on the window", sheets.count == 3),
                    ("alert sheet shows the page's text", sheets.first?.contains("hello alert") ?? false),
                    ("confirm sheet shows the page's text", sheets.dropFirst().first?.contains("really?") ?? false),
                    ("text sheet shows the page's text", sheets.last?.contains("your name?") ?? false),
                    ("page got the answers (OK, true, default text)", title.contains("alert-done") && title.contains("confirm=true") && title.contains("prompt=default")),
                ]
                print("[default-prompts] sheets: \(sheets)")
                print("[default-prompts] title: \(title)")
                for (name, ok) in results { print("[default-prompts] \(name): \(ok ? "OK" : "FAILED")") }
                done(results.allSatisfy { $0.1 })
            }
        }
    }
    poll(40)
}

// Dialogs test (GV_DIALOGS_TEST=1 with dialogs-test.html; GV_AUTH_TEST=1 with an auth-server URL): drives the real
// AppKit dialogs of DefaultPromptDelegate. A responder watches for sheets on the window, recognises each by its
// contents, fills the controls in like a user and presses a button; injected clicks provoke the prompts.
func allViews(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(allViews) }

final class SheetResponder {
    let window: NSWindow
    var log: [String] = []
    var signInLayout: (label: CGFloat, fields: [CGFloat])?
    private var last: NSWindow?
    init(window: NSWindow) { self.window = window }

    func tick() {
        defer { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.tick() } }
        guard let sheet = window.attachedSheet, sheet !== last, let root = sheet.contentView else { return }
        last = sheet
        let views = allViews(root)
        let texts = views.compactMap { ($0 as? NSTextField)?.stringValue }.filter { !$0.isEmpty }
        let ok = NSApplication.ModalResponse.alertFirstButtonReturn
        if sheet is NSOpenPanel {
            log.append("file panel")
            window.endSheet(sheet, returnCode: .cancel)
        } else if let password = views.first(where: { $0 is NSSecureTextField }) as? NSSecureTextField {
            log.append("sign-in: \(texts)")
            root.layoutSubtreeIfNeeded()
            let labelWidth = views.compactMap { $0 as? NSTextField }.filter { !$0.isEditable && $0.stringValue.contains("requesting") }.map(\.frame.width).max() ?? 0
            let fieldWidths = views.compactMap { $0 as? NSTextField }.filter { $0.isEditable }.map(\.frame.width)
            signInLayout = (labelWidth, fieldWidths)
            if let path = ProcessInfo.processInfo.environment["GV_SHEET_PNG"],
                let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds)
            {
                root.cacheDisplay(in: root.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            (views.first { ($0 as? NSTextField)?.isEditable == true && !($0 is NSSecureTextField) } as? NSTextField)?.stringValue = "ada"
            password.stringValue = "secret"
            window.endSheet(sheet, returnCode: ok)
        } else if let well = views.first(where: { $0 is NSColorWell }) as? NSColorWell {
            log.append("color picker")
            well.color = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
            window.endSheet(sheet, returnCode: ok)
        } else if let picker = views.first(where: { $0 is NSDatePicker }) as? NSDatePicker {
            log.append("date picker: \(picker.datePickerElements)")
            picker.dateValue = Calendar.current.date(from: DateComponents(year: 2027, month: 3, day: 4, hour: 12))!
            window.endSheet(sheet, returnCode: ok)
        } else if let boxes = Optional(views.compactMap { $0 as? NSButton }.filter { ["alpha", "beta", "gamma", "delta"].contains($0.title) }), !boxes.isEmpty {
            log.append("multi-select: \(boxes.map { $0.title })")
            for box in boxes where ["beta", "gamma"].contains(box.title) { box.state = .on }
            window.endSheet(sheet, returnCode: ok)
        } else if texts.joined(separator: " ").contains("popup") {
            log.append("popup: \(texts)")
            window.endSheet(sheet, returnCode: .alertSecondButtonReturn)   // Block
        } else {
            log.append("other sheet: \(texts)")
            window.endSheet(sheet, returnCode: ok)
        }
    }
}

func runDialogsTest(window w: NSWindow, view: GeckoView, done: @escaping (Bool) -> Void) {
    guard let cv = view.subviews.first else { return done(false) }
    let d = InputDriver(window: w, content: cv)
    let responder = SheetResponder(window: w)
    MainActor.assumeIsolated {
        defaultPrompts.willShowMenu = { menu in
            // Stand-in for a mouse click on the second item while the menu is open.
            let t = Timer(timeInterval: 0.4, repeats: false) { _ in
                menu.performActionForItem(at: 1)
                menu.cancelTracking()
            }
            RunLoop.main.add(t, forMode: .common)
        }
    }
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
    _ = w.makeFirstResponder(view)
    responder.tick()
    func click(_ x: CGFloat, _ y: CGFloat) { d.mouse(.leftMouseDown, x, y); d.mouse(.leftMouseUp, x, y) }
    d.step(2) { click(60, 212) }       // multi-select listbox, below its last option (the click then targets the <select>)
    d.step(5) { click(50, 335) }       // "pick date" button -> date.showPicker()
    d.step(8) { click(190, 335) }      // "pick color" button -> color.showPicker()
    d.step(11) { click(50, 252) }      // file input
    d.step(14) { click(400, 252) }     // <select> dropdown
    d.step(19) {
        let title = content.lastTitle
        let results: [(String, Bool)] = [
            ("blocked popup asks the embedder (sheet shows the URL)", responder.log.contains { $0.hasPrefix("popup:") && $0.contains("https://example.org/popup") }),
            ("blocked popup: page sees the popup as blocked", title.contains("popup=blocked")),
            ("multi-select dialog -> page gets beta,gamma", title.contains("multi=b,c")),
            ("date picker dialog -> page gets 2027-03-04", title.contains("date=2027-03-04")),
            ("color picker dialog -> page gets #ff0000", title.contains("color=#ff0000")),
            ("file chooser panel opens (cancel leaves the input empty)", responder.log.contains("file panel") && !title.contains("file=")),
            ("<select> menu item -> page gets sel=b", title.contains("sel=b")),
        ]
        print("[dialogs] title: \(title)")
        print("[dialogs] sheets: \(responder.log)")
        for (name, ok) in results { print("[dialogs] \(name): \(ok ? "OK" : "FAILED")") }
        done(results.allSatisfy { $0.1 })
    }
}

func runAuthTest(window w: NSWindow, done: @escaping (Bool) -> Void) {
    let responder = SheetResponder(window: w)
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
    responder.tick()
    DispatchQueue.main.asyncAfter(deadline: .now() + 9) {
        let title = content.lastTitle
        let results: [(String, Bool)] = [
            ("sign-in sheet appears with the site's realm", responder.log.contains { $0.hasPrefix("sign-in:") }),
            ("credentials from the sheet are accepted by the server", title.contains("authenticated:ada")),
            ("both fields span the dialog's text column", {
                guard let l = responder.signInLayout, l.fields.count == 2 else { return false }
                return l.fields.allSatisfy { abs($0 - l.label) <= 4 }
            }()),
        ]
        print("[auth] widths (text column, fields): \(String(describing: responder.signInLayout))")
        print("[auth] sheets: \(responder.log)")
        print("[auth] title: \(title)")
        for (name, ok) in results { print("[auth] \(name): \(ok ? "OK" : "FAILED")") }
        done(results.allSatisfy { $0.1 })
    }
}

// Page test (GV_PAGE_TEST=1 with GV_URL=<test-page.html>?auto=alert,confirm,prompt,dialog,popover): the page runs the
// demos itself first (scripted prompt delegate answers), then the toolbar buttons and anchor links are clicked at
// their fixed coordinates (button i: x = 63 + 118*i, y = 24; link i: same x, y = 64).
func runPageTest(window w: NSWindow, view: GeckoView, scripted: ScriptedPrompts = scriptedPrompts, done: @escaping (Bool) -> Void) {
    guard let cv = view.subviews.first else { return done(false) }
    let d = InputDriver(window: w, content: cv)
    let plain = URLComponents(string: url).map { c -> String in var c = c; c.query = nil; return c.string ?? url } ?? url
    var results: [(String, Bool)] = []
    func check(_ name: String, _ ok: Bool) { results.append((name, ok)); print("[page] \(name): \(ok ? "OK" : "FAILED")") }
    func title() -> String { content.lastTitle }
    func click(_ x: CGFloat, _ y: CGFloat) { d.mouse(.leftMouseDown, x, y); d.mouse(.leftMouseUp, x, y) }
    func button(_ i: Int) { click(63 + 118 * CGFloat(i), 24) }
    func link(_ i: Int) { click(63 + 118 * CGFloat(i), 64) }
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
    _ = w.makeFirstResponder(view)

    // Phase 1: the page's automatic demos.
    d.step(10) {
        let t = title()
        print("[page] title after auto run: \(t)")
        check("page is at least 2x the window height (layout=ok)", t.contains("layout=ok"))
        check("alert() answered by the app", t.contains("alert=done") && scripted.seen.contains("alert:Hello from alert()"))
        check("confirm() -> true", t.contains("confirm=true"))
        check("prompt() -> typed text", t.contains("prompt=typed"))
        check("in-page <dialog> opened and closed", t.contains("dialog=ok"))
        check("popover opened and closed", t.contains("popover=open") && t.contains("popover=closed"))
        check("auto run finished", t.contains("auto=finished"))
        session.load(plain)
    }
    // Phase 2: clicks on the real page.
    d.step(14) { button(5) }                                   // popover button
    d.step(15.5) { check("click opens the popover", title().contains("popover=open")); d.key("\u{1b}", 53) }
    d.step(17) { check("Escape closes the popover", title().contains("popover=closed")) }
    d.step(17.5) { button(3) }                                 // modal dialog button
    d.step(19) { d.key("\u{1b}", 53) }
    d.step(20.5) { check("click opens a modal <dialog>, Escape closes it", title().contains("dialog=")) }
    d.step(21) { button(6) }                                   // window.open() button
    d.step(22.5) { check("window.open() button works without hanging (popup refused by the app)", title().contains("popup=blocked")) }
    d.step(23) { link(3) }                                     // "Forms" anchor
    d.step(24.5) {
        let t = title()
        check("anchor link scrolls the page (#forms)", t.contains("hash=#forms") && !t.contains("hash=#forms scrollY=0"))
        done(results.allSatisfy { $0.1 })
    }
}

GeckoRuntime.main(argc: CommandLine.argc, argv: CommandLine.unsafeArgv)
