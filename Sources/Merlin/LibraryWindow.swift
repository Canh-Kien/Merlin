import AppKit
import SwiftUI

/// How the app opens the sector editor and the settings. Until it sets these, the Library opens its own settings page.
enum LibraryHooks {
    static var openSectorEditor: (() -> Void)?
    static var openSettings: (() -> Void)?
}

/// The dashboard's window. It floats over whatever you're doing and opens on the Space you're on, WITHOUT switching you to
/// Merlin: the app you were using stays the active one (like the chats), so ⌘⇧L never pulls you out of your work.
final class LibraryPanel: NSPanel, NSWindowDelegate {
    /// The smallest the window may be made (its content fits from here up; each page scrolls).
    static let floor = NSSize(width: 920, height: 520)
    /// The size it opens at: the settings fill it, and the Library shows three cards in a row.
    static let usual = NSSize(width: 960, height: 620)

    /// A window saved at the old, larger size: `usual`, around the same middle. One that is smaller already stays.
    static func tightened(_ frame: NSRect) -> NSRect {
        let w = min(frame.width, usual.width), h = min(frame.height, usual.height)
        return NSRect(x: (frame.midX - w / 2).rounded(), y: (frame.midY - h / 2).rounded(), width: w, height: h)
    }

    /// Where a window should sit so all of it is on `visible` (a screen's visible frame): no taller or wider than it (but never
    /// under `floor` unless the screen itself is smaller), and moved in so no edge hangs off. A frame that already fits is unchanged.
    /// (A window that grew past the screen before this was fixed had that size saved; this brings it back on the next open.)
    static func fitted(_ frame: NSRect, in visible: NSRect, floor: NSSize = LibraryPanel.floor) -> NSRect {
        let w = min(max(frame.width, min(floor.width, visible.width)), visible.width)
        let h = min(max(frame.height, min(floor.height, visible.height)), visible.height)
        let top = min(max(frame.maxY, visible.minY + h), visible.maxY) // keep the top edge where it was when it can
        let x = min(max(frame.minX, visible.minX), visible.maxX - w)
        return NSRect(x: x, y: top - h, width: w, height: h)
    }

    func windowWillClose(_ notification: Notification) { FilmPlayer.pause(in: self) }

    /// Your resizing stops at `floor` (the hosting view no longer sets the window's limits; see `LibraryWindow.makePanel`).
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        NSSize(width: max(frameSize.width, Self.floor.width), height: max(frameSize.height, Self.floor.height))
    }

    /// False for a demo or a test running while you work, so clicking the window can't pull your typing into it.
    var allowsKey = true
    override var canBecomeKey: Bool { allowsKey }
    /// Tests: behave as the key window (focus, text boxes) without taking the keyboard from the app you're using.
    var actsKey = false
    override var isKeyWindow: Bool { actsKey || super.isKeyWindow }
    /// Tests: stay exactly where put, even off every display (macOS would otherwise pull the window back onto one).
    var keepsFrame = false
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        keepsFrame ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }
    override var canBecomeMain: Bool { false }
}

/// "History, Notebook, Screenshots & Bin": every saved chat filed by sector, searchable, the notes you kept, every screenshot
/// you took, and what you deleted in the last 30 days.
final class LibraryWindow {
    static let shared = LibraryWindow()
    /// Opens a chat about something from the library (set by the app).
    var onAsk: ((_ selection: String, _ prompt: String) -> Void)?
    /// Opens a chat about a screenshot (its picture as a JPEG, and the app it came from).
    var onAskImage: ((_ jpeg: Data, _ appName: String) -> Void)?
    /// Starts a new, empty chat (the sidebar's New Chat button).
    var onNewChat: (() -> Void)?

    private var window: LibraryPanel?
    private let state = LibraryState()
    /// For a test running while you work: the window is invisible, passes your clicks through, and never takes the keyboard.
    var quiet = false

    /// ⌘⇧L: opens the Library, or puts it away if it's showing (its settings page too). Over the Bin it shows the Library again.
    func toggle() {
        if let window, window.isVisible, state.mode != .bin || state.page == .settings {
            MainActor.assumeIsolated { FilmPlayer.pause(in: window) }
            window.orderOut(nil)
        } else {
            show()
        }
    }

    var isVisible: Bool { window?.isVisible == true }
    var debugMode: LibraryState.Mode { state.mode }
    var debugWindow: NSWindow? { window }
    var debugState: LibraryState { state }
    func debugAllowKey(_ on: Bool) { window?.allowsKey = on }
    /// A demo or test on your screen: real clicks pass through it (a test sends its own clicks straight to the window).
    func debugClickThrough(_ on: Bool) { window?.ignoresMouseEvents = on }

    func show(notebook: Bool = false) { show(mode: notebook ? .notebook : .all) }

    func show(mode: LibraryState.Mode, takeKeyboard: Bool = true) {
        if mode == .all, !isVisible {
            // A plain "open the Library" lands where Settings say. (The menu's Notes, Screenshots and Bin go where they name.)
            // "Last used" is what the state already holds while the app runs; a fresh launch restores it from Settings.
            let s = Settings.shared
            if s.libraryDefaultView != .last || window == nil { state.apply(defaultView: s.libraryDefaultView, last: s.libraryLastView) }
        } else if mode == .all {
            state.mode = .all
        } else {
            state.goHome() // a clean list: no item page, search or sector left from before
            state.mode = mode
        }
        state.closeSettings() // asking for a part of the Library shows the Library, not its settings
        Library.shared.applyRetention() // what's outlived the Bin / screenshot settings goes now, before you look at it
        bringForward(takeKeyboard: takeKeyboard)
    }

    /// Opens the Library with this item's page showing (a saved chat in the dock on the screen edge).
    func show(item: ItemRef) {
        show(mode: .all)
        state.open(item)
    }

    /// The settings page, inside this window (in place of the Library, which waits underneath exactly as it was). Opens the
    /// window first if it's closed. The Library's own Settings button, ⌘, and "edit sectors" all come here.
    func showSettings(section: LibrarySettingsView.Section = .general) {
        Library.shared.applyRetention() // so Storage shows what's really left
        if !isVisible { state.closeSettings() } // left open when the window was closed: open it afresh, with fresh numbers
        state.openSettings(section: section)
        if !isVisible || window?.isKeyWindow != true { bringForward(takeKeyboard: true) }
    }

    /// The Library's window around `root`, set up exactly as the app uses it (tests build the same one, never shown).
    static func makePanel<Root: View>(_ root: Root, size: CGSize = LibraryPanel.usual) -> LibraryPanel {
        let host = NSHostingController(rootView: root)
        // The window's size is yours, never the content's. By default the hosting controller sizes the window to what the
        // SwiftUI content would ideally like: the settings page's Assistant asks for ~2,200 pt of height, so opening it grew
        // the window far past the bottom of the screen (taking the Library's orb, and the card it opens, out of sight), and the
        // window never shrank back. The content fits whatever size the window is (each page scrolls); minSize below is the floor.
        host.sizingOptions = []
        let w = LibraryPanel(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        w.contentViewController = host
        w.title = "\(AppName.shown) Library"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true // the dashboard draws its own top bar; the window's three buttons float over it
        w.appearance = NSAppearance(named: .darkAqua) // the card is dark in light mode too (menus and traffic lights follow)
        w.isOpaque = false
        w.backgroundColor = .clear // `libraryLook` draws the frosted card behind the content
        w.isMovableByWindowBackground = true
        w.setContentSize(size)
        w.minSize = LibraryPanel.floor
        w.delegate = w // keeps your resizing at or above `floor`
        w.isReleasedWhenClosed = false
        w.isFloatingPanel = true
        w.level = MerlinUITest.isOn() ? .normal : .floating // a UI-test copy: a normal window the computer-use tools list
        w.hidesOnDeactivate = false
        w.becomesKeyOnlyIfNeeded = false
        // Opens on the Space you're on (also over a full-screen app), and never switches you away.
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        return w
    }

    private func bringForward(takeKeyboard: Bool) {
        if window == nil {
            let w = Self.makePanel(ThemedRoot { LibraryShell(
                state: state,
                onAsk: { [weak self] s, p in self?.onAsk?(s, p) },
                onAskImage: { [weak self] data, app in self?.onAskImage?(data, app) },
                onNewChat: { [weak self] in self?.onNewChat?() }) })
            w.setFrameAutosaveName("MerlinDashboard")
            if !w.setFrameUsingName("MerlinDashboard") {
                w.center()
            } else if !UserDefaults.standard.bool(forKey: "libraryTightened") { // once: after that the size is yours again
                w.setFrame(LibraryPanel.tightened(w.frame), display: false)
            }
            UserDefaults.standard.set(true, forKey: "libraryTightened")
            window = w
        }
        // All of the window on the screen it opens on (a size saved while it was too tall comes back fitted, and is saved so).
        if let w = window, !w.keepsFrame, let visible = (w.screen ?? NSScreen.main)?.visibleFrame {
            let fitted = LibraryPanel.fitted(w.frame, in: visible)
            if fitted != w.frame { w.setFrame(fitted, display: false) }
        }
        // Comes to the front and takes focus. (A demo passes takeKeyboard: false so it never eats your typing.)
        window?.allowsKey = takeKeyboard && !quiet
        window?.ignoresMouseEvents = quiet
        window?.alphaValue = quiet ? 0 : 1 // (set before it's ordered in front, so a quiet test never shows)
        // Only ever called from a click or shortcut (status menu, ⌘⇧L, Settings), so taking focus is what you asked for.
        if takeKeyboard && !quiet { NSApp.activate(); window?.makeKeyAndOrderFront(nil); window?.orderFrontRegardless() } else { window?.orderFrontRegardless() }
    }
}

// MARK: - State

/// One thing in the dashboard: a chat, a note or a screenshot.
struct ItemRef: Hashable {
    var kind: BinItem.Kind
    var id: UUID
}

final class LibraryState: ObservableObject {
    enum Mode: Equatable { case all, notebook, screenshots, bin }

    /// "Moved to the Bin · Undo": shown for a few seconds after you clear something.
    struct Toast: Equatable {
        var id = UUID()
        var text: String
        /// What Undo puts back.
        var undo: [UUID]
    }

    /// The Bin is showing, in place of everything you keep.
    @Published private(set) var inBin = false
    /// Show only chats, only notes, only screenshots. Nil: every kind. (The chips above the grid.)
    @Published var kind: BinItem.Kind? { didSet { if kind != oldValue { rememberView() } } }

    /// The part of the Library showing, as the rest of the app names it. Setting another one starts it clean: no sector, nothing
    /// picked. (The chips set `kind` instead, which keeps the sector and the search.)
    var mode: Mode {
        get {
            if inBin { return .bin }
            switch kind {
            case .note: return .notebook
            case .screenshot: return .screenshots
            case .chat, nil: return .all
            }
        }
        set {
            guard newValue != mode else { return }
            if inBin != (newValue == .bin) { // a search or an open item in the Bin is not one in the Library
                query = ""
                opened = false
            }
            sector = nil
            multi = []
            selecting = false
            inBin = newValue == .bin
            kind = newValue == .notebook ? .note : (newValue == .screenshots ? .screenshot : nil)
            if let s = selection, !Self.shows(s.kind, in: newValue) { selection = nil }
            rememberView()
        }
    }
    @Published var sector: String?
    @Published var query = ""
    /// The card with the highlight, and, while `opened`, the item whose page is showing.
    @Published var selection: ItemRef? {
        didSet {
            if let selection { if !multi.contains(selection) { multi = [] } } else { opened = false }
        }
    }
    /// The item page is showing, in place of the grid.
    @Published var opened = false
    /// Cards picked with ⌘-click or ⇧-click.
    @Published var multi: Set<ItemRef> = []
    /// The card a ⇧-click extends from.
    var anchor: ItemRef?
    /// What a drag in progress carries.
    @Published var dragging: [ItemRef] = []
    /// ⌘⇧M: bumped so the open page shows its Move to… list.
    @Published var moveRequest = 0
    /// Only for --uishots, to photograph states that need a pointer: a hovered card, a lifted card and a sector being dropped on.
    @Published var debugHover: ItemRef?
    @Published var debugLift: ItemRef?
    @Published var debugDropTarget: String?
    @Published var newestFirst = true
    @Published var revision = 0
    @Published var toast: Toast?
    /// Bumped by ⌘K so the search box takes the cursor.
    @Published var searchFocus = 0

