import AppKit
import GeckoView
import SQLite3

// A minimal browser: Home / Back / Forward / URL field / Bookmark / Bookmarks, a link-hover status bar,
// a Settings window for the home URL and bookmarks kept in SQLite.

let defaultHome = "https://duckduckgo.com"
let env = ProcessInfo.processInfo.environment
let gvOrigin = (env["GV_ORIGIN"]?.split(separator: ",").compactMap { Double($0) }).flatMap { $0.count == 2 ? CGPoint(x: $0[0], y: $0[1]) : nil } ?? CGPoint(x: 200, y: 200)
let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

// MARK: - Bookmarks (SQLite)

struct Bookmark {
    let id: Int64
    let title: String
    let url: String
    let added: Date
}

final class BookmarkStore {
    private var db: OpaquePointer?

    init(dir: URL) {
        let fm = FileManager.default
        let file = dir.appendingPathComponent("bookmarks.sqlite")
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        sqlite3_open(file.path, &db)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        run("CREATE TABLE IF NOT EXISTS bookmarks (id INTEGER PRIMARY KEY, key TEXT UNIQUE NOT NULL, url TEXT NOT NULL, title TEXT NOT NULL, added REAL NOT NULL)")
    }

    /// Pages count as the same bookmark when they differ only in query or fragment.
    static func key(_ url: String) -> String {
        guard var c = URLComponents(string: url) else { return url }
        c.query = nil
        c.fragment = nil
        return c.string ?? url
    }

    func contains(_ url: String) -> Bool {
        !run("SELECT 1 FROM bookmarks WHERE key = ?", [Self.key(url)]).isEmpty
    }

    func add(url: String, title: String) {
        run("INSERT OR IGNORE INTO bookmarks (key, url, title, added) VALUES (?, ?, ?, ?)",
            [Self.key(url), url, title.isEmpty ? url : title, Date().timeIntervalSince1970])
    }

    func remove(url: String) { run("DELETE FROM bookmarks WHERE key = ?", [Self.key(url)]) }
    func remove(id: Int64) { run("DELETE FROM bookmarks WHERE id = ?", [id]) }

    func all() -> [Bookmark] {
        run("SELECT id, title, url, added FROM bookmarks ORDER BY added DESC").map {
            Bookmark(id: $0[0] as! Int64, title: $0[1] as! String, url: $0[2] as! String,
                     added: Date(timeIntervalSince1970: $0[3] as! Double))
        }
    }

    @discardableResult
    private func run(_ sql: String, _ args: [Any] = []) -> [[Any]] {
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(st) }
        for (i, a) in args.enumerated() {
            let n = Int32(i + 1)
            switch a {
            case let s as String: sqlite3_bind_text(st, n, s, -1, SQLITE_TRANSIENT)
            case let d as Double: sqlite3_bind_double(st, n, d)
            case let v as Int64: sqlite3_bind_int64(st, n, v)
            default: break
            }
        }
        var rows = [[Any]]()
        while sqlite3_step(st) == SQLITE_ROW {
            rows.append((0..<sqlite3_column_count(st)).map { c -> Any in
                switch sqlite3_column_type(st, c) {
                case SQLITE_INTEGER: return sqlite3_column_int64(st, c)
                case SQLITE_FLOAT: return sqlite3_column_double(st, c)
                default: return sqlite3_column_text(st, c).map { String(cString: $0) } ?? ""
                }
            })
        }
        return rows
    }
}

// MARK: - Helpers

func symbol(_ name: String, _ label: String) -> NSImage {
    NSImage(systemSymbolName: name, accessibilityDescription: label) ?? NSImage()
}

func iconButton(_ name: String, _ label: String, _ target: AnyObject, _ action: Selector) -> NSButton {
    let b = NSButton(image: symbol(name, label), target: target, action: action)
    b.bezelStyle = .texturedRounded
    b.toolTip = label
    return b
}

/// Turns what was typed in the URL field into something loadable: URL, bare host or search.
func normalize(_ text: String) -> String {
    let s = text.trimmingCharacters(in: .whitespaces)
    if s.contains("://") || s.hasPrefix("about:") { return s }
    if !s.contains(" ") && (s.contains(".") || s.hasPrefix("localhost")) { return "https://" + s }
    return "https://duckduckgo.com/?q=" + (s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s)
}

