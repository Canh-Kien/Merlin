import AppKit
import ServiceManagement

/// The menu-bar item: pause, model, launch at login, permissions, quit.
final class StatusMenu: NSObject, NSMenuDelegate {
    var onPauseChanged: ((Bool) -> Void)?
    var agentCount: () -> Int = { 0 }
    var onSnip: (() -> Void)?
    var onChat: (() -> Void)?
    var onToggleDock: (() -> Void)?
    var dockIsVisible: () -> Bool = { false }
    var onHistory: ((_ notebook: Bool) -> Void)?
    var onScreenshots: (() -> Void)?
    var onBin: (() -> Void)?

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let settings = Settings.shared

    override init() {
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        refresh()
    }

    func refresh() {
        let trusted = AXIsProcessTrusted()
        // The mark normally; a warning bubble while permission is missing.
        let image = trusted
            ? Beings.menuBarImage()
            : NSImage(systemSymbolName: "exclamationmark.bubble", accessibilityDescription: AppName.shown)
        image?.isTemplate = true
        item.button?.image = image
        item.button?.appearsDisabled = settings.paused
        item.button?.toolTip = trusted ? (settings.paused ? "\(AppName.shown) (paused)" : AppName.shown) : "\(AppName.shown) needs Accessibility permission"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let trusted = AXIsProcessTrusted()

        let status = !trusted ? "Needs Accessibility permission"
            : settings.paused ? "Paused" : "Active: select text anywhere"
        let statusItem = NSMenuItem(title: status, action: nil, keyEquivalent: "")
        statusItem.isEnabled = false
        menu.addItem(statusItem)
        let agents = NSMenuItem(title: "Chats: \(agentCount())", action: nil, keyEquivalent: "")
        agents.isEnabled = false
        menu.addItem(agents)

        if !trusted {
            menu.addItem(action("Grant Accessibility Permission…", #selector(openAccessibilitySettings)))
        }
        if settings.screenContext != .off, !ScreenCapture.hasPermission {
            menu.addItem(action("Grant Screen Recording Permission…", #selector(openScreenRecordingSettings)))
        }
        menu.addItem(.separator())

        let binds = KeybindStore.shared.current // what the menu shows follows Settings → Shortcuts (the shortcut itself lives in Hotkeys)
        let chat = action("New Chat", #selector(chatFromMenu))
        Self.showShortcut(binds.chord(.chat), on: chat)
        menu.addItem(chat)
        let chats = action(dockIsVisible() ? "Hide Chats" : "Show Chats", #selector(toggleDockFromMenu))
        Self.showShortcut(binds.chord(.edgePanel), on: chats)
        menu.addItem(chats)
        let history = action("Chat History…", #selector(historyFromMenu))
        Self.showShortcut(binds.chord(.history), on: history)
        menu.addItem(history)
        menu.addItem(action("Notes…", #selector(notebookFromMenu)))
        menu.addItem(action("Screenshots…", #selector(screenshotsFromMenu)))
        let binned = Library.shared.binned.count
        menu.addItem(action(binned > 0 ? "Bin (\(binned))…" : "Bin…", #selector(binFromMenu)))
        if settings.saveScreenshots, let problem = ScreenshotInbox.shared.folderProblem {
            let warn = NSMenuItem(title: problem, action: nil, keyEquivalent: "")
            warn.isEnabled = false
            warn.indentationLevel = 1
            menu.addItem(warn)
        }

        let snip = action(Self.snipTitle(binds), #selector(snipFromMenu))
        snip.isEnabled = trusted && !settings.paused
        menu.addItem(snip)

        menu.addItem(.separator())

        menu.addItem(action(settings.paused ? "Resume \(AppName.shown)" : "Pause \(AppName.shown)", #selector(togglePause)))

        let web = action("Web Search", #selector(toggleWebSearch))
        web.state = settings.webSearch ? .on : .off
        menu.addItem(web)

        let stay = action("Chats Stay Open Until I Close Them", #selector(toggleChatsStayOpen))
        stay.state = settings.chatsStayOpen ? .on : .off
        menu.addItem(stay)

        let shots = action("Save My Screenshots to the Library", #selector(toggleSaveScreenshots))
        shots.state = settings.saveScreenshots ? .on : .off
        menu.addItem(shots)

        let modelItem = NSMenuItem(title: "Model", action: nil, keyEquivalent: "")
        let modelMenu = NSMenu()
        for choice in ModelChoice.inOrder {
            let mi = action(choice.title, #selector(pickModel(_:)))
            mi.representedObject = choice.rawValue
            mi.state = choice == settings.model ? .on : .off
            modelMenu.addItem(mi)
        }
        modelMenu.addItem(.separator())
        for effort in ChatEffort.allCases {
            let mi = action("\(effort.title) effort", #selector(pickEffort(_:)))
            mi.representedObject = effort.rawValue
            mi.state = effort == settings.chatEffort ? .on : .off
            modelMenu.addItem(mi)
        }
        modelItem.submenu = modelMenu
        menu.addItem(modelItem)

        let screenItem = NSMenuItem(title: "Screen Context", action: nil, keyEquivalent: "")
        let screenMenu = NSMenu()
        for mode in ScreenContext.allCases {
            let mi = action(mode.title, #selector(pickScreenContext(_:)))
            mi.representedObject = mode.rawValue
            mi.state = mode == settings.screenContext ? .on : .off
            screenMenu.addItem(mi)
        }
        screenItem.submenu = screenMenu
        menu.addItem(screenItem)

        let login = action("Launch at Login", #selector(toggleLaunchAtLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())
        menu.addItem(action("Token Savings…", #selector(showSavings)))
        menu.addItem(action("How to Use \(AppName.shown)", #selector(showHelp)))
        menu.addItem(action("Quit \(AppName.shown)", #selector(quit), key: "q"))
    }

    /// Puts `chord` on a menu item as its key equivalent (display only: the real shortcut is caught by Hotkeys). A chord a menu
    /// can't show (hold-Tab) leaves the item bare.
    static func showShortcut(_ chord: Chord, on item: NSMenuItem) {
        guard let equivalent = chord.menuEquivalent else { item.keyEquivalent = ""; item.keyEquivalentModifierMask = []; return }
        item.keyEquivalent = equivalent.key
        item.keyEquivalentModifierMask = equivalent.mask
    }

    static func snipTitle(_ binds: Keybinds) -> String { "Snip & Ask…   (\(binds.chord(.snip).spoken))" }

    private func action(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        mi.target = self
        return mi
    }

    @objc private func togglePause() {
        settings.paused.toggle()
        refresh()
        onPauseChanged?(settings.paused)
    }

    @objc private func toggleDockFromMenu() { onToggleDock?() }
    @objc private func historyFromMenu() { DispatchQueue.main.async { [weak self] in self?.onHistory?(false) } }
    @objc private func notebookFromMenu() { DispatchQueue.main.async { [weak self] in self?.onHistory?(true) } }
    @objc private func screenshotsFromMenu() { DispatchQueue.main.async { [weak self] in self?.onScreenshots?() } }
    @objc private func binFromMenu() { DispatchQueue.main.async { [weak self] in self?.onBin?() } }

    @objc private func chatFromMenu() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.onChat?() }
    }

    @objc private func snipFromMenu() {
        // Let the menu finish closing before the region picker takes over the screen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.onSnip?() }
    }

    @objc private func toggleWebSearch() {
        settings.webSearch.toggle()
    }

    @objc private func toggleChatsStayOpen() {
        settings.chatsStayOpen.toggle()
    }

    @objc private func toggleSaveScreenshots() {
        settings.saveScreenshots.toggle()
        // Turning it back on: pick up from now (screenshots taken while it was off aren't brought in).
        if settings.saveScreenshots { settings.lastScreenshotScan = Date() }
    }

    @objc private func showSavings() {
        alert("Token savings", UsageLog.report(UsageLog.load()))
    }

    @objc private func pickScreenContext(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = ScreenContext(rawValue: raw) else { return }
        settings.screenContext = mode
        if mode != .off, !ScreenCapture.hasPermission { ScreenCapture.requestPermission() }
    }

    @objc private func openScreenRecordingSettings() {
        ScreenCapture.requestPermission()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func pickModel(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let choice = ModelChoice(rawValue: raw) else { return }
        settings.model = choice
    }

    @objc private func pickEffort(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let effort = ChatEffort(rawValue: raw) else { return }
        settings.chatEffort = effort
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            alert("Couldn't change Launch at Login", error.localizedDescription)
        }
    }

    @objc func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func showHelp() {
        alert("How to use \(AppName.shown)", Self.helpText(KeybindStore.shared.current))
    }

    /// The "How to Use \(AppName.shown)" text. The shortcuts named in it are the saved ones, not the defaults.
    static func helpText(_ binds: Keybinds) -> String {
        /// "press ⌥Tab", or "hold Tab, press Space" for a hold-Tab chord.
        func press(_ command: ShortcutCommand) -> String {
            let chord = binds.chord(command)
            return chord.holdTab ? chord.spoken : "press " + chord.spoken
        }
        let snip = press(.snip), snipFirst = snip.prefix(1).uppercased() + snip.dropFirst()
        let library = binds.chord(.history).spoken
        return """
        1. Select text in any app, by dragging or double-clicking.
        2. Click the ask box that appears above your words.
        3. Type what's confusing and press Return. Press Return on an empty box to open the chat.

        Highlight words inside an answer to ask about that part. The question goes to the same chat. If the ask \
        box is too much, Settings → General → New chats can show a small logo instead; click it to open the box.

        Want to ask without selecting anything? For a chat right at your mouse, \(press(.chat)) \
        (anything you've selected comes along). Use it again to put the chat away.

        Can't select it (a scanned PDF, an image, a diagram)? \(snipFirst), then drag \
        a box around it. Press Space to pick a whole window, or Esc to cancel.

        Your chats rest at the right edge of the screen, behind a thin handle at the middle of its height. Rest \
        the mouse there and they slide in, newest first, with your saved chats below; move away and they hide. \
        The handle turns yellow when a chat you put away has a new answer. Click a row to open that chat; click it \
        again to put it back. Hover a row and click × to close it (it stays in your Library). To show or hide \
        them without the mouse, \(press(.edgePanel)) (or use this menu).

        The button with two arrows at the top of a chat has its four sizes. The plus button adds a file, a \
        screenshot or something from your Library, and turns Learn mode on.

        The grid button beside it has the study tools: Research, Practice, Simplify, Mark my work and \
        Explainer video. Pick one, \
        then type a topic, add a photo, or press Return to use what you highlighted. It stays on until you turn it off.

        Drag the top of a chat to put it anywhere on your screen; it stays there. Chats stay open, \
        as many as you like at once, until you close them: clicking elsewhere doesn't touch them. Esc, \
        or the box button at the top puts a chat back at the edge, never closes it. The × on the \
        chat or on its row closes it, and a saved chat stays in the Library.

        Delete something in the Library (the trash button on any row, the Delete key, or the buttons on a \
        page) and it moves to the Bin instead of vanishing. The Bin is in the Library's sidebar and in this \
        menu: restore anything, or delete it for good. Things wait there 30 days.

        Every screenshot you take (Cmd-Shift-3, 4 or 5, or a \(AppName.shown) snip) is saved on its own to \
        Screenshots in the Library (\(library)), labeled by what's in it. \(library) opens \
        over your work without switching you away from it.

        Your chats are saved on this Mac, filed into sectors (Math, Language…) and named when you close them (never one you renamed yourself): see \
        "Chat History…" and "Notes…" in this menu. Tap the bookmark at the top of a chat to keep the newest \
        answer in your library.

        "Token Savings…" shows what was saved by leaving out the screenshot and web search when a question doesn't need them.

        Your selected text and screenshot are only sent to Claude after you use the ask box and ask.
        """
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private func alert(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}