    init() {
        NotificationCenter.default.addObserver(forName: Library.changed, object: nil, queue: .main) { [weak self] _ in
            self?.revision += 1
        }
        // The sector you are in was renamed or merged: follow it. Deleted: back to all items.
        NotificationCenter.default.addObserver(forName: Library.sectorReplaced, object: nil, queue: .main) { [weak self] note in
            guard let self, let old = note.userInfo?["old"] as? String, let new = note.userInfo?["new"] as? String, self.sector == old else { return }
            self.sector = new == Sector.other ? nil : new
        }
    }

    // MARK: The settings page

    /// What fills the window: the Library itself, or its settings (which take the Library's place; the Library stays alive
    /// underneath, hidden, so it comes back exactly as you left it).
    enum Page: Equatable { case library, settings }
    @Published private(set) var page: Page = .library
    /// The settings section showing. Kept here (not inside the page) so a deep link can switch it while the page is open,
    /// and an accent-colour change, which rebuilds the window's views, doesn't lose it.
    @Published var settingsSection: LibrarySettingsView.Section = .general
    /// The page is built the first time it opens, then kept and only hidden, so going back and forth mid-fade never shows two copies.
    @Published private(set) var settingsBuilt = false
    /// Bumped each time the page opens from the Library, so it re-reads its numbers (usage, storage).
    @Published private(set) var settingsOpens = 0
    /// The numbers the page opened with (read once per opening, not on every redraw).
    private(set) var settingsData = LibrarySettingsData()
    /// Where those numbers come from (pictures and tests pass made-up ones).
    var settingsDataSource: () -> LibrarySettingsData = { .live() }

    /// Whether the Library's own keys (⌘K, ⌘N, ⌘⌫, ⌘⇧M…) may act: never while the settings page covers it.
    var acceptsLibraryShortcuts: Bool { page == .library }

    /// Shows the settings page, at `section`. Already open: just switches section. Nothing about the Library changes.
    func openSettings(section: LibrarySettingsView.Section = .general) {
        if page != .settings {
            settingsData = settingsDataSource()
            settingsOpens += 1
            settingsBuilt = true
        }
        settingsSection = section
        page = .settings
    }

    /// Back to the Library, as it was.
    func closeSettings() {
        guard page != .library else { return }
        page = .library
    }

    /// Esc, one level at a time: the settings page, picking several, the item page, the search, the sector. False when there is
    /// nothing left to step out of.
    @discardableResult
    func escape() -> Bool {
        if page == .settings { closeSettings() }
        else if selecting { selecting = false }
        else if !multi.isEmpty { multi = [] }
        else if opened { opened = false }
        else if !query.isEmpty { query = "" }
        else if sector != nil { sector = nil }
        else { return false }
        return true
    }

    /// Shows one item's page. A link to something the present view can't show leaves that view.
    func open(_ ref: ItemRef) {
        if inBin, Library.shared.binItem(ref.id) == nil { mode = .all }
        if !inBin, let kind, kind != ref.kind { self.kind = nil }
        selecting = false
        multi = []
        selection = ref
        anchor = ref
        opened = true
    }

    /// Opens a sector. The chosen type stays if the sector has some (`holding`: the kinds it has), else it's every type.
    func openSector(_ name: String, holding kinds: Set<BinItem.Kind>) {
        if inBin { mode = .all }
        if let kind, !kinds.contains(kind) { self.kind = nil }
        selecting = false
        multi = []
        opened = false
        sector = name
    }

    /// Back to All items: everything, no search, nothing picked.
    func goHome() {
        selection = nil; multi = []; anchor = nil; selecting = false
        sector = nil; query = ""
        inBin = false
        kind = nil
        rememberView()
    }

    /// Where the Library was last left, for the "Last used" setting. The Bin comes back as All items.
    private func rememberView() {
        let key = !inBin && kind == .chat ? "chats" : (inBin ? "all" : "\(mode)")
        if lastViewStore.libraryLastView != key { lastViewStore.libraryLastView = key }
    }
    /// Where "Last used" is written (a test passes a throwaway, so it never touches your preferences).
    var lastViewStore: Settings = .shared

    /// Opens on what the Library settings say: All items ("desk" is its old name), or wherever it was last left.
    func apply(defaultView: LibraryDefaultView, last: String) {
        goHome()
        guard defaultView == .last else { return }
        switch last {
        case "chats": kind = Library.shared.chats.isEmpty ? nil : .chat // (an old value too: never open on an empty page)
        case "notebook": kind = .note
        case "screenshots": kind = .screenshot
        default: break // "all", the old "desk", nothing saved yet
        }
    }

    /// Whether a view of this mode can show a thing of this kind.
    static func shows(_ kind: BinItem.Kind, in mode: Mode) -> Bool {
        switch mode {
        case .all, .bin: return true
        case .notebook: return kind == .note
        case .screenshots: return kind == .screenshot
        }
    }

    // One chat, note or screenshot by its id. Setting one opens its page.
    var selectedChat: UUID? {
        get { selection?.kind == .chat ? selection?.id : nil }
        set { if let id = newValue { open(ItemRef(kind: .chat, id: id)) } else { selection = nil } }
    }
    var selectedNote: UUID? {
        get { selection?.kind == .note ? selection?.id : nil }
        set { if let id = newValue { open(ItemRef(kind: .note, id: id)) } else { selection = nil } }
    }
    var selectedScreenshot: UUID? {
        get { selection?.kind == .screenshot ? selection?.id : nil }
        set { if let id = newValue { open(ItemRef(kind: .screenshot, id: id)) } else { selection = nil } }
    }

    /// Says what just happened, with a way back, for a few seconds.
    func announce(_ text: String, undo ids: [UUID]) {
        let toast = Toast(text: text, undo: ids)
        withAnimation(DashboardProbe.enabled ? nil : .easeOut(duration: 0.18)) { self.toast = toast }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.toast?.id == toast.id else { return }
            withAnimation(DashboardProbe.enabled ? nil : .easeIn(duration: 0.18)) { self.toast = nil }
        }
    }

    /// Moves one thing to the Bin (nothing is lost: Undo, or the Bin, gets it back). `next` is what to show instead.
    func clear(_ ref: ItemRef, next: ItemRef? = nil) {
        let library = Library.shared
        let noun: String
        switch ref.kind {
        case .chat:
            guard let c = library.chat(ref.id) else { return }
            guard !c.starred else { announce("Bookmarked, so it stays. Remove the bookmark first.", undo: []); return }
            library.delete(chat: ref.id); noun = "Chat"
        case .note:
            guard library.notes.contains(where: { $0.id == ref.id }) else { return }
            library.delete(note: ref.id); noun = "Note"
        case .screenshot:
            guard library.screenshot(ref.id) != nil else { return }
            library.delete(screenshot: ref.id); noun = "Screenshot"
        }
        if selection == ref { selection = next }
        // One after another: the message counts them, and Undo brings all of them back.
        if let last = toast, !last.undo.isEmpty {
            announce("\(last.undo.count + 1) items moved to the Bin", undo: last.undo + [ref.id])
        } else {
            announce("\(noun) moved to the Bin", undo: [ref.id])
        }
    }

    /// Moves several things to the Bin at once, with one Undo.
    func clearMany(_ refs: [ItemRef], next: ItemRef? = nil) {
        let library = Library.shared
        var ids: [UUID] = []
        var keptStarred = 0
        for ref in refs {
            switch ref.kind {
            case .chat:
                if let c = library.chat(ref.id) {
                    if c.starred { keptStarred += 1 } else if library.delete(chat: ref.id) { ids.append(ref.id) }
                }
            case .note: if library.notes.contains(where: { $0.id == ref.id }) { library.delete(note: ref.id); ids.append(ref.id) }
            case .screenshot: if library.screenshot(ref.id) != nil { library.delete(screenshot: ref.id); ids.append(ref.id) }
            }
        }
        guard !ids.isEmpty else {
            if keptStarred > 0 { announce("Bookmarked, so they stay. Remove the bookmarks first.", undo: []) }
            return
        }
        multi = []
        picked = []
        if let sel = selection, ids.contains(sel.id) { selection = next }
        var text = ids.count == 1 ? "Moved to the Bin" : "\(ids.count) items moved to the Bin"
        if keptStarred > 0 { text += " · \(keptStarred) bookmarked kept" }
        announce(text, undo: ids)
    }

    // MARK: Select mode (mass delete)

    /// "Select" mode: cards get a tick, one click picks or drops a card, and the bar above the grid acts on the lot.
    @Published var selecting = false {
        didSet { if !selecting { picked = [] } }
    }
    /// What's ticked in select mode (never a starred chat).
    @Published var picked: Set<ItemRef> = []

    /// Whether a row can be ticked: starred chats are protected.
    static func deletable(_ item: FeedItem) -> Bool { !item.starred }

    /// Ticks or unticks a row.
    func toggle(_ item: FeedItem) {
        guard Self.deletable(item) else { return }
        if picked.contains(item.ref) { picked.remove(item.ref) } else { picked.insert(item.ref) }
    }

    /// Ticks every deletable row in the list, or clears them all if everything is already ticked.
    func toggleAll(in feed: [FeedItem]) {
        let all = Set(feed.filter(Self.deletable).map(\.ref))
        picked = (picked == all) ? [] : all
    }

    /// Moves everything ticked to the Bin with one Undo, and leaves select mode.
    func deletePicked(in feed: [FeedItem]) {
        let refs = feed.map(\.ref).filter { picked.contains($0) }
        selecting = false
        guard !refs.isEmpty else { return }
        clearMany(refs, next: nil)
    }

    /// What the bar above the grid acts on: the ticked cards, or the ones picked with ⌘-click and ⇧-click. In the grid's order.
    func chosen(in feed: [FeedItem]) -> [ItemRef] {
        let set = selecting ? picked : multi
        return feed.map(\.ref).filter { set.contains($0) }
    }

    /// Puts something back from the Bin.
    func restore(_ ref: ItemRef, next: ItemRef? = nil) {
        guard Bin.restore(ref.id) else { return }
        if selection == ref { selection = next }
        announce("Put back", undo: [])
    }

    /// Deletes one thing for good.
    func deleteForever(_ ref: ItemRef, next: ItemRef? = nil) {
        Bin.deleteForever(ref.id)
        if selection == ref { selection = next }
    }

    func undo(_ toast: Toast) {
        for id in toast.undo { _ = Bin.restore(id) }
        withAnimation(DashboardProbe.enabled ? nil : .easeIn(duration: 0.18)) { self.toast = nil }
    }
}

// MARK: - The Bin's actions

/// What restoring and deleting for good mean for each kind of thing.
enum Bin {
    /// Puts a deleted thing back where it was: chats, notes and screenshots into their lists.
    @discardableResult
    static func restore(_ id: UUID) -> Bool {
        Library.shared.restore(id)
    }

    static func deleteForever(_ id: UUID) {
        Library.shared.deleteForever(id)
    }

    static func empty() {
        Library.shared.emptyBin()
    }
}

// MARK: - Look

/// The dashboard's colours: the Instrument tokens under their old short names. Sidebar = surface, panes = canvas, hairlines for structure.
enum Ink {
    /// Opaque, for anything that floats over other content or must hide what scrolls under it.
    static let solid = Theme.cardSolid.color
    /// The sidebar: one faint step up.
    static let side = Theme.cardHover.color
    static let low = Theme.cardFill.color
    /// Hovered and selected rows and cards (inkTertiary is weak on a selected row: meta text there is `onVariant`).
    static let hover = Theme.cardHover.color
    static let high = Theme.cardSelected.color
    static let strong = Theme.cardOutline.color
    static let outline = Theme.inkTertiary.color
    static let onSurface = Theme.ink.color
    static let onVariant = Theme.inkSecondary.color
    /// Accent as text.
    static let primary = Theme.accentText.color
    /// Accent fills and marks.
    static let accent = Theme.accent.color
    static let onAccent = Theme.onAccent.color
    static let wash = Theme.accentWash.color
    static let error = Theme.alert.color
    /// Hairlines between panes and rows.
    static let edge = Theme.cardBorder.color
}

extension Font {
    /// Counts and times: Geist Mono with steady digits.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .geistMono(size, weight).monospacedDigit() }
}

/// Sectors are told apart by their glyph, never by colour: this is the one colour left, ink.
func sectorColor(_ name: String) -> Color { Theme.ink.color }