var homeURL: String {
    get {
        let v = UserDefaults.standard.string(forKey: "homeURL") ?? ""
        return v.isEmpty ? defaultHome : v
    }
    set { UserDefaults.standard.set(newValue, forKey: "homeURL") }
}

// MARK: - Bookmarks window

final class BookmarksWindow: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let window: NSWindow
    private let table = NSTableView()
    private let store: BookmarkStore
    private var rows: [Bookmark] = []
    var onChange: () -> Void = {}
    private let dateFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    init(store: BookmarkStore) {
        self.store = store
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 360),
                          styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Bookmarks"
        window.isReleasedWhenClosed = false
        super.init()
        for (id, title, width) in [("title", "Title", 240.0), ("url", "URL", 270.0), ("added", "Added date", 150.0), ("remove", "", 50.0)] {
            let c = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            c.title = title
            c.width = width
            table.addTableColumn(c)
        }
        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        window.contentView = scroll
    }

    func show() {
        reload()
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    func reload() {
        rows = store.all()
        table.reloadData()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let b = rows[row]
        switch column?.identifier.rawValue {
        case "remove":
            let btn = iconButton("trash", "Remove bookmark", self, #selector(remove(_:)))
            btn.isBordered = false
            btn.contentTintColor = .systemRed
            return btn
        case let id?:
            let text = id == "title" ? b.title : id == "url" ? b.url : dateFormat.string(from: b.added)
            let f = NSTextField(labelWithString: text)
            f.lineBreakMode = .byTruncatingTail
            f.toolTip = text
            return f
        default: return nil
        }
    }

    @objc func remove(_ sender: NSButton) {
        let row = table.row(for: sender)
        guard row >= 0 else { return }
        store.remove(id: rows[row].id)
        reload()
        onChange()
    }
}

// MARK: - Browser

final class Browser: NSObject, NavigationDelegate, ContentDelegate, NSTextFieldDelegate {
    let session = GeckoSession()
    let store: BookmarkStore
    let window: NSWindow
    let geckoView = GeckoView(frame: .zero)
    let backButton: NSButton, forwardButton: NSButton, homeButton: NSButton
    let bookmarkButton: NSButton, bookmarksButton: NSButton
    let urlField = NSTextField()
    let status = NSTextField(labelWithString: "")
    lazy var bookmarksWindow: BookmarksWindow = {
        let w = BookmarksWindow(store: store)
        w.onChange = { [unowned self] in updateBookmarkButton() }
        return w
    }()
    var currentURL = ""
    var pageTitle = ""
    var settings: NSWindow?
    var homeField: NSTextField?

    override init() {
        let dir = env["GV_BROWSER_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("GeckoViewBrowser")
        store = BookmarkStore(dir: dir)
        let size = (env["GV_SIZE"]?.split(separator: "x").compactMap { Double($0) }).flatMap { $0.count == 2 ? CGSize(width: $0[0], height: $0[1]) : nil }
            ?? CGSize(width: 1000, height: 700)
        window = NSWindow(contentRect: NSRect(origin: gvOrigin, size: size),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "GeckoView Browser"
        backButton = NSButton(); forwardButton = NSButton(); homeButton = NSButton()
        bookmarkButton = NSButton(); bookmarksButton = NSButton()
        super.init()

        for (b, name, label, action) in [
            (backButton, "chevron.left", "Back", #selector(goBack)),
            (forwardButton, "chevron.right", "Forward", #selector(goForward)),
            (homeButton, "house", "Home", #selector(goHome)),
            (bookmarkButton, "star", "Bookmark this page", #selector(toggleBookmark)),
            (bookmarksButton, "book", "Bookmarks", #selector(showBookmarks)),
        ] {
            b.image = symbol(name, label)
            b.target = self
            b.action = action
            b.bezelStyle = .texturedRounded
            b.toolTip = label
        }
        backButton.isEnabled = false
        forwardButton.isEnabled = false
        urlField.placeholderString = "Search or enter address"
        urlField.target = self
        urlField.action = #selector(urlEntered)
        urlField.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let bar = NSStackView(views: [backButton, forwardButton, homeButton, urlField, bookmarkButton, bookmarksButton])
        bar.spacing = 6
        bar.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)

        // Floating status bar over the page, bottom left.
        status.wantsLayer = true
        status.layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.92).cgColor
        status.layer?.cornerRadius = 4
        status.layer?.borderWidth = 0.5
        status.layer?.borderColor = NSColor.separatorColor.cgColor
        status.font = .systemFont(ofSize: 11)
        status.lineBreakMode = .byTruncatingMiddle
        status.isHidden = true
        // A long link URL must truncate, not widen the window (priorities above 490 resize windows).
        status.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(250), for: .horizontal)

        let content = NSView()
        let sep = NSBox()
        sep.boxType = .separator
        for v in [bar, sep, geckoView, status] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: content.topAnchor),
            bar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            sep.topAnchor.constraint(equalTo: bar.bottomAnchor),
            sep.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            geckoView.topAnchor.constraint(equalTo: sep.bottomAnchor),
            geckoView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            geckoView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            geckoView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            status.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 8),
            status.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -8),
            status.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -8),
        ])
        content.addSubview(status, positioned: .above, relativeTo: geckoView)
        window.contentView = content

        session.navigationDelegate = self
        session.contentDelegate = self
        session.permissionDelegate = self
    }

    func start() {
        session.open()
        geckoView.session = session
        window.setFrameOrigin(gvOrigin)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        session.load(env["GV_URL"] ?? homeURL)
    }

    // Toolbar actions
    @objc func goBack() { session.goBack() }
    @objc func goForward() { session.goForward() }
    @objc func goHome() { session.load(homeURL) }
    @objc func urlEntered() {
        guard !urlField.stringValue.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        session.load(normalize(urlField.stringValue))
        window.makeFirstResponder(geckoView)
    }
    @objc func showBookmarks() { bookmarksWindow.show() }
    @objc func toggleBookmark() {
        guard !currentURL.isEmpty else { return }
        if store.contains(currentURL) { store.remove(url: currentURL) } else { store.add(url: currentURL, title: pageTitle) }
        updateBookmarkButton()
        if bookmarksWindow.window.isVisible { bookmarksWindow.reload() }
    }

    func updateBookmarkButton() {
        let on = !currentURL.isEmpty && store.contains(currentURL)
        bookmarkButton.image = symbol(on ? "star.fill" : "star", on ? "Remove bookmark" : "Bookmark this page")
        bookmarkButton.contentTintColor = on ? .systemYellow : nil
        bookmarkButton.toolTip = on ? "Remove bookmark" : "Bookmark this page"
    }

    // Settings
    @objc func showSettings() {
        if settings == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 148),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Settings"
            w.isReleasedWhenClosed = false
            let label = NSTextField(labelWithString: "Home URL")
            let field = NSTextField()
            field.placeholderString = defaultHome
            let save = NSButton(title: "Save", target: self, action: #selector(saveSettings))
            save.keyEquivalent = "\r"
            let pad: CGFloat = 32
            let content = NSView()
            for v in [label, field, save] {
                v.translatesAutoresizingMaskIntoConstraints = false
                content.addSubview(v)
            }
            NSLayoutConstraint.activate([
                label.topAnchor.constraint(equalTo: content.topAnchor, constant: pad),
                label.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: pad),
                field.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 6),
                field.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: pad),
                field.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -pad),
                save.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 14),
                save.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -pad),
                save.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -pad),
            ])
            w.contentView = content
            settings = w
            homeField = field
        }
        homeField?.stringValue = homeURL
        settings?.center()
        settings?.makeKeyAndOrderFront(nil)
    }

    @objc func saveSettings() {
        let v = homeField?.stringValue.trimmingCharacters(in: .whitespaces) ?? ""
        homeURL = v.isEmpty ? defaultHome : normalize(v)
        settings?.close()
    }

    // Delegates
    func onLocationChange(session: GeckoSession, url: String?, permissions: [ContentPermission]) {
        currentURL = url ?? ""
        pageTitle = ""
        urlField.stringValue = currentURL
        updateBookmarkButton()
    }
    func onCanGoBack(session: GeckoSession, canGoBack: Bool) { backButton.isEnabled = canGoBack }
    func onCanGoForward(session: GeckoSession, canGoForward: Bool) { forwardButton.isEnabled = canGoForward }
    func onTitleChange(session: GeckoSession, title: String) {
        pageTitle = title
        window.title = title.isEmpty ? "GeckoView Browser" : title
    }
    func onLinkHover(session: GeckoSession, url: String?) {
        if env["GV_LOG_EVENTS"] != nil { print("[browser] onLinkHover \(url ?? "nil")") }
        status.stringValue = " \(url ?? "") "
        status.isHidden = url == nil
    }
}

