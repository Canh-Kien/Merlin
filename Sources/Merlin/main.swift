import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let watcher = SelectionWatcher()
    private let askBox = AskBox()
    private let dock = AgentDock()
    private let hotkeys = Hotkeys()
    private var statusMenu: StatusMenu!
    private var trustTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        ThemeStore.shared.applyMode()
        installEditMenu()
        SelectionReader.configure()

        statusMenu = StatusMenu()
        statusMenu.onPauseChanged = { [weak self] paused in
            if paused { self?.askBox.hide() }
        }
        statusMenu.agentCount = { [weak self] in self?.dock.count ?? 0 }
        statusMenu.onToggleDock = { [weak self] in self?.dock.toggleDock() }
        statusMenu.dockIsVisible = { [weak self] in self?.dock.dockIsVisible ?? false }
        statusMenu.onHistory = { notebook in LibraryWindow.shared.show(notebook: notebook) }
        statusMenu.onScreenshots = { LibraryWindow.shared.show(mode: .screenshots) }
        statusMenu.onBin = { LibraryWindow.shared.show(mode: .bin) }
        // The Library's settings are a page inside the Library window; the sector editor is its Sectors section.
        LibraryHooks.openSettings = { LibraryWindow.shared.showSettings() }
        LibraryHooks.openSectorEditor = { LibraryWindow.shared.showSettings(section: .sectors) }
        LibrarySettingsHooks.openSectorEditor = { LibraryWindow.shared.showSettings(section: .sectors) }
        Library.shared.applyRetention() // Bin auto-empty and screenshot retention, at launch and not only when the window opens
        LibraryWindow.shared.onNewChat = { [weak self] in self?.chatShortcut() }
        LibraryWindow.shared.onAsk = { [weak self] text, prompt in self?.dock.openChat(about: text, asking: prompt) }
        LibraryWindow.shared.onAskImage = { [weak self] jpeg, app in self?.dock.openChat(aboutImage: jpeg, appName: app) }
        ScreenshotInbox.shared.start() // every screenshot you take is kept in the dashboard
        statusMenu.onSnip = { [weak self] in self?.startSnip() }
        statusMenu.onChat = { [weak self] in self?.chatShortcut() }
        hotkeys.onSnip = { [weak self] in self?.startSnip() }
        hotkeys.onChat = { [weak self] in self?.chatShortcut() }
        hotkeys.onHistory = { LibraryWindow.shared.toggle() }
        hotkeys.onSystemShot = { ScreenshotInbox.shared.noteCaptureKey() }
        hotkeys.onEdgePanel = { [dock] in dock.toggleDock() }
        hotkeys.onDoubleShift = { [dock] in dock.attachScreenshotToOpenChat() }

        watcher.onSelection = { [weak self] selection, start, end in
            self?.askBox.show(selection, from: start, to: end)
        }
        // Repair A2-1: this fires on ANY key, click or scroll (the Tab of Tab + Q too), so it never clears a pending follow-up.
        watcher.onDismissSignal = { [weak self] signal in self?.askBox.dismiss(signal) }
        askBox.onAsk = { [weak self] selection, question, anchor in
            guard let chat = self?.dock.open(selection, iconFrame: anchor) else { return false }
            if !question.isEmpty { chat.ask(question, display: question) }
            return true
        }

        dock.onHighlight = { [weak self] chat, part, start, end in
            var words = Selection(text: part, appName: AppName.shown, context: ContextBox(resolved: nil), pid: 0, mouse: end)
            words.boxes = chat.highlightBoxes
            self?.askBox.show(words, from: start, to: end, in: chat) { [weak chat] question in chat?.ask(about: part, question) ?? true }
        }
        dock.onPutAway = { [weak self] chat in if self?.askBox.chat === chat { self?.askBox.hide() } }
        dock.isAskedAbout = { [weak self] chat in self?.askBox.chat === chat }

        dock.start() // the chat dock waits on the right screen edge

        if MerlinUITest.isOn() {
            // A UI-test copy: no global hotkeys, no selection watcher (they would fire beside the real Merlin).
        } else if AXIsProcessTrusted() {
            watcher.start()
            hotkeys.start()
        } else {
            requestTrust()
        }
        if Settings.shared.screenContext != .off, !ScreenCapture.hasPermission {
            ScreenCapture.requestPermission()
        }
    }

    /// Shows the system's own permission prompt, then waits until the user grants it.
    private func requestTrust() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        statusMenu.refresh()
        trustTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] timer in
            guard AXIsProcessTrusted() else { return }
            timer.invalidate()
            self?.watcher.start()
            self?.hotkeys.start()
            self?.statusMenu.refresh()
        }
    }

    /// Option+Shift+Tab: a chat at the mouse, with whatever's highlighted (or nothing), any time.
    /// Pressing it again while you're typing in that chat puts it away.
    private func chatShortcut() {
        askBox.hide()
        let mouse = NSEvent.mouseLocation
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        // Read any highlighted text first (Accessibility only, never a synthetic ⌘C), then open.
        SelectionReader.read(app: app, mouse: mouse, allowCopy: false) { [weak self] found in
            self?.dock.chatShortcut {
                found ?? Selection(text: "", appName: app.localizedName ?? "your screen",
                                   context: ContextBox(resolved: nil), pid: app.processIdentifier,
                                   mouse: mouse, bundleID: app.bundleIdentifier)
            }
        }
    }

    /// Tab+\ (or the menu item): box an area you can't highlight and ask about it.
    private func startSnip() {
        guard !Settings.shared.paused, !Snipper.isActive else { return }
        askBox.hide()
        guard canCapture() else { return }
        let app = NSWorkspace.shared.frontmostApplication
        dock.prepareForSnip() // open chats step aside for a moment so they aren't in the picture
        Snipper.run(finished: { [weak self] in self?.dock.finishSnip() }) { [weak self] jpeg, png, mouse in
            self?.askAboutSnip(jpeg: jpeg, png: png, mouse: mouse, app: app)
        }
    }

    /// Screen Recording is allowed; if not, asks for it and says why.
    private func canCapture() -> Bool {
        guard ScreenCapture.hasPermission else {
            let mouse = NSEvent.mouseLocation
            ScreenCapture.requestPermission()
            Toast.show("Snipping needs Screen Recording permission. Turn \(AppName.inSystemSettings) on in System Settings → Privacy & Security → Screen Recording.",
                       near: NSRect(x: mouse.x, y: mouse.y - 10, width: 1, height: 1))
            return false
        }
        return true
    }

    /// A snip is taken: keep it, then open a chat about it.
    private func askAboutSnip(jpeg: Data, png: Data, mouse: NSPoint, app: NSRunningApplication?) {
        ScreenshotInbox.shared.addSnip(png: png, app: app)
        dock.openSnip(jpeg: jpeg, mouse: mouse, app: app)
    }

    /// Menu-less apps don't get ⌘C/⌘V/⌘A in text fields without an Edit menu.
    private func installEditMenu() {
        let main = NSMenu()
        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        if MerlinUITest.isOn() { main.addItem(testMenuItem()) }
        NSApp.mainMenu = main
    }

    /// A UI-test copy only (`MERLIN_UI_TEST=1`): a "Test" menu that opens each window through its existing entry point,
    /// since that copy has no global hotkeys and its dock panels are not in the accessibility window list.
    private func testMenuItem() -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "Test")
        for (title, action) in MerlinUITest.menuTitles.map({ ($0, #selector(testMenuAction(_:))) }) {
            let i = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            i.target = self
        }
        item.submenu = menu
        return item
    }

    @objc private func testMenuAction(_ sender: NSMenuItem) {
        switch sender.title {
        case "Open Library": LibraryWindow.shared.show()
        case "Open Ask": chatShortcut()
        case "Open Settings": LibraryWindow.shared.showSettings()
        default: break
        }
    }
}