/// A sector's glyph (the user's pick, else the default for its name). Static in lists; `active` on hover or selection.
func sectorGlyph(_ name: String, size: CGFloat = 14, active: Bool = false, animated: Bool = false, color: Color? = nil) -> Glyph {
    Glyph(kind: SectorStore.shared.icon(for: name), size: size, color: color ?? Ink.onSurface, animated: animated, active: active)
}

/// The one list/sidebar mark: a 14pt glyph in an 18pt cell (same left inset and size everywhere), nudged up half a point so its centre
/// sits on the text's cap height rather than its line box. Tags use 12pt.
func sectorMark(_ name: String, active: Bool = false) -> some View {
    sectorGlyph(name, size: 14, active: active).frame(width: 18, height: 18).offset(y: -0.5)
}


/// A rounded box with a 1px border (a stroke: the card's fills are see-through, so a border fill would show through).
extension View {
    func boxed(_ fill: Color, radius: CGFloat = Theme.Radius.chip, border: Color = Ink.edge) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(shape.fill(fill).overlay(shape.strokeBorder(border, lineWidth: 1)))
    }

    /// Primary button look: the card's filled white pill.
    func primaryButtonLook(height: CGFloat = 26) -> some View {
        font(.mUI.weight(.medium)).pillLook(height: height, filled: true)
    }

    /// Secondary button look: the card's outline pill.
    func secondaryButtonLook(height: CGFloat = 28, tint: Color = Ink.onSurface) -> some View {
        font(.geist(12, .semibold)).foregroundStyle(tint)
            .padding(.horizontal, 12).frame(height: height)
            .overlay(Capsule(style: .circular).strokeBorder(Theme.cardOutline.color, lineWidth: 1))
            .contentShape(Capsule(style: .circular))
    }

    /// An input: the card's composer pill.
    func libField(focused: Bool) -> some View {
        composerPill(focused: focused)
            .animation(LibMotion.hover, value: focused)
    }

}

/// `⌘K` as a keyboard tag: mono text in a 1px hairline box, radius 3.
struct Kbd: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.mMeta).tracking(0.4).foregroundStyle(Ink.outline)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(Capsule(style: .circular).fill(Ink.low))
            .overlay(Capsule(style: .circular).strokeBorder(Ink.edge, lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// "Recent  3": a sentence-case label with its count at the right (hidden at 0). No rule under it.
struct SectionLabel<Trailing: View>: View {
    let title: String
    var count: Int?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            Text(title).mLabelStyle()
            Spacer(minLength: 4)
            trailing
            if let count, let text = Theme.count(count) {
                Text(text).libCount()
                    .contentTransition(.numericText())
                    .animation(LibMotion.small, value: count)
            }
        }
    }
}

extension SectionLabel where Trailing == EmptyView {
    init(_ title: String, count: Int? = nil) {
        self.title = title; self.count = count; self.trailing = EmptyView()
    }
}

extension View {
    /// A count beside a label or row: Geist 13/500 in grey (never mono, never zero padded).
    func libCount(_ color: Color = Ink.outline) -> some View { font(.geist(13, .medium)).monospacedDigit().foregroundStyle(color) }
}

/// The text of a title resolves from random mono characters in ~350 ms, once per appearance. Plain text under Reduce Motion
/// (and in pictures). Mono-only effect: never on body text.
struct DecodeText: View {
    let text: String
    var monoSize: CGFloat = 26
    @State private var resolved: Int
    @State private var noise = ""
    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ0123456789#%&/<>+=")
    private static var skip: Bool { LibMotion.still || LibMotion.reduce }

    init(_ text: String, monoSize: CGFloat = 26) {
        self.text = text
        self.monoSize = monoSize
        _resolved = State(initialValue: Self.skip ? text.count : 0)
    }

    var body: some View {
        let head = String(text.prefix(resolved))
        let tail = String(text.dropFirst(resolved)).map { $0 == " " ? " " : String(noise.randomElement() ?? "·") }.joined()
        (Text(head) + Text(tail).font(.geistMono(monoSize, .medium)).foregroundStyle(Ink.outline))
            .lineLimit(1)
            .accessibilityLabel(text)
            .task(id: text) {
                guard !Self.skip else { resolved = text.count; return }
                noise = String(Self.alphabet)
                resolved = 0
                let frames = 12
                for f in 1...frames {
                    try? await Task.sleep(nanoseconds: 29_000_000)
                    resolved = Int((Double(text.count) * Double(f) / Double(frames)).rounded(.down))
                }
                resolved = text.count
            }
    }
}

/// Where the dashboard's buttons are drawn, so --bintest can click them. Only filled in while a test runs.
enum DashboardProbe {
    static var enabled = false
    /// Frames in the window's own space (top-left origin), by name ("clear:<id>", "restore:<id>", "undo"…).
    static var frames: [String: CGRect] = [:]
    /// Whether the list has the keyboard (for the Delete key).
    static var listFocused = false
}

private struct ProbeKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue()) { $1 } }
}

extension View {
    func probe(_ name: String?) -> some View {
        background(GeometryReader { g in
            Color.clear.preference(key: ProbeKey.self, value: DashboardProbe.enabled && name != nil ? [name!: g.frame(in: .global)] : [:])
        })
    }
}

struct HLine: View { var body: some View { Ink.edge.frame(height: 1) } }
struct VLine: View { var body: some View { Ink.edge.frame(width: 1) } }

// MARK: - What the lists show

/// A row in the lists: a chat, a note or a screenshot.
struct FeedItem: Identifiable, Equatable {
    var ref: ItemRef
    var id: ItemRef { ref }
    var title: String
    var sector: String
    var snippet: String
    /// What the list sorts and groups by (when you deleted it, in the Bin).
    var date: Date
    var thumb: URL?
    /// Days until it's deleted for good (Bin only).
    var daysLeft: Int?
    /// What was highlighted (the stand-in for a bad title).
    var quote = ""
    /// A starred chat: pinned to the top, and it can't be deleted.
    var starred = false

    var headline: (text: String, quoted: Bool) { Feed.headline(title: title, quote: quote) }

    var kindName: String {
        switch ref.kind {
        case .chat: return "Chat"
        case .note: return "Note"
        case .screenshot: return "Screenshot"
        }
    }

    /// Whether it can be filed under another sector (a note stays where it was made).
    var movable: Bool { ref.kind != .note }

    /// What kind of thing it is, for the lists that mix them.
    var symbol: String {
        switch ref.kind {
        case .chat: return "bubble.left.fill"
        case .note: return "bookmark.fill"
        case .screenshot: return "camera.fill"
        }
    }

    init(chat: ChatRecord) {
        ref = ItemRef(kind: .chat, id: chat.id)
        title = chat.title; sector = chat.sector; snippet = chat.snippet; date = chat.updated
        quote = chat.quote
        starred = chat.starred
    }

    init(note: Note) {
        ref = ItemRef(kind: .note, id: note.id)
        title = note.question; sector = note.sector; snippet = Drawing.withoutPictures(note.body).replacingOccurrences(of: "\n", with: " "); date = note.created
        quote = note.quote
    }

    init(shot: ScreenshotRecord, library: Library) {
        ref = ItemRef(kind: .screenshot, id: shot.id)
        title = shot.title; sector = shot.sector; snippet = shot.snippet; date = shot.created
        thumb = library.imageURL(for: shot)
    }

    init(binned item: BinItem, library: Library, now: Date = Date()) {
        ref = ItemRef(kind: item.kind, id: item.id)
        title = item.title; sector = item.sector; snippet = String(item.snippet.prefix(160)); date = item.deleted
        daysLeft = Library.binDays > 0 ? library.daysLeft(item, now: now) : nil
        quote = item.chat?.quote ?? item.note?.quote ?? ""
        if let s = item.screenshot { thumb = library.imageURL(for: s) }
    }
}

struct FeedGroup: Identifiable {
    var label: String
    var items: [FeedItem]
    var id: String { label }
}

enum Feed {
    /// Everything that matches a search, of every kind: what you keep, or what's in the Bin.
    static func items(in library: Library, bin: Bool = false, query: String = "", sector: String? = nil) -> [FeedItem] {
        if bin { return library.search(bin: query).map { FeedItem(binned: $0, library: library) } }
        return library.search(chats: query, sector: sector).map(FeedItem.init(chat:))
            + library.search(notes: query, sector: sector).map(FeedItem.init(note:))
            + library.search(screenshots: query, sector: sector).map { FeedItem(shot: $0, library: library) }
    }

    /// How many of each kind (the numbers on the chips).
    static func counts(_ items: [FeedItem]) -> [BinItem.Kind: Int] {
        Dictionary(items.map { ($0.ref.kind, 1) }, uniquingKeysWith: +)
    }

    /// One kind (or all of them) in the order the grid draws and the arrow keys walk.
    static func ordered(_ items: [FeedItem], kind: BinItem.Kind?, newestFirst: Bool) -> [FeedItem] {
        starredFirst(items.filter { kind == nil || $0.ref.kind == kind }.sorted { newestFirst ? $0.date > $1.date : $0.date < $1.date })
    }

    /// Starred rows first, each half keeping its order.
    static func starredFirst(_ items: [FeedItem]) -> [FeedItem] {
        items.filter(\.starred) + items.filter { !$0.starred }
    }

    /// Today, Yesterday, Previous 7 days, Previous 30 days, then a month.
    static func dayLabel(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if days <= 0 { return "Today" }
        if days == 1 { return "Yesterday" }
        if days < 7 { return "Previous 7 days" }
        if days < 30 { return "Previous 30 days" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "MMMM yyyy"
        return f.string(from: date)
    }

    /// Items already in order: the starred ones first under "Starred", then runs under the same day label.
    static func groups(_ items: [FeedItem], now: Date = Date(), calendar: Calendar = .current) -> [FeedGroup] {
        var out: [FeedGroup] = []
        let stars = items.filter(\.starred)
        if !stars.isEmpty { out.append(FeedGroup(label: "Bookmarked", items: stars)) }
        for item in items where !item.starred {
            let label = dayLabel(item.date, now: now, calendar: calendar)
            if let last = out.last, last.label == label { out[out.count - 1].items.append(item) } else { out.append(FeedGroup(label: label, items: [item])) }
        }
        return out
    }

    /// A title Merlin shouldn't lead with: fewer than 3 words, or all lowercase ("answer", "how to do 10 b").
    static func isBadTitle(_ title: String) -> Bool {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.split(whereSeparator: { $0.isWhitespace }).count < 3 { return true }
        return t == t.lowercased() && t.contains(where: { $0.isLetter })
    }

    /// The first few words of what was highlighted, for a row whose title is bad.
    static func quoteWords(_ quote: String, words: Int = 7) -> String {
        let parts = quote.split(whereSeparator: { $0.isWhitespace })
        let head = parts.prefix(words).joined(separator: " ")
        return parts.count > words ? head + "…" : head
    }

    /// What a row leads with, and whether it's the quote standing in (set in italic).
    static func headline(title: String, quote: String) -> (text: String, quoted: Bool) {
        if isBadTitle(title), !quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return (quoteWords(quote), true) }
        return (title, false)
    }

