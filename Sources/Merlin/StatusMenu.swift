import AppKit
import ServiceManagement

/// The menu-bar item: pause, model, launch at login, permissions, quit.
final class StatusMenu: NSObject, NSMenuDelegate {
    var onPauseChanged: ((Bool) -> Void)?
    var agentCount: () -> Int = { 0 }
    var onSnip: (() -> Void)?
    var onChat: (() -> Void)?
    var onToggleSidebar: (() -> Void)?
    var sidebarIsOpen: () -> Bool = { true }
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
        // The spark normally; a warning bubble while permission is missing.
        let image = trusted
            ? ClaudeMark.menuBarImage()
            : NSImage(systemSymbolName: "exclamationmark.bubble", accessibilityDescription: "Merlin")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.appearsDisabled = settings.paused
        item.button?.toolTip = trusted ? (settings.paused ? "Merlin (paused)" : "Merlin") : "Merlin needs Accessibility permission"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let trusted = AXIsProcessTrusted()

        let status = !trusted ? "Needs Accessibility permission"
            : settings.paused ? "Paused" : "Active: select text anywhere"
        let statusItem = NSMenuItem(title: status, action: nil, keyEquivalent: "")
        statusItem.isEnabled = false
        menu.addItem(statusItem)
        let agents = NSMenuItem(title: "Chats: \(agentCount()) of \(settings.maxAgents)", action: nil, keyEquivalent: "")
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
        menu.addItem(action(sidebarIsOpen() ? "Fold Chat Sidebar" : "Unfold Chat Sidebar", #selector(toggleSidebarFromMenu)))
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

        menu.addItem(action(settings.paused ? "Resume Merlin" : "Pause Merlin", #selector(togglePause)))

        let web = action("Web Search", #selector(toggleWebSearch))
        web.state = settings.webSearch ? .on : .off
        menu.addItem(web)

        let stay = action("Chats Stay Open Until I Close Them", #selector(toggleChatsStayOpen))
        stay.state = settings.chatsStayOpen ? .on : .off
        menu.addItem(stay)

        let shots = action("Save My Screenshots to the Dashboard", #selector(toggleSaveScreenshots))
        shots.state = settings.saveScreenshots ? .on : .off
        menu.addItem(shots)

        let modelItem = NSMenuItem(title: "Model", action: nil, keyEquivalent: "")
        let modelMenu = NSMenu()
        for choice in ModelChoice.allCases {
            let mi = action(choice.title, #selector(pickModel(_:)))
            mi.representedObject = choice.rawValue
            mi.state = choice == settings.model ? .on : .off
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
        menu.addItem(action("How to Use Merlin", #selector(showHelp)))
        menu.addItem(action("Quit Merlin", #selector(quit), key: "q"))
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

    @objc private func toggleSidebarFromMenu() { onToggleSidebar?() }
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
        alert("How to use Merlin", Self.helpText(KeybindStore.shared.current))
    }

    /// The "How to Use Merlin" text. The shortcuts named in it are the saved ones, not the defaults.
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

        Long passage? Tap "Summarize", then pick "Overall meaning" (the main point and what supports it) or \
        "Keywords & concepts" (the key terms, each explained in a line).

        Want to ask without selecting anything? For a chat right at your mouse, \(press(.chat)) \
        (anything you've selected comes along). Use it again to put the chat away.

        Can't select it (a scanned PDF, an image, a diagram)? \(snipFirst), then drag \
        a box around it. Press Space to pick a whole window, or Esc to cancel.

        Your chats rest in the small black sidebar at the top-right of your screen, up to 10 at once. Each \
        row has a circle that shows when the chat works and a check when the answer is ready. \
        Click a row to open that chat; click it again to put it back. Hover a row and click × to \
        close it (it stays in your History). To fold the sidebar to a strip of dots, \(press(.edgePanel)) \
        (or use the sidebar's button, or this menu).

        Drag the top of a chat to put it anywhere on your screen; it stays there. Chats stay open, \
        as many as you like at once, until you close them: clicking elsewhere doesn't touch them. Esc, \
        or the Minimize button puts a chat back in the sidebar, never closes it. The × on the \
        chat or on its sidebar row closes it, and a saved chat stays in History.

        Delete something in the dashboard (the trash button on any row, the Delete key, or the buttons on a \
        page) and it moves to the Bin instead of vanishing. The Bin is in the dashboard's sidebar and in this \
        menu: restore anything, or delete it for good. Things wait there 30 days.

        Every screenshot you take (Cmd-Shift-3, 4 or 5, or a Merlin snip) is saved on its own to \
        Screenshots in the History window (\(library)), labeled by what's in it. \(library) opens \
        over your work without switching you away from it.

        Your chats are saved on this Mac, filed into sectors (Math, Language…) and named when you close them (never one you renamed yourself): see \
        "Chat History…" and "Notes…" in this menu. Tap the star at the top right of a chat to keep the newest \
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