Migration.runIfNeeded() // first of all: copies the old Margin settings and data folder, once. Skips every test/shot flag.
// The MCP server is gone. A client still set up to start it gets an error, not a second copy of the app.
if CommandLine.arguments.contains("--mcp") { FileHandle.standardError.write(Data("Merlin has no MCP server any more.\n".utf8)); exit(1) }
MerlinFonts.register()
let arguments = CommandLine.arguments

/// The word right after the flag at `arguments[i]`, if there is one.
func argument(after i: Int) -> String? { arguments.indices.contains(i + 1) ? arguments[i + 1] : nil }
if arguments.contains("--selftest") { SelfTest.claudeRoundTrip() }
// --filmshots <script file> <dir>: every scene of a video script as pictures. Nothing on screen, no model call.
if let i = arguments.firstIndex(of: "--filmshots"), i + 2 < arguments.count { MainActor.assumeIsolated { FilmShots.run(script: arguments[i + 1], to: arguments[i + 2]) } }
if let i = arguments.firstIndex(of: "--livecheck"), i + 1 < arguments.count { MainActor.assumeIsolated { LiveCheck.run(directory: arguments[i + 1]) } }
if let i = arguments.firstIndex(of: "--settingsshots"), arguments.indices.contains(i + 1) { MainActor.assumeIsolated { LibrarySettingsView.renderShots(to: URL(fileURLWithPath: arguments[i + 1])); LibrarySettingsView.renderShortcutShots(to: URL(fileURLWithPath: arguments[i + 1])) }; exit(0) }
if let i = arguments.firstIndex(of: "--unittest-part"), let part = argument(after: i) { FeatureTests.runPart(part) }
if arguments.contains("--unittest") { SelfTest.unitTests() }
if let i = arguments.firstIndex(of: "--orbtest") { OrbTests.golden(path: argument(after: i) ?? "third_party/thinking-orbs/orbs-golden.json") }
if arguments.contains("--capturetest") { SelfTest.captureTest() }
// `--loadcheck <dir>`: loads a COPY of a Library folder and prints what was read against what is on disk. Never point it at the real folder.
if let i = arguments.firstIndex(of: "--loadcheck"), let dir = argument(after: i) {
    let url = URL(fileURLWithPath: dir)
    func files(_ sub: String) -> Int { ((try? FileManager.default.contentsOfDirectory(atPath: url.appendingPathComponent(sub).path)) ?? []).filter { $0.hasSuffix(".json") }.count }
    let before = (files("chats"), files("notes"), files("screenshots"), files("bin"))
    let lib = Library(directory: url)
    print("on disk before: chats=\(before.0) notes=\(before.1) screenshots=\(before.2) bin=\(before.3)")
    print("loaded:         chats=\(lib.chats.count) notes=\(lib.notes.count) screenshots=\(lib.screenshots.count) bin=\(lib.binned.count)")
    lib.flush()
    print("on disk after:  chats=\(files("chats")) notes=\(files("notes")) screenshots=\(files("screenshots")) bin=\(files("bin"))")
    exit(0)
}
if arguments.contains("--namingtest") { FeatureTests.liveNamingTest() }
if arguments.contains("--historytest") { FeatureTests.liveHistoryTest() }
if arguments.contains("--bintest") { FeatureTests.liveBinTest() }
if arguments.contains("--screenshottest") { FeatureTests.liveScreenshotTest() }
if arguments.contains("--libtest") { FeatureTests.liveLibraryTest() }
if arguments.contains("--tokenbench") { FeatureTests.tokenBench() }
if let i = arguments.firstIndex(of: "--uishots"), i + 1 < arguments.count { MainActor.assumeIsolated { UIShots.run(directory: arguments[i + 1]) } }
if let i = arguments.firstIndex(of: "--chromeshots"), i + 1 < arguments.count { MainActor.assumeIsolated { ChromeShots.run(directory: arguments[i + 1]) } }
if let i = arguments.firstIndex(of: "--orbshots"), i + 1 < arguments.count { MainActor.assumeIsolated { ThinkingOrb.renderShots(to: URL(fileURLWithPath: arguments[i + 1], isDirectory: true)) } }
// --diagramshots <pictures.json> <dir>: SVGs as the chat draws them. Nothing on screen, no model call.
if let i = arguments.firstIndex(of: "--diagramlist"), i + 1 < arguments.count { MainActor.assumeIsolated { DiagramTests.list(to: arguments[i + 1], cases: i + 2 < arguments.count ? arguments[i + 2] : nil); exit(0) } }
if let i = arguments.firstIndex(of: "--diagramshots"), i + 2 < arguments.count { MainActor.assumeIsolated { DiagramTests.render(arguments[i + 1], to: arguments[i + 2]); exit(0) } }
if arguments.contains("--mathmix") { for (i, m) in MathSheet.mixes(20000).enumerated() { FileHandle.standardError.write(Data("\(i) \(m)\n".utf8)); _ = MathRender.render(m, size: 15, display: i % 2 == 0, dark: true) }; print("mixes ok"); for seed in 1...8 { print("patterns", MathDepth.undercounted(patterns: 20000, seed: UInt64(seed))) }; exit(0) }
// --mathshots <dir>: every maths and science sign as the chat draws it. Nothing on screen, no model call.
if let i = arguments.firstIndex(of: "--mathshots"), i + 1 < arguments.count { MainActor.assumeIsolated { MathSheet.render(to: URL(fileURLWithPath: arguments[i + 1], isDirectory: true)); exit(0) } }
// --signtest: only the checks of SignTests, a few seconds.
if arguments.contains("--signtest") { var bad = 0; FeatureTests.signChecks { print($1 ? "ok   " : "FAIL ", $0); if !$1 { bad += 1 } }; exit(bad == 0 ? 0 : 1) }
// --mathlines <file> [dir]: how each line of a file (LaTeX) is read: drawn, or shown as which words; and a picture of them. Nothing on screen, no model call.
if let i = arguments.firstIndex(of: "--mathlines"), i + 1 < arguments.count { MainActor.assumeIsolated { MathSheet.lines(of: arguments[i + 1], to: i + 2 < arguments.count ? URL(fileURLWithPath: arguments[i + 2], isDirectory: true) : nil); exit(0) } }
if let i = arguments.firstIndex(of: "--glyphshots"), i + 1 < arguments.count { MainActor.assumeIsolated { GlyphGallery.renderShots(to: URL(fileURLWithPath: arguments[i + 1], isDirectory: true)); exit(0) } }
if let i = arguments.firstIndex(of: "--sectorshots"), i + 1 < arguments.count { MainActor.assumeIsolated { SectorEditorView.renderShots(to: URL(fileURLWithPath: arguments[i + 1], isDirectory: true)); exit(0) } }
if let i = arguments.firstIndex(of: "--libdemo") {
    let dir = (argument(after: i) ?? NSTemporaryDirectory())
    MainActor.assumeIsolated { FeatureTests.libraryDemo(directory: dir) }
}
if let i = arguments.firstIndex(of: "--sidebartest") {
    SelfTest.sidebarTest(outputDirectory: argument(after: i))
}
if arguments.contains("--parttest") { SelfTest.partTest() }
if let i = arguments.firstIndex(of: "--glowtest") {
    SelfTest.glowTest(outputDirectory: argument(after: i))
}
if arguments.contains("--permtest") {
    // What macOS currently lets this copy of Merlin do (run via `open`, so it's checked as Merlin itself).
    print("accessibility: \(AXIsProcessTrusted())")
    print("screen recording: \(ScreenCapture.hasPermission)")
    exit(0)
}
if let i = arguments.firstIndex(of: "--summarydemo") {
    Demo.summaries(outputDirectory: (argument(after: i) ?? NSTemporaryDirectory()))
}
if let i = arguments.firstIndex(of: "--render-icon"), arguments.indices.contains(i + 1) {
    Beings.renderIconset(to: arguments[i + 1])
}
if let i = arguments.firstIndex(of: "--demo") {
    Demo.run(outputDirectory: (argument(after: i) ?? NSTemporaryDirectory()))
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(MerlinUITest.isOn() ? .regular : .accessory)
app.run()