    /// "now", "5m", "2h", "Yesterday", "Mon", "12 Oct".
    static func ago(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let s = max(0, now.timeIntervalSince(date))
        if s < 60 { return "now" }
        if s < 3600 { return "\(Int(s / 60))m" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if s < 86_400 && days <= 0 { return "\(Int(s / 3600))h" }
        if days <= 1 { return "Yesterday" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.calendar = calendar; f.timeZone = calendar.timeZone
        f.dateFormat = days < 7 ? "EEE" : "d MMM"
        return f.string(from: date)
    }

    /// "computer_science" / "avoiding-the-vibe-coded-look": for the path across the top of a page.
    static func slug(_ text: String, separator: Character = "-", limit: Int = 40) -> String {
        var out = ""
        var pendingSeparator = false
        for ch in text.lowercased() {
            if ch.isLetter || ch.isNumber {
                if pendingSeparator, !out.isEmpty { out.append(separator) }
                pendingSeparator = false
                out.append(ch)
            } else {
                pendingSeparator = true
            }
        }
        return String(out.prefix(limit))
    }

    /// Reading time for the top of a page: "3 min read · 840 words".
    static func readingTime(_ text: String) -> String {
        let words = text.split(whereSeparator: { $0.isWhitespace }).count
        return "\(max(1, Int((Double(words) / 200).rounded()))) min read · \(words) word\(words == 1 ? "" : "s")"
    }
}
// MARK: - Motion

/// The dashboard's motion in one place, on the shared Motion tokens. A picture, a test or Reduce Motion gets opacity changes only.
enum LibMotion {
    static var still: Bool { Motion.still || DashboardProbe.enabled }
    static var reduce: Bool { Motion.reduceMotion }
    /// Panels: the item page and the grid trading places.
    static var panel: Animation? { still ? nil : Motion.animation(Motion.smooth) }
    /// Cards closing the gap after one leaves. That is movement, so Reduce Motion gets none.
    static var reflow: Animation? { reduce ? nil : panel }
    /// Small controls: the selection bar, a row collapsing, counts rolling.
    static var small: Animation? { still ? nil : Motion.animation(Motion.small) } // 0.2 s; layout (rows folding, lists) uses `panel`
    static var hover: Animation? { still ? nil : .easeOut(duration: 0.12) }
}

// MARK: - The window

/// What the Library window holds: the Library, and its settings page, which takes the Library's place (one window, nothing
/// floating over it). Switching cross-fades: the page you leave goes quickly, the one you go to comes in a beat slower, both
/// eased out; Reduce Motion (and pictures) switch at once. Each fade picks up from wherever the other left off, so clicking
/// back halfway just turns round. The Library is never rebuilt, only hidden: it can't be clicked, takes no keys and holds no
/// cursor while the settings show, so going back finds it exactly as you left it (list, sector, search, selection, scroll).
struct LibraryShell: View {
    @ObservedObject var state: LibraryState
    let onAsk: (_ selection: String, _ prompt: String) -> Void
    var onAskImage: (_ jpeg: Data, _ appName: String) -> Void = { _, _ in }
    var onNewChat: () -> Void = {}
    /// Pictures only: throwaway stores for the settings page, and its drawn-for-pictures look.
    var sectorStore: SectorStore?
    var answersStore: UserDefaults = .standard
    var shot = false
    var dark = false

    /// The page being left: quick. The page arriving: a little longer, so the two never sit half-and-half.
    static var fadeOut: Animation? { LibMotion.still || LibMotion.reduce ? nil : .timingCurve(0.2, 0.9, 0.25, 1.0, duration: 0.12) }
    static var fadeIn: Animation? { LibMotion.still || LibMotion.reduce ? nil : .timingCurve(0.2, 0.9, 0.25, 1.0, duration: 0.2) }

    var body: some View {
        let onLibrary = state.page == .library
        ZStack {
            LibraryView(state: state, onAsk: onAsk, onAskImage: onAskImage, onNewChat: onNewChat)
                .opacity(onLibrary ? 1 : 0)
                .animation(onLibrary ? Self.fadeIn : Self.fadeOut, value: state.page)
                .allowsHitTesting(onLibrary)
                .disabled(!onLibrary)
                .accessibilityHidden(!onLibrary)
            ZStack {
                if state.settingsBuilt {
                    LibrarySettingsView(data: state.settingsData, sectorStore: sectorStore ?? .shared, shot: shot, dark: dark,
                                        answersStore: answersStore, sectionBinding: $state.settingsSection, opens: state.settingsOpens,
                                        onBack: { state.closeSettings() }, active: !onLibrary)
                        .transition(.identity) // the layer around it does the fading
                }
            }
            .opacity(onLibrary ? 0 : 1)
            .animation(onLibrary ? Self.fadeOut : Self.fadeIn, value: state.page)
            .allowsHitTesting(!onLibrary)
            .disabled(onLibrary)
            .accessibilityHidden(onLibrary)
        }
        .libraryLook()
        .ignoresSafeArea(.container, edges: .top) // both pages take the title bar's place; the window's buttons float over them
        .onPreferenceChange(ProbeKey.self) { DashboardProbe.frames = $0 } // tests: where things are on both pages
        .onExitCommand { state.escape() }
        .background(Button("") { openSettings() }.merlinShortcut(.libraryOpenSettings).disabled(!onLibrary).opacity(0).frame(width: 0, height: 0))
        .background(Button("") { state.closeSettings() }.merlinShortcut(.libraryBack).disabled(onLibrary).opacity(0).frame(width: 0, height: 0))
    }

    private func openSettings() {
        if let open = LibraryHooks.openSettings { open() } else { state.openSettings() }
    }
}

/// The Library: the sidebar (All items, your sectors, the Bin, Settings) and one page beside it. The page is a grid of cards with
/// one search field and the type chips above it, or the item you opened. The grid stays alive under an open item, so going back
/// finds it at the same scroll position.
struct LibraryView: View {
    @ObservedObject var state: LibraryState
    let onAsk: (_ selection: String, _ prompt: String) -> Void
    var onAskImage: (_ jpeg: Data, _ appName: String) -> Void = { _, _ in }
    var onNewChat: () -> Void = {}
    @State private var confirmEmpty = false
    /// The one item "Delete forever" asks about, and what to show after it.
    @State private var forever: (ref: ItemRef, next: ItemRef?)?
    @FocusState private var searchFocused: Bool
    /// The page (the grid, or an open item) has the keyboard: arrows, Return, Delete, 1-9.
    @FocusState private var pageFocused: Bool
    /// Whether the page had the keyboard when the settings covered the Library (it gets it back on return).
    @State private var pageWasFocused = false
    /// How many cards a row holds, as last drawn (the up and down arrows jump by it).
    @State private var columns = 1
    /// A card to scroll to: the keyboard, or an item page's previous and next, went past what's in view.
    @State private var reveal: ItemRef?
    /// The card whose Move to… list is open (⌘⇧M in the grid).
    @State private var movingCard: ItemRef?
    @Namespace private var navSelection
    @State private var newChatHover = false
    @AppStorage("libraryRowDensity") private var density = LibraryRowDensity.comfortable.rawValue
    @AppStorage("libraryShowPreviews") private var showPreviews = false

    private var library: Library { Library.shared }
    private var inBin: Bool { state.inBin }
    /// Picking several, either way: the ticks of Select, or ⌘-click and ⇧-click.
    private var picking: Bool { !inBin && (state.selecting || !state.multi.isEmpty) }

    var body: some View {
        let _ = state.revision // refresh when the library changes
        let items = Feed.items(in: library, bin: inBin, query: state.query, sector: state.sector)
        let feed = Feed.ordered(items, kind: state.kind, newestFirst: state.newestFirst)
        let item = openItem
        HStack(spacing: 0) {
            sidebar.frame(width: 208).zIndex(1)
            VLine()
            ZStack {
                gridPage(items, feed)
                    .opacity(item == nil ? 1 : 0)
                    .allowsHitTesting(item == nil)
                    .disabled(item != nil)
                    .accessibilityHidden(item != nil)
                if let item {
                    itemPage(item, feed).id(item).transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .overlay(alignment: .bottom) { toast }
            .focusable()
            .focused($pageFocused)
            .focusEffectDisabled()
            .defaultFocus($pageFocused, true)
            .onKeyPress(.leftArrow) { arrow(.left, feed) }
            .onKeyPress(.rightArrow) { arrow(.right, feed) }
            .onKeyPress(.upArrow) { arrow(.up, feed) }
            .onKeyPress(.downArrow) { arrow(.down, feed) }
            .onKeyPress(.return) { returnKey(feed) }
            .onKeyPress(.space) { state.selecting ? returnKey(feed) : .ignored }
            .onKeyPress(.escape) { !typing && state.escape() ? .handled : .ignored }
            .onKeyPress(characters: CharacterSet(charactersIn: "123456789"), phases: .down) { sectorKey($0) }
            // Backspace, fn-Delete, and the Edit menu's Delete: all move what's highlighted to the Bin (never in the Bin itself).
            .onKeyPress(keys: [.delete, .deleteForward, KeyEquivalent("\u{7F}"), KeyEquivalent("\u{8}")], phases: .down) { _ in // one press, one item: a held key must not empty the grid
                !typing && moveToBin(in: feed) ? .handled : .ignored
            }
            .onDeleteCommand { if !typing { _ = moveToBin(in: feed) } }
        }
        // (Probe frames are read by LibraryShell, around both pages: two readers would overwrite each other.)
        .ignoresSafeArea(.container, edges: .top) // the sidebar takes the title bar's place
        .onChange(of: state.searchFocus) { _, _ in
            guard state.acceptsLibraryShortcuts else { return }
            state.opened = false // the search is above the grid
            DispatchQueue.main.async { searchFocused = true } // (once the grid is enabled again)
        }
        .onChange(of: pageFocused) { _, focused in DashboardProbe.listFocused = focused }
        // The settings page covering the Library takes the keyboard with it; back again, the page gets it back.
        .onChange(of: state.page) { _, page in
            if page == .settings {
                pageWasFocused = pageFocused
                searchFocused = false
                pageFocused = false
            } else if pageWasFocused {
                pageFocused = true
            }
        }
        // An open item that's gone (emptied from the Bin, cleaned up) leaves the grid, not a blank page.
        .onChange(of: state.revision) { _, _ in if state.opened && openItem == nil { state.selection = nil } }
        // The Library's own shortcuts, live on both the grid and an item page.
        .background(shortcut(.libraryNewChat) { onNewChat() })
        .background(shortcut(.librarySearch) { state.searchFocus += 1 })
        .background(shortcut(.librarySearchAlt) { state.searchFocus += 1 })
        .background(shortcut(.libraryMove) { moveShortcut() })
        .background(shortcut(.libraryBin) {
            // In a text box these keys clear the line, as everywhere on the Mac.
            if typing { NSApp.sendAction(#selector(NSResponder.deleteToBeginningOfLine(_:)), to: nil, from: nil) } else { _ = moveToBin(in: feed) }
        })
        .confirmationDialog("Empty the Bin?", isPresented: $confirmEmpty) {
            Button("Delete everything in the Bin for good", role: .destructive) {
                Bin.empty()
                state.selection = nil
            }
        } message: { Text("\(library.binned.count) item\(library.binned.count == 1 ? "" : "s") will be deleted for good. This can't be undone.") }
        .confirmationDialog("Delete this for good?", isPresented: Binding(get: { forever != nil }, set: { if !$0 { forever = nil } })) {
            Button("Delete forever", role: .destructive) {
                if let item = forever { withAnimation(LibMotion.reflow) { state.deleteForever(item.ref, next: item.next) } }
                forever = nil
            }
        } message: { Text("This can't be undone.") }
    }

    /// Nothing brings it back, so it asks first (a test that presses the button itself can't answer a dialog).
    private func deleteForever(_ ref: ItemRef, next: ItemRef?) {
        if DashboardProbe.enabled { state.deleteForever(ref, next: next) } else { forever = (ref, next) }
    }

    /// An unseen button that holds a shortcut; it does nothing while the settings page covers the Library.
    private func shortcut(_ command: ShortcutCommand, _ action: @escaping () -> Void) -> some View {
        Button("") { if state.acceptsLibraryShortcuts { action() } }
            .merlinShortcut(command).opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }

    /// The item whose page is showing, if it's really there.
    private var openItem: ItemRef? {
        guard state.opened, let ref = state.selection else { return nil }
        if inBin { return library.binItem(ref.id) == nil ? nil : ref }
        switch ref.kind {
        case .chat: return library.chat(ref.id) == nil ? nil : ref
        case .note: return library.notes.contains { $0.id == ref.id } ? ref : nil
        case .screenshot: return library.screenshot(ref.id) == nil ? nil : ref
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 40) // the window's close, minimize and zoom buttons
            HStack(spacing: 10) {
                BeingsMark(size: 22)
                Text(AppName.shown).font(.geist(14, .bold)).foregroundStyle(Ink.onSurface)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20).padding(.bottom, 12)
            .allowsHitTesting(false)
            NavRow(symbol: "square.grid.2x2", activeSymbol: "square.grid.2x2.fill", title: "All items",
                   count: library.chats.count + library.notes.count + library.screenshots.count,
                   active: !inBin && state.sector == nil, ns: navSelection) { go { state.goHome() } }
                .probe("nav-all")
                .padding(.horizontal, 10)
            SectionLabel(title: "Sectors") {
                Button("Edit", action: editSectors).buttonStyle(LibPressStyle()).mLabelStyle()
                    .help("Rename, add or remove sectors").accessibilityLabel("Edit sectors")
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 6)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(sectorRows, id: \.name) { s in
                        SectorRow(name: s.name, count: s.count, active: !inBin && state.sector == s.name, ns: navSelection,
                                  forcedTarget: state.debugDropTarget == s.name,
                                  onTap: { go { openSector(s.name) } },
                                  onDrop: { dropOn(s.name) })
                            .transition(LibMotion.reduce ? .opacity : .opacity.combined(with: .offset(y: -4)))
                    }
                    NewSectorRow(action: editSectors)
                }
                // Sectors are added and removed from the editor and the Assistant, so the list animates itself.
                .animation(LibMotion.panel, value: sectorRows.map(\.name))
                .padding(.horizontal, 10).padding(.bottom, 14)
            }
            .mask(VStack(spacing: 0) { // the list fades out above the bottom rows instead of being cut off
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14)
            })
            HLine().padding(.horizontal, 16).padding(.bottom, 8)
            VStack(spacing: 2) {
                NavRow(symbol: "trash", activeSymbol: "trash.fill", title: "Bin", count: library.binned.count, active: inBin, ns: navSelection) {
                    go { state.goHome(); state.mode = .bin }
                }
                .probe("nav-bin")
                NavRow(symbol: "gearshape", activeSymbol: "gearshape.fill", title: "Settings", active: false, ns: navSelection) {
                    if let open = LibraryHooks.openSettings { open() } else { state.openSettings() }
                }
                .help("Settings (\(ShortcutCommand.libraryOpenSettings.hint))")
                .probe("settings-row")
            }
            .padding(.horizontal, 10).padding(.bottom, 10)
        }
        .background(Ink.side)
    }

    /// Goes somewhere by a click: the page cross-fades and takes the keyboard.
    private func go(_ change: () -> Void) {
        withAnimation(LibMotion.panel, change)
        pageFocused = true
    }

    private func editSectors() {
        if let edit = LibraryHooks.openSectorEditor { edit() } else { state.openSettings(section: .sectors) }
    }

    /// The sectors with something in them, and how much. (The open one stays in the list when its last item leaves.)
    private var sectorRows: [(name: String, count: Int)] {
        var held: [String: Int] = [:]
        for s in library.chats.map(\.sector) + library.notes.map(\.sector) + library.screenshots.map(\.sector) { held[s, default: 0] += 1 }
        return library.allSectors.compactMap { name in
            let n = held[name] ?? 0
            return n > 0 || state.sector == name ? (name, n) : nil
        }
    }

    private func openSector(_ name: String) {
        state.openSector(name, holding: Set(Feed.items(in: library, sector: name).map(\.ref.kind)))
    }

    // MARK: Moving things between sectors

    /// Files chats and screenshots under a sector (notes have no sector move yet). Returns how many moved.
    @discardableResult
    private func moveItems(_ refs: [ItemRef], to sector: String) -> Int {
        var moved = 0
        for ref in refs {
            switch ref.kind {
            case .chat:
                if library.chat(ref.id)?.sector != sector { library.move(ref.id, toSector: sector); moved += 1 }
            case .screenshot:
                if library.screenshot(ref.id)?.sector != sector { library.move(screenshot: ref.id, toSector: sector); moved += 1 }
            case .note:
                break
            }
        }
        if moved > 0 { state.announce(moved == 1 ? "Moved to \(sector)" : "\(moved) moved to \(sector)", undo: []) }
        return moved
    }

    /// Something dropped on a sector in the sidebar.
    private func dropOn(_ sector: String) -> Bool {
        let refs = state.dragging
        state.dragging = []
        guard !refs.isEmpty else { return false }
        return withAnimation(LibMotion.reflow) { moveItems(refs, to: sector) } > 0
    }

    /// ⌘⇧M: the open page or the selection bar shows its Move to… list, or the highlighted card does.
    private func moveShortcut() {
        if state.opened || picking { state.moveRequest += 1 }
        else if !inBin, let ref = state.selection, ref.kind != .note { movingCard = ref }
    }

    // MARK: The grid's page

    private func gridPage(_ items: [FeedItem], _ feed: [FeedItem]) -> some View {
        // Nothing saved at all: no chips to choose from, just how to begin.
        let blank = !inBin && library.chats.isEmpty && library.notes.isEmpty && library.screenshots.isEmpty
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                searchField(feed)
                newChatButton
            }
            .padding(.top, 16).padding(.bottom, 12)
            .padding(.horizontal, 24)
            if !blank {
                Group {
                    if picking { selectionBar(feed) } else { controls(items, feed) }
                }
                .frame(height: 28)
                .padding(.horizontal, 24).padding(.bottom, 12)
            }
            if feed.isEmpty {
                if !blank { pageTitle.padding(.horizontal, 24).padding(.top, 8) }
                emptyPage(blank: blank)
            } else {
                grid(feed)
            }
        }
    }