// MARK: - Permissions

// Sites get nothing unless the user says yes: location and notifications are asked, every other permission and
// all camera/microphone requests are denied.
extension Browser: PermissionDelegate {
    func onContentPermissionRequest(session: GeckoSession, perm: ContentPermission) async -> ContentPermission.Value {
        let what: String
        switch perm.permission {
        case .geolocation: what = "see your location"
        case .desktopNotification: what = "show notifications"
        default: return .deny
        }
        let site = URL(string: perm.uri)?.host ?? perm.uri
        return await MainActor.run {
            let alert = NSAlert()
            alert.messageText = "Allow \(site) to \(what)?"
            alert.addButton(withTitle: "Allow")
            alert.addButton(withTitle: "Don't Allow")
            return alert.runModal() == .alertFirstButtonReturn ? .allow : .deny
        }
    }

    func onMediaPermissionRequest(session: GeckoSession, uri: String, video: [MediaSource]?, audio: [MediaSource]?) async
        -> SelectedMediaSources? { nil }
}

// MARK: - Menu and start-up

func buildMenu(_ browser: Browser) {
    let main = NSMenu()
    func add(_ menu: NSMenu, _ title: String, _ action: Selector?, _ key: String = "", target: AnyObject? = nil) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = target
    }
    let appMenu = NSMenu()
    add(appMenu, "Settings…", #selector(Browser.showSettings), ",", target: browser)
    appMenu.addItem(.separator())
    add(appMenu, "Quit GeckoView Browser", #selector(NSApplication.terminate(_:)), "q")
    main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = appMenu

    let edit = NSMenu(title: "Edit")
    add(edit, "Cut", #selector(NSText.cut(_:)), "x")
    add(edit, "Copy", #selector(NSText.copy(_:)), "c")
    add(edit, "Paste", #selector(NSText.paste(_:)), "v")
    add(edit, "Select All", #selector(NSText.selectAll(_:)), "a")
    main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit

    let nav = NSMenu(title: "Navigate")
    add(nav, "Back", #selector(Browser.goBack), "[", target: browser)
    add(nav, "Forward", #selector(Browser.goForward), "]", target: browser)
    add(nav, "Home", #selector(Browser.goHome), "H", target: browser)
    add(nav, "Open Location", #selector(Browser.focusURL), "l", target: browser)
    add(nav, "Bookmark This Page", #selector(Browser.toggleBookmark), "d", target: browser)
    add(nav, "Show Bookmarks", #selector(Browser.showBookmarks), "b", target: browser)
    main.addItem(withTitle: "Navigate", action: nil, keyEquivalent: "").submenu = nav
    NSApp.mainMenu = main
}

extension Browser {
    @objc func focusURL() { window.makeFirstResponder(urlField) }
}

// Created in GeckoRuntime.onReady: building windows earlier would create a plain NSApplication before Gecko's own.
var browser: Browser!

/// GV_SELFTEST=1: drives the toolbar through its own actions and prints what happened, then exits.
func dumpMenu(_ m: NSMenu, _ depth: Int = 0) {
    for i in m.items {
        print("[browser] menu \(String(repeating: "  ", count: depth))\(i.isSeparatorItem ? "---" : i.title) key=\(i.keyEquivalent) alt=\(i.isAlternate) hidden=\(i.isHidden) action=\(String(describing: i.action)) target=\(String(describing: i.target.map { type(of: $0) }))")
        if let sub = i.submenu { dumpMenu(sub, depth + 1) }
    }
}

func selfTest() {
    if env["GV_DUMP_MENU"] != nil, let m = NSApp.mainMenu { dumpMenu(m) }
    func say(_ s: String) { print("[browser] \(s)") }
    func shot(_ w: NSWindow, _ name: String) {
        guard let dir = env["GV_SELFTEST_DIR"], let v = w.contentView,
              let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + name))
    }
    if let at = env["GV_HOVER_AT"]?.split(separator: ",").compactMap({ Double($0) }), at.count == 2 {
        let driver = InputDriver(window: browser.window, content: browser.geckoView)
        driver.hover(at[0] + 40, at[1] + 200)
        driver.hover(at[0], at[1])
        for i in 1...6 {  // injected moves are sometimes dropped while the actor starts: repeat
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4 * Double(i)) { driver.hover(at[0] + Double(i % 2) * 3, at[1] + Double(i % 3)) }
        }
        browser.window.contentView?.layoutSubtreeIfNeeded()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) {
            say("hover status=\"\(browser.status.stringValue)\" hidden=\(browser.status.isHidden)")
            shot(browser.window, "hover.png")
            runChecks()
        }
        return
    }
    runChecks()
}

func runChecks() {
    func say(_ s: String) { print("[browser] \(s)") }
    func shot(_ w: NSWindow, _ name: String) {
        guard let dir = env["GV_SELFTEST_DIR"], let v = w.contentView,
              let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + name))
    }
    let url = browser.currentURL
    say("url=\(url) title=\(browser.pageTitle)")
    say("star initially on=\(browser.store.contains(url))")
    browser.bookmarkButton.performClick(nil)
    say("after click 1: in db=\(browser.store.contains(url)), query variant matches=\(browser.store.contains(url + "?a=1#x")), rows=\(browser.store.all().count)")
    shot(browser.window, "browser.png")
    browser.showSettings()
    browser.homeField?.stringValue = "https://example.com/" + String(repeating: "long-path/", count: 20)
    browser.settings?.contentView?.layoutSubtreeIfNeeded()
    if let w = browser.settings { shot(w, "settings.png"); say("settings window=\(w.frame.size) field=\(browser.homeField!.frame) label=\(browser.settings!.contentView!.subviews.map { ($0 as? NSTextField)?.stringValue ?? "?" }) frames=\(browser.settings!.contentView!.subviews.map { $0.frame })") }
    browser.settings?.close()
    browser.bookmarksButton.performClick(nil)
    shot(browser.bookmarksWindow.window, "bookmarks.png")
    browser.bookmarkButton.performClick(nil)
    say("after click 2: in db=\(browser.store.contains(url)), rows=\(browser.store.all().count), table rows=\(browser.bookmarksWindow.window.isVisible ? "visible" : "hidden")")
    browser.store.add(url: url, title: browser.pageTitle)
    browser.bookmarksWindow.reload()
    browser.bookmarksWindow.remove(NSButton())  // no row for a detached button: must be a no-op
    say("remove via bookmarks window no-op rows=\(browser.store.all().count)")
    exit(0)
}

GeckoRuntime.onReady = {
    browser = Browser()
    buildMenu(browser)
    browser.start()
    if env["GV_LOG_EVENTS"] != nil {
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { e in
            print("[browser] keyDown \(e.charactersIgnoringModifiers ?? "?") flags=\(e.modifierFlags.rawValue)")
            return e
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in print("[browser] willTerminate") }
    }
    if env["GV_WATCH_FRAME"] != nil {
        var last = ""
        Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            let b = browser!
            let line = "window=\(b.window.frame.size) fitting=\(b.window.contentView!.fittingSize) gecko=\(b.geckoView.frame.size) child=\(b.geckoView.subviews.first?.frame.size ?? .zero) url=\(b.urlField.frame.size) urlIntrinsic=\(b.urlField.intrinsicContentSize) status=\(b.status.frame.size) minSize=\(b.window.minSize) contentMin=\(b.window.contentMinSize)"
            if line != last { print("[browser] frame \(line)"); last = line }
        }
    }
    if env["GV_SELFTEST"] != nil {
        DispatchQueue.main.asyncAfter(deadline: .now() + (Double(env["GV_SELFTEST_AFTER"] ?? "") ?? 8)) { selfTest() }
    }
    for (n, spec) in (env["GV_CLICK_AT"] ?? "").split(separator: ";").enumerated() {  // "x,y@seconds;x,y@seconds"
        let parts = spec.split(separator: "@")
        let at = parts[0].split(separator: ",").compactMap { Double($0) }
        guard at.count == 2 else { continue }
        DispatchQueue.main.asyncAfter(deadline: .now() + (parts.count > 1 ? Double(parts[1]) ?? 6 : 6)) {
            browser.session.click(atX: at[0], y: at[1])
            print("[browser] click #\(n + 1) at \(at[0]),\(at[1])")
        }
    }
    if let snapshot = env["GV_SNAPSHOT"] {
        DispatchQueue.main.asyncAfter(deadline: .now() + (Double(env["GV_SNAPSHOT_AFTER"] ?? "") ?? 10)) {
            let ok = browser.session.saveSnapshot(to: URL(fileURLWithPath: snapshot))
            print("[browser] snapshot \(ok ? "saved" : "FAILED"): \(snapshot)")
            exit(ok ? 0 : 1)
        }
    }
}

GeckoRuntime.main(argc: CommandLine.argc, argv: CommandLine.unsafeArgv)