    private func searchField(_ feed: [FeedItem]) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(Ink.onVariant)
            TextField("", text: $state.query)
                .textFieldStyle(.plain).font(.geist(14)).foregroundStyle(Ink.onSurface)
                .quietPrompt(searchPrompt, shown: state.query.isEmpty, font: .geist(14))
                .accessibilityLabel(searchPrompt)
                .focused($searchFocused)
                // Return only highlights the first match: the cursor stays here, so Backspace still fixes the search. ↓ goes to the cards.
                .onSubmit { highlightFirst(feed); searchFocused = true }
                .onKeyPress(.downArrow) { enterGrid(feed); return .handled }
                .onKeyPress(.escape) {
                    if !state.query.isEmpty { state.query = "" } else { pageFocused = true }
                    return .handled
                }
            if state.query.isEmpty {
                ShortcutKbd(.librarySearch)
            } else {
                Button { state.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 13)).foregroundStyle(Ink.onVariant)
                        .frame(width: 24, height: 24).contentShape(Circle())
                }
                .buttonStyle(LibPressStyle()).help("Clear the search").accessibilityLabel("Clear the search")
            }
        }
        .padding(.leading, 14).padding(.trailing, state.query.isEmpty ? 14 : 8)
        .frame(height: 38)
        .libField(focused: searchFocused)
    }

    private var searchPrompt: String {
        if inBin { return "Search the Bin" }
        return state.sector.map { "Search in \($0)" } ?? "Search everything"
    }

    /// From the search to its results: the first card gets the highlight, and the keyboard.
    private func highlightFirst(_ feed: [FeedItem]) {
        guard let first = feed.first else { return }
        state.selection = first.ref
        state.anchor = first.ref
        reveal = first.ref
    }

    private func enterGrid(_ feed: [FeedItem]) {
        guard !feed.isEmpty else { return }
        highlightFirst(feed)
        pageFocused = true
    }

    private var newChatButton: some View {
        Button { onNewChat() } label: {
            Image(systemName: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.onSurface)
                .roundOutline(size: 38, hovering: newChatHover)
        }
        .buttonStyle(LibPressStyle())
        .onHover { newChatHover = $0 }
        .animation(LibMotion.hover, value: newChatHover)
        .help("New chat (\(ShortcutCommand.libraryNewChat.hint))")
        .accessibilityLabel("New chat")
    }

    private func controls(_ items: [FeedItem], _ feed: [FeedItem]) -> some View {
        HStack(spacing: 8) {
            TypeChips(kind: state.kind, counts: Feed.counts(items)) { kind in
                state.kind = kind // instant: it's pressed many times a day
                pageFocused = true
            }
            Spacer(minLength: 8)
            if !inBin && !feed.isEmpty {
                Button { state.selecting = true } label: { Text("Select").secondaryButtonLook(height: 28) }
                    .buttonStyle(LibPressStyle())
                    .help("Pick several to move or delete").accessibilityLabel("Select several").probe("select-mode")
            }
            BarIconButton(symbol: state.newestFirst ? "arrow.down" : "arrow.up",
                          help: state.newestFirst ? "Newest first. Click for oldest." : "Oldest first. Click for newest.") {
                state.newestFirst.toggle()
            }
        }
    }

    private func selectionBar(_ feed: [FeedItem]) -> some View {
        let refs = state.chosen(in: feed)
        let deletable = Set(feed.filter(LibraryState.deletable).map(\.ref))
        return SelectionBar(count: refs.count, movable: refs.filter { $0.kind != .note }.count,
                            allTicked: !deletable.isEmpty && deletable.isSubset(of: refs), moveRequest: state.moveRequest,
                            onAll: {
                                if state.selecting { state.toggleAll(in: feed) }
                                else { state.multi = deletable.isSubset(of: refs) ? [] : deletable }
                            },
                            onMove: { moveItems(refs, to: $0); state.selecting = false; state.multi = [] },
                            onClear: { withAnimation(LibMotion.reflow) { _ = moveToBin(in: feed) } },
                            onCancel: { state.selecting = false; state.multi = [] })
    }

    /// The page's name; in the Bin also what happens to the things in it, and Empty.
    private var pageTitle: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(inBin ? "Bin" : state.sector ?? "All items").mDisplayStyle().foregroundStyle(Ink.onSurface).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                if inBin {
                    Text(Library.binDays > 0 ? "Items are deleted for good after \(Library.binDays) days." : "Items stay here until you empty the Bin.")
                        .font(.mUI).foregroundStyle(Ink.onVariant)
                }
            }
            Spacer(minLength: 8)
            if inBin && !library.binned.isEmpty {
                Button { confirmEmpty = true } label: { Text("Empty Bin").secondaryButtonLook(height: 28, tint: Ink.error) }
                    .buttonStyle(LibPressStyle())
                    .help("Delete everything in the Bin for good").accessibilityLabel("Empty the Bin")
            }
        }
    }

    private func grid(_ feed: [FeedItem]) -> some View {
        let groups = Feed.groups(feed)
        let compact = density == LibraryRowDensity.compact.rawValue
        let sectors = library.allSectors
        let chosen = Set(state.chosen(in: feed))
        return GeometryReader { g in
            let count = LibGrid.columns(width: g.size.width - LibGrid.margin * 2, minimum: LibGrid.minimum(compact: compact))
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        pageTitle.padding(.horizontal, LibGrid.inset).padding(.top, 8).id("top")
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: LibGrid.spacing, alignment: .top), count: count),
                                  alignment: .leading, spacing: LibGrid.spacing) {
                            ForEach(groups) { group in
                                Section {
                                    ForEach(group.items) { card($0, feed, chosen: chosen, compact: compact, sectors: sectors).id($0.ref) }
                                } header: {
                                    Text(group.label).mLabelStyle()
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, LibGrid.inset).padding(.top, 18).padding(.bottom, 2)
                                        .accessibilityAddTraits(.isHeader)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, LibGrid.margin).padding(.bottom, 24)
                    // Another place in the sidebar shows its cards at once; without this, cards in both would fly to their new spots.
                    .transaction(value: "\(inBin)-\(state.sector ?? "")") { $0.animation = nil }
                }
                .onChange(of: reveal) { _, ref in
                    guard let ref else { return }
                    proxy.scrollTo(ref)
                    reveal = nil
                }
                // Another list starts at its top. (Coming back from an item doesn't change these, so it stays where it was.)
                .onChange(of: [state.query, state.sector ?? "", "\(state.mode)", "\(String(describing: state.kind))", "\(state.newestFirst)"]) { _, _ in
                    proxy.scrollTo("top", anchor: .top)
                }
            }
            .onChange(of: count, initial: true) { _, n in columns = n }
        }
    }

    private func card(_ item: FeedItem, _ feed: [FeedItem], chosen: Set<ItemRef>, compact: Bool, sectors: [String]) -> some View {
        let ref = item.ref
        // What an action on this card carries: every picked card when it's one of them, else just itself.
        let carried = { chosen.contains(ref) ? state.chosen(in: feed) : [ref] }
        return LibraryCard(item: item, highlighted: state.selection == ref, ticked: picking ? chosen.contains(ref) : nil, inBin: inBin,
                           showSector: state.sector == nil, compact: compact, showPreview: showPreviews,
                           hovered: state.debugHover == ref, lifted: state.debugLift == ref || state.dragging.contains(ref),
                           dragCount: state.dragging.count, sectors: sectors,
                           moveOpen: Binding(get: { movingCard == ref }, set: { if !$0, movingCard == ref { movingCard = nil } }),
                           onOpen: { pick(item, in: feed) },
                           onStar: { library.setStarred(ref.id, !item.starred) },
                           onClear: { withAnimation(LibMotion.reflow) { state.clear(ref, next: neighbor(ref, feed)) } },
                           onRestore: { withAnimation(LibMotion.reflow) { state.restore(ref, next: neighbor(ref, feed)) } },
                           onForever: { deleteForever(ref, next: neighbor(ref, feed)) },
                           onMove: { moveItems(carried(), to: $0) },
                           onDragStart: { if !inBin { state.dragging = carried() } },
                           onPointerBack: { if !state.dragging.isEmpty { state.dragging = [] } })
    }

    @ViewBuilder
    private func emptyPage(blank: Bool) -> some View {
        if blank {
            EmptyNote(text: "Highlight text anywhere to ask \(AppName.shown).\nScreenshots you take show up here too.", line: "Nothing here yet") {
                Button(action: onNewChat) { Text("Start a new chat").primaryButtonLook(height: 28) }.buttonStyle(LibPressStyle())
            }
        } else if !state.query.isEmpty {
            EmptyNote(text: "Nothing matches “\(state.query)”.", line: "No results", symbol: "magnifyingglass") {
                Button { state.query = ""; pageFocused = true } label: { Text("Clear search").primaryButtonLook(height: 28) }.buttonStyle(LibPressStyle())
                if state.sector != nil || state.kind != nil {
                    Button { state.sector = nil; state.kind = nil } label: { Text("Search everything").secondaryButtonLook() }.buttonStyle(LibPressStyle())
                }
            }
        } else if inBin {
            EmptyNote(text: "Things you delete wait here first.", line: state.kind == nil ? "The Bin is empty" : "None of these in the Bin", symbol: "trash") {}
        } else {
            switch state.kind {
            case .chat: EmptyNote(text: Settings.shared.saveHistory ? "Chats show up here when you close them." : "Save history is off in Settings, so chats are not kept.", line: "No chats here", symbol: "bubble.left") {}
            case .note: EmptyNote(text: "The bookmark at the top of a chat keeps its newest answer here.", line: "No notes here", symbol: "bookmark") {}
            case .screenshot:
                EmptyNote(text: Settings.shared.saveScreenshots ? "Screenshots you take show up here." : "Saving screenshots is off in Settings.",
                          line: "No screenshots here", symbol: "camera") {}
            case nil: EmptyNote(text: "Use Move to… on a card to file it here.", line: "Nothing in \(state.sector ?? "here")", symbol: "tray") {}
            }
        }
    }

    @ViewBuilder
    private var toast: some View {
        if let toast = state.toast {
            UndoBar(toast: toast, onUndo: { state.undo(toast) }, onClose: { withAnimation(DashboardProbe.enabled ? nil : .default) { state.toast = nil } })
                .frame(maxWidth: 420)
                .padding(16)
                .transition(DashboardProbe.enabled ? AnyTransition.identity
                            : LibMotion.reduce ? .opacity : .move(edge: .bottom).combined(with: .opacity)) // (a test needs it where it ends up, at once)
        }
    }

    // MARK: Clicks and keys

    /// A text box has the keyboard, so arrows, digits and Delete belong to it.
    /// (The Library's own window is asked, too: it can have the keyboard while another app is the active one, and `keyWindow` may then be nil.)
    private var typing: Bool {
        searchFocused || NSApp.keyWindow?.firstResponder is NSText
            || NSApp.windows.contains { $0 is LibraryPanel && $0.firstResponder is NSText }
    }

    /// A click opens the card. While picking with Select it ticks it; with ⌘ it adds or drops the card; with ⇧ it takes everything
    /// from the last one.
    private func pick(_ item: FeedItem, in feed: [FeedItem]) {
        let ref = item.ref
        let flags = NSApp.currentEvent?.modifierFlags ?? []
        pageFocused = true
        if state.selecting {
            state.toggle(item)
        } else if flags.contains(.command) && !inBin {
            var set = state.multi
            if set.contains(ref) { set.remove(ref) } else { set.insert(ref) }
            state.selection = ref
            state.anchor = ref
            state.multi = set // (last: moving the highlight clears it)
        } else if flags.contains(.shift), !inBin, let anchor = state.anchor ?? state.selection,
                  let a = feed.firstIndex(where: { $0.ref == anchor }), let b = feed.firstIndex(where: { $0.ref == ref }) {
            state.selection = ref
            state.multi = Set(feed[min(a, b)...max(a, b)].map(\.ref))
        } else {
            withAnimation(LibMotion.panel) { state.open(ref) }
        }
    }

    private func arrow(_ step: LibGrid.Step, _ feed: [FeedItem]) -> KeyPress.Result {
        guard !typing else { return .ignored }
        if openItem != nil {
            guard step == .left || step == .right else { return .ignored }
            turnPage(step == .left ? -1 : 1, feed)
            return .handled
        }
        let at = state.selection.flatMap { ref in feed.firstIndex { $0.ref == ref } }
        guard let to = LibGrid.move(at, step, sizes: Feed.groups(feed).map(\.items.count), columns: columns) else { return .ignored }
        if !state.selecting { state.multi = [] }
        state.selection = feed[to].ref
        state.anchor = feed[to].ref
        reveal = feed[to].ref
        return .handled
    }

    /// Return opens the highlighted card, or ticks it while picking with Select.
    private func returnKey(_ feed: [FeedItem]) -> KeyPress.Result {
        guard !typing, openItem == nil, let item = feed.first(where: { $0.ref == state.selection }) else { return .ignored }
        if state.selecting { state.toggle(item) } else { state.open(item.ref) }
        return .handled
    }

    /// 1-9: that sector in the sidebar.
    private func sectorKey(_ press: KeyPress) -> KeyPress.Result {
        guard !typing, !inBin, openItem == nil, press.modifiers.isEmpty || press.modifiers == .numericPad, let n = Int(press.characters), n >= 1, n <= sectorRows.count else { return .ignored }
        openSector(sectorRows[n - 1].name)
        return .handled
    }

    /// Moves what's picked, open or highlighted to the Bin. False if there's nothing to move, or we're looking at the Bin.
    private func moveToBin(in feed: [FeedItem]) -> Bool {
        guard !inBin else { return false }
        if state.selecting {
            guard !state.picked.isEmpty else { return false }
            state.deletePicked(in: feed)
            return true
        }
        if !state.multi.isEmpty {
            state.clearMany(state.chosen(in: feed))
            return true
        }
        guard let ref = state.selection, openItem != nil || feed.contains(where: { $0.ref == ref }) else { return false }
        let next = neighbor(ref, feed)
        state.clear(ref, next: next)
        reveal = next
        return true
    }

    private func neighbor(_ ref: ItemRef, _ feed: [FeedItem]) -> ItemRef? { LibGrid.neighbor(of: ref, in: feed.map(\.ref)) }

    // MARK: An item's page

    /// The item `step` places along, or nil at either end.
    private func beside(_ ref: ItemRef, _ step: Int, _ feed: [FeedItem]) -> ItemRef? {
        guard let i = feed.firstIndex(where: { $0.ref == ref }), feed.indices.contains(i + step) else { return nil }
        return feed[i + step].ref
    }

    private func turnPage(_ step: Int, _ feed: [FeedItem]) {
        guard let ref = state.selection, let to = beside(ref, step, feed) else { return }
        state.open(to)
        reveal = to // so the grid is there when you go back
    }

    private func itemPage(_ ref: ItemRef, _ feed: [FeedItem]) -> some View {
        let next = neighbor(ref, feed)
        let nav = ItemNav(title: inBin ? "Bin" : state.sector ?? "All items",
                          onBack: { go { state.opened = false } },
                          onPrevious: beside(ref, -1, feed) == nil ? nil : { turnPage(-1, feed) },
                          onNext: beside(ref, 1, feed) == nil ? nil : { turnPage(1, feed) },
                          onLeaveText: { pageFocused = true })
        // Moved out of the sector you are sorting: the next one opens, as after a delete.
        let move: (String) -> Void = { sector in
            moveItems([ref], to: sector)
            guard let here = state.sector, sector != here else { return }
            if let next { state.open(next); reveal = next } else { state.selection = nil }
        }
        let clear = { state.clear(ref, next: next); reveal = next }
        return Group {
            if inBin {
                if let item = library.binItem(ref.id) {
                    BinDetail(nav: nav, item: item, daysLeft: library.daysLeft(item),
                              onRestore: { state.restore(ref, next: next) }, onForever: { deleteForever(ref, next: next) })
                }
            } else if ref.kind == .chat, let chat = library.chat(ref.id) {
                ChatDetail(nav: nav, chat: chat, moveRequest: state.moveRequest, onMove: move, onAsk: onAsk, onClear: clear)
            } else if ref.kind == .note, let note = library.notes.first(where: { $0.id == ref.id }) {
                NoteDetail(nav: nav, note: note, onAsk: onAsk, onClear: clear)
            } else if ref.kind == .screenshot, let shot = library.screenshot(ref.id) {
                ScreenshotDetail(nav: nav, shot: shot, moveRequest: state.moveRequest, onMove: move, onAskImage: onAskImage, onClear: clear)
            }
        }
    }
}

/// Press feedback: 0.97, like the rest of Merlin's buttons.
struct LibPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !LibMotion.reduce ? Motion.pressScale : 1)
            .animation(LibMotion.still ? nil : Motion.animation(Motion.small), value: configuration.isPressed)
    }
}

// MARK: - Sidebar rows

/// The soft fill behind the picked row. It's one view that slides from row to row (matchedGeometryEffect).
private struct SlidingFill: View {
    let ns: Namespace.ID
    var radius: CGFloat = Theme.Radius.control

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Ink.high)
            .matchedGeometryEffect(id: "selection", in: ns)
    }
}

/// One of the sidebar's own places: All items, the Bin, Settings.
struct NavRow: View {
    let symbol: String
    let activeSymbol: String
    let title: String
    var count = 0
    let active: Bool
    let ns: Namespace.ID
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: active ? activeSymbol : symbol).font(.system(size: 12)).frame(width: 18, height: 18)
                Text(title).font(.mUI.weight(active ? .medium : .regular))
                Spacer(minLength: 0)
                if let n = Theme.count(count) { Text(n).libCount(active ? Ink.onVariant : Ink.outline) }
            }
            .foregroundStyle(active || hover ? Ink.onSurface : Ink.onVariant)
            .padding(.horizontal, 10).frame(height: 30)
            .background {
                if active { SlidingFill(ns: ns) }
                else if hover { RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Ink.hover) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(LibPressStyle())
        .onHover { hover = $0 }
        .animation(LibMotion.hover, value: hover)
        .accessibilityLabel(count > 0 ? "\(title), \(count)" : title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct SectorRow: View {
    let name: String
    let count: Int
    let active: Bool
    let ns: Namespace.ID
    /// Only --uishots: draw the "something is being dropped here" state.
    var forcedTarget = false
    let onTap: () -> Void
    /// A drop landed here. True if something moved.
    let onDrop: () -> Bool
    @State private var hover = false
    @State private var targeted = false
    @State private var pulse = false

    var body: some View {
        let glow = targeted || forcedTarget
        Button(action: onTap) {
            HStack(spacing: 10) {
                sectorMark(name, active: active || hover || glow || pulse)
                    .scaleEffect(pulse && !LibMotion.reduce ? 0.55 : 1) // the "absorb" beat
                    .frame(width: 18)
                Text(name).font(.mUI.weight(active ? .medium : .regular))
                    .foregroundStyle(active || hover || glow ? Ink.onSurface : Ink.onVariant).lineLimit(1)
                Spacer(minLength: 0)
                if let n = Theme.count(count) {
                    Text(n).libCount(active ? Ink.onVariant : Ink.outline)
                        .contentTransition(.numericText())
                }
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background {
                if glow {
                    // The drop target: the accent wash inside an accent hairline.
                    RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Ink.wash)
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Ink.accent, lineWidth: 1))
                } else if active { SlidingFill(ns: ns) }
                else if hover { RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Ink.hover) }
            }
            .scaleEffect(glow && !LibMotion.reduce ? 1.02 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(LibPressStyle())
        .onHover { hover = $0 }
        .onDrop(of: [.plainText, .text], isTargeted: $targeted) { _ in
            let moved = onDrop()
            if moved {
                withAnimation(.spring(response: 0.18, dampingFraction: 0.6)) { pulse = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { pulse = false } }
            }
            return moved
        }
        .animation(LibMotion.hover, value: hover)
        .animation(LibMotion.small, value: glow)
        .animation(LibMotion.small, value: count)
        .accessibilityLabel("Sector \(name), \(count)")
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// The last row of the sectors: "New sector".
struct NewSectorRow: View {
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "plus").font(.system(size: 10, weight: .semibold)).frame(width: 18)
                Text("New sector").font(.mUI)
                Spacer(minLength: 0)
            }
            .foregroundStyle(hover ? Ink.onSurface : Ink.outline)
            .padding(.horizontal, 10).frame(height: 30)
            .rowHoverFill(hover)
        }
        .buttonStyle(LibPressStyle())
        .onHover { hover = $0 }
        .animation(LibMotion.hover, value: hover)
        .accessibilityLabel("New sector")
    }
}

// MARK: - Detail pieces

/// The way around an item page: back to the grid, and to the items either side of this one.
struct ItemNav {
    /// Where back goes: "All items", a sector, "Bin".
    var title: String
    var onBack: () -> Void
    /// Nil at the first and the last item.
    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?
    /// Esc in a text box on the page: the page takes the keyboard back (a second Esc then closes it).
    var onLeaveText: () -> Void = {}
}

/// The bar across the top of an item page: back, then the sector (click to move it) and the actions, then previous and next.
struct DetailHeader<Actions: View>: View {
    let nav: ItemNav
    let sector: String
    /// ⌘⇧M bumps this to open Move to….
    var moveRequest = 0
    /// nil when this can't be filed somewhere else (a note, a thing in the Bin).
    var onMove: ((String) -> Void)?
    @ViewBuilder var actions: Actions
    @State private var moveOpen = false
    @State private var pillHover = false
    @State private var backHover = false

    var body: some View {
        HStack(spacing: 8) {
            Button(action: nav.onBack) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                    Text(nav.title).font(.mUI.weight(.medium)).lineLimit(1)
                }
                .foregroundStyle(backHover ? Ink.onSurface : Ink.onVariant)
                .padding(.horizontal, 8).frame(height: 28)
                .rowHoverFill(backHover)
            }
            .buttonStyle(LibPressStyle())
            .onHover { backHover = $0 }
            .animation(LibMotion.hover, value: backHover)
            .help("Back to the grid (Esc)")
            .accessibilityLabel("Back to \(nav.title)")
            .probe("item-back")
            Spacer(minLength: 8)
            if onMove != nil {
                Button { moveOpen = true } label: { sectorName(chevron: true).pillLook(height: 28, hovering: pillHover) }
                    .buttonStyle(LibPressStyle())
                    .onHover { pillHover = $0 }
                    .help("Move to another sector (\(ShortcutCommand.libraryMove.hint))")
                    .accessibilityLabel("Sector \(sector). Move to another")
                    .popover(isPresented: $moveOpen, arrowEdge: .bottom) {
                        MovePicker(current: sector) { moveOpen = false; onMove?($0) }
                    }
            } else {
                sectorName(chevron: false).padding(.trailing, 4).accessibilityLabel("Sector \(sector)")
            }
            actions
            VLine().frame(height: 18).padding(.horizontal, 4)
            BarIconButton(symbol: "chevron.left", help: "Previous item (←)") { nav.onPrevious?() }.disabled(nav.onPrevious == nil)
            BarIconButton(symbol: "chevron.right", help: "Next item (→)") { nav.onNext?() }.disabled(nav.onNext == nil)
        }
        .padding(.leading, 16).padding(.trailing, 24)
        .frame(height: 60)
        .overlay(alignment: .bottom) { HLine() }
        .onChange(of: moveRequest) { _, _ in if onMove != nil { moveOpen = true } }
    }

    private func sectorName(chevron: Bool) -> some View {
        HStack(spacing: 6) {
            sectorMark(sector, active: moveOpen)
            Text(sector).font(.geist(12, .semibold)).foregroundStyle(Ink.onSurface).lineLimit(1).frame(maxWidth: 150).fixedSize()
            if chevron { Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.outline) }
        }
    }
}

/// One quiet line under an item's title: where it came from and when.
struct DetailMeta: View {
    let parts: [String]

    /// "Today 20:21", "Yesterday 09:05", "Mon 20:21", "12 Oct 20:21": one sans string.
    static func whenText(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let time = date.formatted(.dateTime.hour().minute())
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 99
        if days <= 0 { return "Today \(time)" }
        if days == 1 { return "Yesterday \(time)" }
        if days < 7 { return "\(date.formatted(.dateTime.weekday(.abbreviated))) \(time)" }
        return "\(date.formatted(.dateTime.day().month(.abbreviated))) \(time)"
    }

    var body: some View {
        Text(parts.filter { !$0.isEmpty }.joined(separator: " · "))
            .font(.geist(12, .medium)).foregroundStyle(Ink.outline).lineLimit(1)
            .padding(.top, -14) // close to the title it belongs to (the page's own gap is 20)
    }
}

/// The list of sectors you can file something under, with a box to start a new one.
struct MovePicker: View {
    let current: String?
    let onPick: (String) -> Void
    @State private var fresh = ""
    @FocusState private var typing: Bool

    var body: some View {
        let sectors = Library.shared.allSectors
        VStack(alignment: .leading, spacing: 2) {
            SectionLabel("Move to", count: sectors.count).padding(.horizontal, 10).padding(.bottom, 4)
            ForEach(Array(sectors.enumerated()), id: \.element) { i, s in
                MovePickerRow(name: s, current: s == current, number: i < 9 ? i + 1 : nil) { onPick(s) }
            }
            HLine().padding(.vertical, 4)
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.outline).frame(width: 18)
                TextField("New sector", text: $fresh)
                    .textFieldStyle(.plain).font(.mUI).focused($typing)
                    .onSubmit {
                        let t = fresh.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !t.isEmpty { onPick(t) }
                    }
            }
            .padding(.horizontal, 10).frame(height: 28)
            .libField(focused: typing)
        }
        .padding(8)
        .frame(width: 220)
        .background(Ink.solid)
        .presentationBackground(Ink.solid)
    }
}

private struct MovePickerRow: View {
    let name: String
    let current: Bool
    let number: Int?
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                sectorMark(name, active: hover)
                Text(name).font(.mUI).foregroundStyle(Ink.onSurface).lineLimit(1)
                Spacer(minLength: 0)
                if current { MerlinDoneBadge(on: true, size: 14, mark: Ink.solid) }
            }
            .padding(.horizontal, 10).frame(height: 28)
            .rowHoverFill(hover)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// An empty page: a glyph, one line saying what's so ("The Bin is empty"), a sentence of help, and what to do about it.
struct EmptyNote<Actions: View>: View {
    let text: String
    var line: String?
    /// A still icon. None: just the words.
    var symbol: String?
    /// What to do about it.
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 12) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 26, weight: .light)).foregroundStyle(Ink.onVariant)
                    .frame(width: 40, height: 40)
            }
            if let line { Text(line).font(.geist(14, .semibold)).foregroundStyle(Ink.onSurface) }
            Text(text).font(.mUI).foregroundStyle(Ink.onVariant).multilineTextAlignment(.center)
            HStack(spacing: 8) { actions }.padding(.top, 4)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A small round icon button with a tooltip, like the card's header buttons.
struct BarIconButton: View {
    let symbol: String
    let help: String
    var danger = false
    let action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12))
                .foregroundStyle(hover && enabled ? (danger ? Ink.error : Ink.onSurface) : Ink.onVariant)
                .roundOutline(size: 28, hovering: hover && enabled && !danger)
                .background(Circle().fill(hover && enabled && danger ? Ink.error.opacity(0.14) : .clear))
                .opacity(enabled ? 1 : 0.4)
        }
        .buttonStyle(LibPressStyle())
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// "Chat moved to the Bin · Undo".
struct UndoBar: View {
    let toast: LibraryState.Toast
    let onUndo: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Glyph(kind: .check, size: 14, color: Ink.onSurface)
            Text(toast.text).font(.mUI).foregroundStyle(Ink.onSurface).lineLimit(1)
            Spacer(minLength: 6)
            if !toast.undo.isEmpty {
                Button(action: onUndo) { Text("Undo").font(.mUI.weight(.semibold)).pillLook(height: 24) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Undo").probe("undo")
            }
            Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.onVariant).roundOutline(size: 22) }
                .buttonStyle(.plain).help("Dismiss").accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .boxed(Ink.solid, radius: Theme.Radius.container)
        .environment(\.colorScheme, .dark) // UndoToast shows it in its own panel
    }
}


/// A small rectangular tag.
struct Chip: View {
    let text: String

    var body: some View {
        Text(text).font(.geist(12, .semibold)).lineLimit(1)
            .foregroundStyle(Ink.onVariant)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .boxed(Ink.low, radius: Theme.Radius.chip)
    }
}

/// The highlighted passage: a quiet bar and the quote in Geist Italic.
struct Callout: View {
    let text: String

    var body: some View {
        QuoteMark(text: text, label: "Selection", animated: false, lines: 6)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The box along the bottom of a page: type something and it starts a chat about this page.
struct PromptBar: View {
    let placeholder: String
    var onLeave: () -> Void = {}
    let onSend: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    private var ready: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func send() {
        guard ready else { return }
        onSend(text.trimmingCharacters(in: .whitespacesAndNewlines))
        text = ""
    }

    var body: some View {
        HStack(spacing: 8) {
            TextField("", text: $text)
                .textFieldStyle(.plain).font(.mUI).foregroundStyle(Ink.onSurface)
                .quietPrompt(placeholder, shown: text.isEmpty, font: .mUI)
                .accessibilityLabel(placeholder)
                .focused($focused)
                .onSubmit(send)
                .onKeyPress(.escape) { focused = false; onLeave(); return .handled } // keeps what you typed
            Button(action: send) {
                CardSendFace(enabled: ready)
                    .animation(Motion.animation(Motion.quick), value: ready)
            }
            .buttonStyle(LibPressStyle()).disabled(!ready)
            .help("Starts a chat about this").accessibilityLabel("Send")
        }
        .padding(.leading, 16).padding([.trailing, .vertical], 5)
        .libField(focused: focused)
        .frame(maxWidth: 720) // the width of the text above it
        .padding(.horizontal, 24).padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) { HLine() }
    }
}

/// A page's centered column.
struct Page<Content: View>: View {
    var width: CGFloat = 720
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) { content }
                .frame(maxWidth: width, alignment: .leading)
                .padding(.horizontal, 24).padding(.vertical, 28)
                .frame(maxWidth: .infinity)
        }
    }
}


// MARK: - Details

/// One question and its answer: a mono "Q" in the margin, the question in medium, then the answer.
struct LibraryTurn: View {
    let question: String
    let answer: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            QuestionBubble(text: question).textSelection(.enabled) // the same two sides as in the chat itself
                .padding(.leading, 120)
                .frame(maxWidth: .infinity, alignment: .trailing)
            AnswerView(text: answer, streaming: false)
        }
    }
}

struct ChatDetail: View {
    let nav: ItemNav
    let chat: ChatRecord
    var moveRequest = 0
    let onMove: (String) -> Void
    let onAsk: (_ selection: String, _ prompt: String) -> Void
    let onClear: () -> Void
    @State private var name = ""
    @FocusState private var titleFocused: Bool

    /// Saves what's typed as the chat's name (and stops Merlin renaming it), if it's really different.
    private func commitName() {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t != chat.title else { name = chat.title; return }
        Library.shared.rename(chat.id, to: t)
    }

    var body: some View {
        VStack(spacing: 0) {
            DetailHeader(nav: nav, sector: chat.sector, moveRequest: moveRequest, onMove: onMove) {
                BarIconButton(symbol: chat.starred ? "bookmark.fill" : "bookmark", help: chat.starred ? "Remove the bookmark" : "Bookmark: keep on top, safe from delete") {
                    Library.shared.setStarred(chat.id, !chat.starred)
                }
                Menu {
                    // Also here, so they stay in reach when the buttons under a long chat are scrolled away.
                    Button("Copy") { copy() }
                    Button("Copy for Claude") { copyForClaude() }
                    Divider()
                    if chat.starred {
                        Button("Remove the bookmark to delete") { Library.shared.setStarred(chat.id, false) }
                    } else {
                        Button("Move to Bin", role: .destructive, action: onClear)
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.onVariant)
                        .roundOutline(size: 28) // the whole circle opens the menu
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("More").accessibilityLabel("More")
            }
            Page {
                HStack(spacing: 8) {
                    TextField("Title", text: $name)
                        .textFieldStyle(.plain).font(.mHeading).foregroundStyle(Ink.onSurface)
                        .focused($titleFocused)
                        .onSubmit { commitName() }
                        .onKeyPress(.escape) { name = chat.title; titleFocused = false; nav.onLeaveText(); return .handled }
                        .onChange(of: titleFocused) { _, focused in if !focused { commitName() } }
                    if chat.titleLocked {
                        Button { Library.shared.unlockTitle(chat.id) } label: {
                            Image(systemName: "lock.fill").font(.mMeta).foregroundStyle(Ink.outline)
                        }
                        .buttonStyle(.plain)
                        .help("You named this chat, so \(AppName.shown) won't rename it. Click to let \(AppName.shown) name it again.")
                        .accessibilityLabel("Let \(AppName.shown) name it again")
                    }
                }
                DetailMeta(parts: [chat.app, DetailMeta.whenText(chat.created)])
                if !chat.quote.isEmpty { Callout(text: chat.quote) }
                ForEach(Array(chat.turns.enumerated()), id: \.offset) { _, turn in
                    LibraryTurn(question: turn.question, answer: turn.answer)
                }
                HStack(spacing: 16) { // quiet inline actions, like the card's Go deeper / Keep
                    Button { copy() } label: {
                        Label("Copy", systemImage: "doc.on.doc").frame(height: 24).contentShape(Rectangle())
                    }.buttonStyle(LibPressStyle())
                    Button { copyForClaude() } label: {
                        Label("Copy for Claude", systemImage: "sparkles").frame(height: 24).contentShape(Rectangle())
                    }.buttonStyle(LibPressStyle()).help("Copies the whole chat as clean Markdown, ready to paste into Claude")
                }
                .font(.geist(12, .semibold)).foregroundStyle(Ink.onVariant)
                if !chat.quizzes.isEmpty {
                    HLine()
                    ForEach(Array(chat.quizzes.enumerated()), id: \.offset) { _, q in
                        Label("\(q.title): \(q.correct) of \(q.total) right · \(q.date.formatted(.dateTime.day().month(.abbreviated)))",
                              systemImage: "questionmark.circle").font(.geist(12, .medium)).foregroundStyle(Ink.onVariant)
                    }
                }
            }
            PromptBar(placeholder: "Ask about this chat…", onLeave: nav.onLeaveText) { onAsk(digest, $0) }
        }
        .onAppear { name = chat.title }
        .onDisappear { commitName() } // leaving the page by its back button keeps what you typed
        .onChange(of: chat.title) { _, new in if !titleFocused { name = new } }
        .onChange(of: chat.id) { _, _ in name = chat.title }
    }

    /// A short version of the chat to ask about in a fresh chat (so it costs one small call).
    private var digest: String {
        let text = chat.turns.map { "Q: \($0.question)\nA: \(Answer.plainText($0.answer))" }.joined(separator: "\n\n")
        return "\(chat.title)\n\n" + String(text.prefix(3500))
    }

    private func copyForClaude() {
        var md = "# \(chat.title)\n\n**Sector:** \(chat.sector)  \n**Date:** \(chat.created.formatted(date: .abbreviated, time: .shortened))\n"
        if !chat.quote.isEmpty { md += "\n> " + chat.quote.replacingOccurrences(of: "\n", with: "\n> ") + "\n" }
        for t in chat.turns { md += "\n## Q: \(t.question)\n\n\(Answer.plainText(t.answer))\n" }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(md, forType: .string)
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("# \(chat.title)\n\n" + chat.transcript, forType: .string)
    }
}

struct NoteDetail: View {
    let nav: ItemNav
    let note: Note
    let onAsk: (_ selection: String, _ prompt: String) -> Void
    let onClear: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            DetailHeader(nav: nav, sector: note.sector) {
                BarIconButton(symbol: "doc.on.doc", help: "Copy as Markdown") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Notebook.markdown(note), forType: .string)
                }
                BarIconButton(symbol: "trash", help: "Move to Bin (\(ShortcutCommand.libraryBin.hint))", danger: true, action: onClear)
            }
            Page {
                Text(note.question).font(.mHeading).foregroundStyle(Ink.onSurface).textSelection(.enabled)
                DetailMeta(parts: [note.app, DetailMeta.whenText(note.created)])
                if !note.quote.isEmpty { Callout(text: note.quote) }
                if note.kind == .missed { Chip(text: "Missed in a quiz") }
                AnswerView(text: note.shown, streaming: false)
            }
            PromptBar(placeholder: "Ask about this note…", onLeave: nav.onLeaveText) { onAsk("\(note.question)\n\n\(String(Drawing.withoutPictures(note.text).prefix(3500)))", $0) }
        }
    }
}

// MARK: - Screenshots

struct ScreenshotDetail: View {
    let nav: ItemNav
    let shot: ScreenshotRecord
    var moveRequest = 0
    let onMove: (String) -> Void
    let onAskImage: (_ jpeg: Data, _ appName: String) -> Void
    let onClear: () -> Void
    @State private var name = ""
    @State private var relabeling = false
    @State private var note: String?
    @FocusState private var titleFocused: Bool

    private var url: URL { Library.shared.imageURL(for: shot) }

    private func commitName() {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t != shot.title else { name = shot.title; return }
        Library.shared.rename(screenshot: shot.id, to: t)
    }

    var body: some View {
        VStack(spacing: 0) {
            DetailHeader(nav: nav, sector: shot.sector, moveRequest: moveRequest, onMove: onMove) {
                BarIconButton(symbol: "doc.on.doc", help: "Copy the picture") { copyImage() }
                BarIconButton(symbol: "folder", help: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                BarIconButton(symbol: "tag", help: "Re-label: Claude names it (about 400 tokens)") { if !relabeling { relabel() } }
                BarIconButton(symbol: "trash", help: "Move to Bin (\(ShortcutCommand.libraryBin.hint))", danger: true, action: onClear)
            }
            Page(width: 960) { // wider than text: the picture is the point
                HStack(spacing: 8) {
                    TextField("Label", text: $name)
                        .textFieldStyle(.plain).font(.mHeading).foregroundStyle(Ink.onSurface)
                        .focused($titleFocused)
                        .onSubmit { commitName() }
                        .onKeyPress(.escape) { name = shot.title; titleFocused = false; nav.onLeaveText(); return .handled }
                        .onChange(of: titleFocused) { _, focused in if !focused { commitName() } }
                    if shot.titleLocked {
                        Button { Library.shared.unlockTitle(screenshot: shot.id) } label: {
                            Image(systemName: "lock.fill").font(.mMeta).foregroundStyle(Ink.outline)
                        }
                        .buttonStyle(.plain)
                        .help("You named this screenshot, so \(AppName.shown) won't relabel it. Click to let \(AppName.shown) label it again.")
                        .accessibilityLabel("Let \(AppName.shown) label it again")
                    }
                    Button { ask() } label: { Text("Ask \(AppName.shown)").primaryButtonLook(height: 28) }
                        .buttonStyle(LibPressStyle()).help("Start a chat about it (it's sent to Claude)")
                }
                DetailMeta(parts: [shot.app, DetailMeta.whenText(shot.created), shot.sourceLabel, shot.width > 0 ? "\(shot.width)×\(shot.height)" : ""])
                if !shot.windowTitle.isEmpty, shot.windowTitle != shot.title {
                    Text(shot.windowTitle).font(.mUI).foregroundStyle(Ink.onVariant)
                }
                if let image = NSImage(contentsOf: url) {
                    Image(nsImage: image).resizable().scaledToFit()
                        .frame(maxWidth: shot.width > 0 ? CGFloat(shot.width) : .infinity) // a small snip isn't blown up
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Ink.edge, lineWidth: 1))
                } else {
                    Label("The picture is missing.", systemImage: "exclamationmark.triangle").foregroundStyle(Ink.outline)
                }
                if !shot.text.isEmpty {
                    DisclosureGroup("Text found in it") {
                        Text(shot.text).font(.mUI).foregroundStyle(Ink.onVariant).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
                    }
                    .foregroundStyle(Ink.onVariant)
                }
                if let note { Text(note).font(.geist(12, .medium)).foregroundStyle(Ink.outline) }
            }
        }
        .onAppear { name = shot.title }
        .onDisappear { commitName() }
        .onChange(of: shot.title) { _, new in if !titleFocused { name = new } }
    }

    private func copyImage() {
        guard let image = NSImage(contentsOf: url) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
    }

    /// A chat about it, sized for Claude like a snip is.
    private func ask() {
        guard let data = try? Data(contentsOf: url), let jpeg = Snipper.downscaledJPEG(data) else { return }
        onAskImage(jpeg, shot.app.isEmpty ? "your screen" : shot.app)
    }

    private func relabel() {
        relabeling = true
        note = nil
        ScreenshotInbox.shared.relabel(shot.id) { tokens in
            relabeling = false
            note = tokens > 0 ? "Claude used about \(tokens) tokens to label it." : nil
        }
    }
}

// MARK: - The Bin's page

/// A deleted thing, read-only, with the two things you can do: put it back, or delete it for good.
struct BinDetail: View {
    let nav: ItemNav
    let item: BinItem
    let daysLeft: Int
    let onRestore: () -> Void
    let onForever: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            DetailHeader(nav: nav, sector: item.sector) {
                Button(action: onRestore) {
                    Label("Restore", systemImage: "arrow.uturn.backward").secondaryButtonLook(height: 28)
                }
                .buttonStyle(LibPressStyle()).help("Put it back where it was")
                .accessibilityLabel("Restore")
                BarIconButton(symbol: "xmark.bin", help: "Delete forever", danger: true, action: onForever)
            }
            Page {
                HStack(spacing: 10) {
                    Glyph(kind: .emptyVoid, size: 18, color: Ink.onVariant)
                    Text("Deleted \(item.deleted.formatted(.relative(presentation: .named))). \(daysLeft == Int.max ? "It stays until you empty the Bin" : "It's deleted for good in \(daysLeft) day\(daysLeft == 1 ? "" : "s")"), unless you restore it.")
                        .font(.mUI).foregroundStyle(Ink.onVariant)
                    Spacer(minLength: 0)
                }
                .padding(12)
                .boxed(Ink.low, radius: Theme.Radius.container)
                preview
            }
        }
    }

    @ViewBuilder
    private var preview: some View {
        switch item.kind {
        case .chat:
            if let chat = item.chat {
                Text(chat.title).font(.mHeading).foregroundStyle(Ink.onSurface)
                DetailMeta(parts: [chat.app, DetailMeta.whenText(item.made)])
                if !chat.quote.isEmpty { Callout(text: chat.quote) }
                ForEach(Array(chat.turns.enumerated()), id: \.offset) { _, turn in
                    LibraryTurn(question: turn.question, answer: turn.answer)
                }
            }
        case .note:
            if let note = item.note {
                Text(note.question).font(.mHeading).foregroundStyle(Ink.onSurface)
                DetailMeta(parts: [note.app, DetailMeta.whenText(item.made)])
                if !note.quote.isEmpty { Callout(text: note.quote) }
                AnswerView(text: note.shown, streaming: false)
            }
        case .screenshot:
            if let shot = item.screenshot {
                Text(shot.title).font(.mHeading).foregroundStyle(Ink.onSurface)
                DetailMeta(parts: [shot.app, DetailMeta.whenText(item.made)])
                if let image = NSImage(contentsOf: Library.shared.imageURL(for: shot)) {
                    Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Ink.edge, lineWidth: 1))
                }
                if !shot.text.isEmpty {
                    Text(shot.text).font(.mUI).foregroundStyle(Ink.onVariant).textSelection(.enabled)
                }
            }
        }
    }
}

private extension View {
    /// A text box's hint in quiet grey (the system draws its own in the colour of typed text on this card).
    func quietPrompt(_ text: String, shown: Bool, font: Font) -> some View {
        overlay(alignment: .leading) {
            if shown { Text(text).font(font).foregroundStyle(Ink.outline).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true) }
        }
    }

    /// A list row's hover highlight; the whole row stays clickable, not just its text.
    func rowHoverFill(_ hover: Bool) -> some View {
        background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(hover ? Ink.hover : .clear))
            .contentShape(Rectangle())
    }
}
