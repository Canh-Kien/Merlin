import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Hooks

/// Seams other parts of the app fill in. The sector editor lives inside this page (the Sectors section), so the app points
/// `openSectorEditor` at "open settings on Sectors" at launch (see `AppDelegate`). The page itself lives inside the Library
/// window, in the Library's place (see `LibraryShell` and `LibraryWindow.showSettings`).
enum LibrarySettingsHooks {
    static var openSectorEditor: (() -> Void)?
    /// How many sectors are in use (replaced in shots and tests).
    static var sectorCount: () -> Int = { Library.shared.usedSectors.count }
}

// The page wears the chat card's look (CardStyle.swift): clear panes over the window's tint, card fills, pills and capsules.
// It is dark in light mode too; pictures wrap it in `libraryLook` (see renderShots).

extension Notification.Name {
    /// Tests only: asks the page to "find" a setting, or its Shortcuts section to "jump" to a row or start "record"ing one, as a click would.
    static let merlinShortcutsPage = Notification.Name("merlin.shortcuts.page")
}

private struct LSActiveKey: EnvironmentKey { static let defaultValue = true }
private struct LSMarkedKey: EnvironmentKey { static let defaultValue: String? = nil }

extension EnvironmentValues {
    /// False while the page is kept hidden behind the Library: nothing on it may keep listening to the keyboard then.
    fileprivate var lsActive: Bool {
        get { self[LSActiveKey.self] }
        set { self[LSActiveKey.self] = newValue }
    }
    /// The setting "Find a setting" just opened: its row is lit for a moment.
    fileprivate var lsMarked: String? {
        get { self[LSMarkedKey.self] }
        set { self[LSMarkedKey.self] = newValue }
    }
}

private func lsMono(_ size: CGFloat = 12, _ weight: Font.Weight = .regular) -> Font { .geistMono(size, weight).monospacedDigit() }

// MARK: - Data

/// Everything the page reads, gathered in one value so pictures can use made-up data.
struct LibrarySettingsData {
    var entries: [UsageLog.Entry] = []
    var storage = LibraryUsage.StorageReport()
    var sectorCount = 0
    var folder = ""
    var now = Date()

    static func live() -> LibrarySettingsData {
        let lib = Library.shared
        return LibrarySettingsData(entries: UsageLog.load(), storage: LibraryUsage.storage(of: lib),
                                   sectorCount: LibrarySettingsHooks.sectorCount(), folder: lib.directory.path)
    }
}

// MARK: - View

struct LibrarySettingsView: View {
    enum Section: String, CaseIterable, Identifiable {
        case general, appearance, rules, shortcuts, usage, storage, sectors, privacy
        var id: String { rawValue }
        var title: String {
            switch self {
            case .general: return "General"
            case .appearance: return "Appearance"
            case .rules: return "Answers"
            case .shortcuts: return "Shortcuts"
            case .usage: return "Usage"
            case .storage, .privacy: return "Storage & privacy"
            case .sectors: return "Sectors"
            }
        }
        /// The page a section lands on: Privacy is part of Storage & privacy.
        var shown: Section { self == .privacy ? .storage : self }
    }

    /// The sidebar, in order.
    static let sidebarGroups: [(title: String, sections: [Section])] = [
        (AppName.shown, [.general, .appearance, .rules, .shortcuts]),
        ("Library", [.sectors, .storage, .usage]),
    ]

    /// The section showing. Inside the Library window it lives in `LibraryState` (passed as `sectionBinding`); pictures keep their own.
    @State private var ownSection: Section
    private var sectionBinding: Binding<Section>?
    private var section: Section {
        get { (sectionBinding?.wrappedValue ?? ownSection).shown }
        nonmutating set { if let sectionBinding { sectionBinding.wrappedValue = newValue } else { ownSection = newValue } }
    }
    @State var data: LibrarySettingsData
    /// The numbers this opening started with, and a count bumped on each opening (the page is kept between openings).
    private let openedWith: LibrarySettingsData?
    private let opens: Int
    /// Inside the Library window: the "‹ Library" button at the top left (also Esc and ⌘[, handled by the window).
    var onBack: (() -> Void)?
    private var embedded: Bool { onBack != nil }
    /// False while the page is hidden behind the Library (it then skips re-reading usage and storage on every library change).
    var active = true
    /// The sectors the Sectors section edits (a throwaway one in pictures).
    var sectorStore: SectorStore = .shared
    var shot = false
    /// Where the Answers section reads and writes. Pictures pass a throwaway store, so your own text never lands in one.
    var answersStore: UserDefaults = .standard

    /// A new accent redraws the page's contents (not the page itself, so the open section and its data stay).
    @ObservedObject private var themeStore = ThemeStore.shared

    @AppStorage("model") private var model = ModelChoice.sonnet.rawValue
    @AppStorage("chatEffort") private var effort = ChatEffort.usual.rawValue
    @AppStorage("askStyle") private var askStyle = AskStyle.box.rawValue
    @AppStorage("saveHistory") private var saveHistory = true
    @AppStorage("nameChatsOnClose") private var nameOnClose = true
    @AppStorage("deleteChatOnClose") private var deleteOnClose = false
    @AppStorage("libraryDefaultView") private var defaultView = LibraryDefaultView.desk.rawValue
    @AppStorage("libraryRowDensity") private var density = LibraryRowDensity.comfortable.rawValue
    @AppStorage("libraryShowPreviews") private var previews = false
    @AppStorage("binAutoEmptyDays") private var binDays = 30
    @AppStorage("screenshotRetentionDays") private var shotDays = 0

    /// "Find a setting": what is typed, and the row it opened.
    @State private var query: String
    @State private var marked: String?
    @FocusState private var searchFocused: Bool
    @State private var confirmingBin = false
    @State private var confirmingDelete = false
    @State private var typed = ""
    @FocusState private var deleteFocused: Bool
    @State private var message = ""

    init(section: Section = .general, data: LibrarySettingsData? = nil, sectorStore: SectorStore = .shared, shot: Bool = false, dark: Bool = false,
         answersStore: UserDefaults = .standard, sectionBinding: Binding<Section>? = nil, opens: Int = 0, onBack: (() -> Void)? = nil,
         active: Bool = true, query: String = "") {
        _ownSection = State(initialValue: sectionBinding?.wrappedValue ?? section)
        _query = State(initialValue: query)
        self.sectionBinding = sectionBinding
        self.openedWith = data
        self.opens = opens
        self.onBack = onBack
        self.active = active
        self.answersStore = answersStore
        self.sectorStore = sectorStore
        _data = State(initialValue: data ?? LibrarySettingsData.live())
        self.shot = shot
    }

    private var smallSpring: Animation? { Motion.still ? nil : Motion.animation(Motion.snappy) }
    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            sidebar()
            Rectangle().fill(Theme.cardBorder.color).frame(width: 1).frame(maxHeight: .infinity)
            pane()
        }
        .id(themeStore.revision)
        .frame(minWidth: embedded ? nil : 760, minHeight: embedded ? nil : (shot ? 560 : 460))
        .environment(\.lsActive, active && !searchFocused) // typing in the search ends the recording of a shortcut, which would eat the keys
        .environment(\.lsMarked, marked)
        .preferredColorScheme(shot ? .dark : nil) // the card's look is dark in both modes
        // Only while showing: the page is kept hidden behind the Library between openings, and each opening brings fresh numbers.
        .onReceive(NotificationCenter.default.publisher(for: Library.changed)) { _ in if !shot && active { refresh() } }
        .onChange(of: opens) { _, _ in
            if let openedWith { data = openedWith } // opened again: today's numbers
            leaveSearch()
        }
        .onChange(of: section) { _, _ in query = "" } // a deep link shows its section, not an old search
        .onChange(of: active) { _, on in if !on { leaveSearch() } }
        .onReceive(NotificationCenter.default.publisher(for: .merlinShortcutsPage)) { n in
            // Tests only: the same call a click on a search result makes.
            if let id = n.userInfo?["find"] as? String, let entry = SettingsIndex.all.first(where: { $0.id == id }) { open(entry) }
        }
    }

    private func leaveSearch() {
        query = ""
        marked = nil
        searchFocused = false
    }

    private func refresh() {
        // Library is main-thread only, so the numbers are gathered here; the usage log is read in the background.
        let lib = Library.shared
        let storage = LibraryUsage.storage(of: lib)
        let count = LibrarySettingsHooks.sectorCount()
        let folder = lib.directory.path
        DispatchQueue.global(qos: .utility).async {
            let fresh = LibrarySettingsData(entries: UsageLog.load(), storage: storage, sectorCount: count, folder: folder)
            DispatchQueue.main.async { data = fresh }
        }
    }

    // MARK: Sidebar

    // (No scroll view here: it is short enough for the smallest window, and the page's own is the only one.)
    private func sidebar() -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let onBack {
                Color.clear.frame(height: 34) // the window's close, minimize and zoom buttons
                LSBackButton(action: onBack).probe("settings-back").padding(.bottom, 6)
            }
            searchField()
            ForEach(Self.sidebarGroups, id: \.title) { group in
                Text(group.title).mLabelStyle()
                    .padding(.horizontal, 10).padding(.top, 16).padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
                ForEach(group.sections) { s in sidebarRow(s) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.top, embedded ? 0 : 24).padding(.bottom, 16)
        .frame(width: 208)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.cardHover.color)
    }

    private func sidebarRow(_ s: Section) -> some View {
        let on = s == section && !searching
        return Button {
            query = ""
            marked = nil
            section = s
        } label: {
            Text(s.title).font(.geist(13, on ? .medium : .regular))
                .foregroundStyle(on ? Theme.ink.color : Theme.inkSecondary.color)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).frame(height: 28)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                    .fill(on ? Theme.cardSelected.color : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(LSPressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func searchField() -> some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.geist(11)).foregroundStyle(Theme.inkSecondary.color)
                .accessibilityHidden(true)
            TextField("", text: $query, prompt: Text("Find a setting").foregroundStyle(Theme.inkTertiary.color))
                .textFieldStyle(.plain).font(.geist(12)).foregroundStyle(Theme.ink.color)
                .focused($searchFocused)
                .onSubmit { if let first = SettingsIndex.search(query).first { open(first) } }
                .onKeyPress(.escape) {
                    guard !query.isEmpty else { return .ignored } // empty: Esc goes back to the Library, as everywhere
                    query = ""
                    return .handled
                }
                .accessibilityLabel("Find a setting")
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark").font(.geist(10, .medium)).foregroundStyle(Theme.inkSecondary.color)
                        .frame(width: 18, height: 18).contentShape(Rectangle())
                }
                .buttonStyle(LSPressStyle())
                .help("Clear the search")
                .accessibilityLabel("Clear the search")
            }
        }
        .padding(.leading, 10).padding(.trailing, 6).frame(height: 30)
        .composerPill(focused: searchFocused)
    }

    private func open(_ entry: SettingEntry) {
        section = entry.section
        query = ""
        searchFocused = false
        marked = entry.id
    }

    // MARK: Pane

    @ViewBuilder
    private func pane() -> some View {
        Group {
            if searching {
                scrolling { results() }
            } else if section == .sectors {
                // The editor brings its own header and scrolling; it only gets the same centred column.
                SectorEditorView(store: sectorStore)
                    .frame(maxWidth: Self.columnWidth + 32).padding(.horizontal, 16).padding(.top, 18)
                    .frame(maxWidth: .infinity)
            } else {
                scrolling { page() }.id(section) // a new section starts at its top
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipped()
    }

    /// How wide the settings get. In the window's usual size they fill the page, with 32 pt on each side.
    static let columnWidth: CGFloat = 820

    /// The centred column, scrolling, and bringing the row "Find a setting" opened into view.
    private func scrolling<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let column = content()
            .frame(maxWidth: Self.columnWidth, alignment: .leading)
            .padding(32)
            .frame(maxWidth: .infinity)
        return ScrollViewReader { proxy in
            Group {
                if shot && !embedded {
                    column
                } else { // (pictures of the page inside the window scroll too: the page must stay as tall as the window)
                    ScrollView { column }
                }
            }
            .task(id: marked) {
                guard let id = marked, !searching else { return }
                try? await Task.sleep(nanoseconds: 60_000_000) // the new section has to be laid out first
                guard !Task.isCancelled else { return }
                proxy.scrollTo(id, anchor: .center)
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(LibMotion.small) { marked = nil }
            }
        }
    }

    private func pageTitle(_ text: String) -> some View {
        Text(text).mDisplayStyle().foregroundStyle(Theme.ink.color).frame(minHeight: 34, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    private func page() -> some View {
        VStack(alignment: .leading, spacing: 24) {
            pageTitle(section.title)
            switch section {
            case .general: general()
            case .appearance: LSAppearance()
            case .rules: LSRules(store: answersStore)
            case .shortcuts: LSShortcuts()
            case .usage: usage()
            case .storage, .privacy: storage()
            case .sectors: EmptyView()
            }
        }
    }

    private func results() -> some View {
        let found = SettingsIndex.search(query)
        return VStack(alignment: .leading, spacing: 24) {
            pageTitle("Search")
            if found.isEmpty {
                Text("No setting matches that.").font(.geist(13)).foregroundStyle(Theme.inkSecondary.color)
            } else {
                LSGroup {
                    ForEach(Array(found.enumerated()), id: \.element.id) { i, entry in
                        LSResultRow(entry: entry, first: i == 0) { open(entry) }
                    }
                }
            }
        }
    }

    // MARK: General

    private func general() -> some View {
        VStack(alignment: .leading, spacing: 24) {
            LSGroup("New chats") {
                LSRow("model", "Haiku is the fastest, Opus the strongest. Study tools pick their own.") {
                    LSChoice(options: ModelChoice.inOrder.map { ($0.rawValue, $0.title) }, selection: $model, width: 290)
                }
                LSRow("chatEffort", "More effort thinks longer and uses more of your Claude limit.") {
                    LSChoice(options: ChatEffort.allCases.map { ($0.rawValue, $0.title) }, selection: $effort, width: 290)
                }
                LSRow("askStyle", "The logo is smaller. Click it to open the question box.") {
                    LSChoice(options: AskStyle.allCases.map { ($0.rawValue, $0.title) }, selection: $askStyle, width: 290)
                }
            }
            LSGroup("History") {
                LSRow("saveHistory", "Keep chats in the Library. Off: nothing is kept after a chat closes.") {
                    LSSwitch("Save history", isOn: $saveHistory)
                }
                LSRow("nameChatsOnClose", "Claude gives a longer chat a better title and sector. A small call.") {
                    LSSwitch("Name chats when they close", isOn: $nameOnClose)
                }
                LSRow("deleteChatOnClose", "× on a chat moves it to the Bin, with Undo. Bookmarked chats stay.") {
                    LSSwitch("Delete chat when I close it", isOn: $deleteOnClose)
                }
            }
            LSGroup("Library") {
                LSRow("libraryDefaultView", "What you see when the Library opens.") {
                    LSChoice(options: [(LibraryDefaultView.all.rawValue, "All items"),
                                       (LibraryDefaultView.last.rawValue, LibraryDefaultView.last.title)],
                             selection: Binding(get: { SettingsIndex.openOn(defaultView) }, set: { defaultView = $0 }), width: 210)
                }
                LSRow("libraryRowDensity", "How big the cards are.") {
                    LSChoice(options: LibraryRowDensity.allCases.map { ($0.rawValue, $0.title) }, selection: $density, width: 210)
                }
                LSRow("libraryShowPreviews", "A line of the answer under each title.") {
                    LSSwitch("Show previews", isOn: $previews)
                }
            }
        }
    }

    // MARK: Usage

    private func usage() -> some View {
        let periods = LibraryUsage.periods(data.entries, now: data.now)
        let days = LibraryUsage.daily(data.entries, days: 14, now: data.now)
        let monthStart = LibraryUsage.monthStart(data.now)
        let split = LibraryUsage.split(data.entries, from: monthStart)
        let local = LibraryUsage.localSavings(data.entries, from: monthStart)
        return VStack(alignment: .leading, spacing: 24) {
            LSBlock("Totals", note: "\(AppName.shown)'s own calls only. Cost is at API prices; a Claude plan does not bill per token.") {
                HStack(alignment: .top, spacing: 12) {
                    LSPeriodCard(title: "This week", totals: periods.week)
                    LSPeriodCard(title: "This month", totals: periods.month)
                }
            }
            .modifier(LSMark("usagePeriods"))

            LSBlock("Tokens per day, last 14 days") {
                LSBarChart(days: days).padding(16).lsCard()
            }
            .modifier(LSMark("usageDays"))

            LSBlock("This month: chats and upkeep", note: "Upkeep is naming, filing and sector descriptions.") {
            VStack(alignment: .leading, spacing: 14) {
                LSSplitBar(answers: split.answers.tokens, upkeep: split.housekeeping.tokens)
                HStack(alignment: .top, spacing: 12) {
                    LSSplitLegend(color: Theme.ink.color, title: "Your chats", totals: split.answers,
                                  note: "\(split.answers.calls) answers")
                    LSSplitLegend(color: Theme.inkTertiary.color, title: "Library upkeep", totals: split.housekeeping,
                                  note: "\(split.housekeeping.calls) small calls")
                }
            }
            .padding(16).lsCard()
            }
            .modifier(LSMark("usageSplit"))

            if local.answers > 0 || local.saved > 0 {
                LSGroup("Tokens saved") {
                    if local.answers > 0 {
                        LSRow(title: "Answered on this Mac", "By the Local mode of an older version.") { LSNumber("\(local.answers)") }
                    }
                    LSRow(title: "Estimated tokens saved", "An estimate: about \(local.percent)% of this month's answers.") {
                        LSNumber(LibraryUsage.compact(local.saved))
                    }
                }
            }
        }
    }

    // MARK: Storage & privacy

    private func storage() -> some View {
        let bin = data.storage[.bin]
        let binItems = data.storage.binItems
        let notes = "Documents/\(Notebook.folder.lastPathComponent)"
        return VStack(alignment: .leading, spacing: 24) {
            LSGroup("Clean up") {
                LSRow("screenshotDays", "Older ones are deleted for good. Chats stay.") {
                    LSChoice(options: [("30", "30 days"), ("90", "90 days"), ("365", "1 year"), ("0", "Forever")],
                             selection: Binding(get: { String(shotDays) }, set: { shotDays = Int($0) ?? 0 }), width: 290)
                }
                LSRow("binDays", "Deleted things wait in the Bin this long.") {
                    LSChoice(options: [("7", "7 days"), ("30", "30 days"), ("90", "90 days"), ("0", "Never")],
                             selection: Binding(get: { String(binDays) }, set: { binDays = Int($0) ?? 30 }), width: 290)
                }
            }
            LSGroup("On this Mac") {
                LSStorageUse(report: data.storage)
                LSRow("folder", data.folder.isEmpty ? "Chats and notes, as small JSON files." : abbreviated(data.folder)) {
                    LSButton("Reveal") { NSWorkspace.shared.open(Library.shared.directory) }
                }
                LSRow("openBin", "See and restore what you deleted.") {
                    LSButton("Open Bin") { LibraryWindow.shared.show(mode: .bin) }
                }
                if confirmingBin {
                    LSRow(title: "Empty the Bin?", "\(binItems) \(binItems == 1 ? "item goes" : "items go") for good. This can't be undone.") {
                        HStack(spacing: 8) {
                            LSButton("Cancel") { withAnimation(smallSpring) { confirmingBin = false } }
                            LSButton("Empty Bin", role: .destructive) {
                                Library.shared.emptyBin()
                                withAnimation(smallSpring) { confirmingBin = false }
                                refresh()
                            }
                        }
                    }
                    .transition(.opacity)
                } else {
                    LSRow("emptyBin", binItems == 0 ? "The Bin is empty." : "Deletes it all for good (\(LibraryUsage.bytes(bin.bytes))).") {
                        LSButton("Empty Bin…", enabled: binItems > 0) { withAnimation(smallSpring) { confirmingBin = true } }
                    }
                    .transition(.opacity)
                }
            }
            LSGroup("Your data") {
                LSRow("stored", "Chats, notes, screenshots and the Bin. A usage count holds none of your text.") { EmptyView() }
                LSRow("leaves", "To Claude: what you highlight and the text around it, the app's name, what you type or attach, your Answers text, chats that get a name, and your screen when Screen Context is on. \(AppName.shown) has no server.") { EmptyView() }
                LSRow("markdown", "Kept notes are also written to \(notes). Those files are yours.") { EmptyView() }
                LSRow("export", "Every chat and note, to a file you choose.") {
                    HStack(spacing: 8) {
                        LSButton("JSON…") { exportLibrary(zip: false) }
                        LSButton("Zip…") { exportLibrary(zip: true) }
                    }
                }
            }
            if !message.isEmpty {
                Text(message).font(.geist(12)).foregroundStyle(Theme.inkSecondary.color)
            }
            LSGroup {
                if confirmingDelete {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Delete everything").font(.geist(13, .medium)).foregroundStyle(Theme.alert.color)
                        Text("This removes every chat, note, screenshot, the Bin and the usage count. Markdown copies in Documents/\(Notebook.folder.lastPathComponent) stay. It can't be undone. Type DELETE to confirm.")
                            .font(.geist(12)).foregroundStyle(Theme.inkSecondary.color).lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            TextField("DELETE", text: $typed)
                                .textFieldStyle(.plain).font(.geist(13)).foregroundStyle(Theme.ink.color)
                                .focused($deleteFocused)
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .composerPill(focused: deleteFocused)
                                .frame(width: 150)
                            LSButton("Cancel") { withAnimation(smallSpring) { confirmingDelete = false; typed = "" } }
                            LSButton("Delete everything", role: .destructive, enabled: typed == "DELETE") { deleteEverything() }
                        }
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
                } else {
                    LSRow("deleteAll", "Every chat (bookmarked too), note, screenshot, the Bin and the usage count.") {
                        LSButton("Delete everything…", role: .destructive) { withAnimation(smallSpring) { confirmingDelete = true } }
                    }
                    .transition(.opacity)
                }
            }
            .padding(.top, 16)
        }
    }

    private func abbreviated(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }

    // MARK: Actions (runtime only)

    private func exportLibrary(zip: Bool) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = LibraryUsage.exportName(ext: zip ? "zip" : "json")
        panel.allowedContentTypes = [zip ? .zip : .json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        if zip {
            let source = Library.shared.directory
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                p.arguments = ["-c", "-k", "--keepParent", source.path, dest.path]
                try? p.run()
                p.waitUntilExit()
                DispatchQueue.main.async { message = p.terminationStatus == 0 ? "Exported to \(dest.lastPathComponent)." : "The zip couldn't be written." }
            }
        } else if let json = LibraryUsage.exportJSON(chats: Library.shared.chats, notes: Library.shared.notes),
                  (try? json.write(to: dest, options: .atomic)) != nil {
            message = "Exported to \(dest.lastPathComponent)."
        } else {
            message = "The file couldn't be written."
        }
    }

    private func deleteEverything() {
        let lib = Library.shared
        _ = lib.deleteAllChats(includingStarred: true) // "everything" means starred chats too
        for n in lib.notes { lib.delete(note: n.id) }
        _ = lib.deleteAllScreenshots()
        lib.emptyBin()
        lib.flush()
        try? FileManager.default.removeItem(at: UsageLog.url)
        withAnimation(smallSpring) { confirmingDelete = false; typed = "" }
        message = "Everything is deleted."
        refresh()
    }
}

// MARK: - Building blocks

/// "‹ Library": back from the settings page to the Library. Quiet, like the sidebar's rows: secondary ink, full ink on hover.
private struct LSBackButton: View {
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left").font(.geist(12, .semibold)).frame(width: 18)
                Text("Library").font(.geist(13, .medium))
            }
            .foregroundStyle(hover ? Theme.ink.color : Theme.inkSecondary.color)
            .padding(.horizontal, 10).frame(height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(LSPressStyle())
        .onHover { hover = $0 }
        .animation(LibMotion.hover, value: hover)
        .help("Back to the Library (Esc or \(ShortcutCommand.libraryBack.hint))")
        .accessibilityLabel("Back to the Library")
    }
}

private struct LSPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && !Motion.reduceMotion ? Motion.pressScale : 1)
            .animation(Motion.animation(Motion.small), value: configuration.isPressed)
    }
}

/// A grouped block, as in the chat card: a see-through fill with a 1px border. `edge` is the card border unless one should stand out.
private struct LSCard: ViewModifier {
    var edge: Color = Theme.cardBorder.color
    func body(content: Content) -> some View {
        content
            .padding(1)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.container, style: .continuous).fill(Theme.cardFill.color))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.container, style: .continuous).strokeBorder(edge, lineWidth: 1))
    }
}

/// The large text box: too tall for a pill, so a rounded block with the same fill and border.
private struct LSInputBox: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(1)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.cardFill.color))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.cardBorder.color, lineWidth: 1))
    }
}

extension View {
    fileprivate func lsCard(edge: Color = Theme.cardBorder.color) -> some View { modifier(LSCard(edge: edge)) }
    fileprivate func lsInputBox() -> some View { modifier(LSInputBox()) }
}

/// A short title above its content, and an optional line under it.
private struct LSBlock<Content: View>: View {
    let title: String?
    var note: String?
    @ViewBuilder var content: Content
    init(_ title: String?, note: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.note = note
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title).mLabelStyle().padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
            }
            content
            if let note {
                Text(note).font(.geist(12)).foregroundStyle(Theme.inkSecondary.color)
                    .padding(.horizontal, 4).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A titled card of rows with hairlines between them.
private struct LSGroup<Content: View>: View {
    let title: String?
    @ViewBuilder var content: Content
    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        LSBlock(title) {
            VStack(spacing: 0) {
                _VariadicView.Tree(LSDividedLayout(line: Theme.cardBorder.color)) { content }
            }
            // (so a lit first or last row keeps the card's corners)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.container, style: .continuous))
            .lsCard()
        }
    }
}

private struct LSDividedLayout: _VariadicView_MultiViewRoot {
    var line: Color
    @ViewBuilder
    func body(children: _VariadicView.Children) -> some View {
        let last = children.last?.id
        ForEach(children) { child in
            child
            if child.id != last { Rectangle().fill(line).frame(height: 1).padding(.leading, 16) }
        }
    }
}

/// The scroll target of one setting, lit for a moment after "Find a setting" opens it.
private struct LSMark: ViewModifier {
    let key: String
    @Environment(\.lsMarked) private var marked
    init(_ key: String) { self.key = key }
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .fill(marked == key ? Theme.cardSelected.color : Color.clear))
            .id(key)
    }
}

/// Label, its one or two line description, and the control at the right.
private struct LSRow<Control: View>: View {
    let key: String?
    let title: String
    let detail: String
    @ViewBuilder var control: Control
    /// A setting from the table: its title and scroll target come from there.
    init(_ key: String, _ detail: String, @ViewBuilder control: () -> Control) {
        self.key = key
        self.title = SettingsIndex.title(key)
        self.detail = detail
        self.control = control()
    }
    /// A row that is not a setting of its own (a confirmation, a number).
    init(title: String, _ detail: String, @ViewBuilder control: () -> Control) {
        self.key = nil
        self.title = title
        self.detail = detail
        self.control = control()
    }
    var body: some View {
        let row = HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.geist(13, .medium)).foregroundStyle(Theme.ink.color)
                Text(detail).font(.geist(12)).foregroundStyle(Theme.inkSecondary.color)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        if let key { row.modifier(LSMark(key)) } else { row }
    }
}

/// One search result: "Save history — General".
private struct LSResultRow: View {
    let entry: SettingEntry
    /// The one Return opens.
    let first: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text("\(Text(entry.title).foregroundStyle(Theme.ink.color))\(Text(" — \(entry.section.title)").foregroundStyle(Theme.inkSecondary.color))")
                    .font(.geist(13))
                Spacer(minLength: 8)
                if first {
                    Text("Return").font(.geist(11)).foregroundStyle(Theme.inkSecondary.color).accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 16).frame(height: 38)
            .background(hover || first ? Theme.cardHover.color : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(LSPressStyle())
        .onHover { hover = $0 }
    }
}

/// What takes the space: one slim bar, its legend and the total.
private struct LSStorageUse: View {
    let report: LibraryUsage.StorageReport
    private static let shades: [Double] = [1, 0.66, 0.44, 0.26]

    var body: some View {
        let kinds = LibraryUsage.Kind.allCases
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(SettingsIndex.title("storageUse")).font(.geist(13, .medium)).foregroundStyle(Theme.ink.color)
                Spacer(minLength: 8)
                LSNumber(LibraryUsage.bytes(report.total), bold: true)
            }
            GeometryReader { geo in
                let widths = SettingsIndex.barWidths(kinds.map { report[$0].bytes }, width: geo.size.width)
                HStack(spacing: 2) {
                    ForEach(Array(kinds.enumerated()), id: \.element.id) { i, kind in
                        if widths[i] > 0 { Rectangle().fill(shade(i)).frame(width: widths[i]) }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
                .background(report.total == 0 ? Theme.cardBorder.color : Color.clear)
                .clipShape(Capsule())
            }
            .frame(height: 8)
            .accessibilityHidden(true)
            HStack(spacing: 16) {
                ForEach(Array(kinds.enumerated()), id: \.element.id) { i, kind in
                    let s = report[kind]
                    HStack(spacing: 6) {
                        Circle().fill(shade(i)).frame(width: 7, height: 7)
                        Text(kind.title).font(.geist(12)).foregroundStyle(Theme.inkSecondary.color)
                        Text(LibraryUsage.bytes(s.bytes)).font(lsMono(12)).foregroundStyle(Theme.ink.color)
                    }
                    .fixedSize()
                    .help("\(s.files) \(s.files == 1 ? "file" : "files")")
                    .accessibilityElement(children: .combine)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .modifier(LSMark("storageUse"))
    }

    private func shade(_ i: Int) -> Color { Theme.ink.color.opacity(Self.shades[i % Self.shades.count]) }
}

private struct LSNumber: View {
    let text: String
    var bold = false
    init(_ text: String, bold: Bool = false) { self.text = text; self.bold = bold }
    var body: some View {
        Text(text).font(lsMono(13, bold ? .semibold : .regular)).foregroundStyle(Theme.ink.color).contentTransition(.numericText())
    }
}

private struct LSButton: View {
    let title: String
    var role: ButtonRole?
    var prominent = false
    var enabled = true
    let action: () -> Void
    init(_ title: String, role: ButtonRole? = nil, prominent: Bool = false, enabled: Bool = true, action: @escaping () -> Void) {
        self.title = title; self.role = role; self.prominent = prominent; self.enabled = enabled; self.action = action
    }
    var body: some View {
        let destructive = role == .destructive
        let fg: Color = destructive ? Theme.alert.color : (prominent ? Theme.cardSolid.color : Theme.ink.color)
        Button(action: action) {
            Text(title).font(.geist(13, .medium)).foregroundStyle(fg)
                .pillLook(height: 28, filled: prominent && !destructive)
        }
        .buttonStyle(LSPressStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}

/// The Answers section: Context and Rules. Each change is saved as you type.
private struct LSRules: View {
    @AppStorage private var context: String
    @AppStorage private var rules: String

    init(store: UserDefaults) {
        _context = AppStorage(wrappedValue: "", Settings.contextKey, store: store)
        _rules = AppStorage(wrappedValue: "", Settings.rulesKey, store: store)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            LSTextBox(key: "context", detail: "What \(AppName.shown) should always remember about you, in every chat.",
                      placeholder: "I'm a first-year student learning Python and economics. I prefer examples over theory.", text: $context)
            LSTextBox(key: "rules", detail: "How \(AppName.shown) must answer in a chat, every time.",
                      placeholder: "Straight forward answer: no beating around the bush, deliver the idea directly.", text: $rules)
        }
    }
}

/// A large text box under its title, with a character count and placeholder text that goes away once you type.
private struct LSTextBox: View {
    let key: String
    let detail: String
    let placeholder: String
    @Binding var text: String

    var body: some View {
        let over = text.count > Prompts.maxPersonal
        let title = SettingsIndex.title(key)
        LSBlock(title) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(over ? "Only the first \(Prompts.maxPersonal.formatted()) characters are sent." : detail)
                        .font(.geist(12)).foregroundStyle(over ? Theme.alert.color : Theme.inkSecondary.color)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text("\(text.count.formatted()) / \(Prompts.maxPersonal.formatted())")
                        .font(.geist(11).monospacedDigit())
                        .foregroundStyle(over ? Theme.alert.color : Theme.inkTertiary.color)
                        .accessibilityLabel("\(text.count) of \(Prompts.maxPersonal) characters")
                }
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $text)
                        .font(.geist(13))
                        .foregroundStyle(Theme.ink.color)
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 7).padding(.vertical, 8)
                        .accessibilityLabel(title)
                    if text.isEmpty {
                        Text(placeholder)
                            .font(.geist(13)).foregroundStyle(Theme.inkTertiary.color)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
                }
                .frame(height: 124)
                .lsInputBox()
            }
            .padding(16)
            .lsCard()
        }
        .modifier(LSMark(key))
    }
}

/// A switch drawn by hand: a white capsule when on (the accent is kept for marks), a knob that springs across.
private struct LSSwitch: View {
    let label: String
    @Binding var isOn: Bool
    init(_ label: String, isOn: Binding<Bool>) { self.label = label; _isOn = isOn }
    var body: some View {
        Button { withAnimation(Motion.still ? nil : Motion.animation(Motion.snappy)) { isOn.toggle() } } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule(style: .circular).fill(isOn ? Theme.ink.color : Theme.cardFill.color)
                    .overlay(Capsule(style: .circular).strokeBorder(isOn ? Color.clear : Theme.cardOutline.color, lineWidth: 1))
                    .frame(width: 38, height: 22)
                Circle().fill(isOn ? Theme.cardSolid.color : Theme.inkSecondary.color).frame(width: 16, height: 16).padding(.horizontal, 3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(LSPressStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

/// A segmented choice drawn by hand: a capsule track, the picked option a white capsule.
private struct LSChoice: View {
    let options: [(String, String)]
    @Binding var selection: String
    var width: CGFloat
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, title in
                let on = value == selection
                Button { withAnimation(Motion.still ? nil : Motion.animation(Motion.snappy)) { selection = value } } label: {
                    Text(title).font(.geist(12, on ? .medium : .regular))
                        .foregroundStyle(on ? Theme.cardSolid.color : Theme.inkSecondary.color)
                        .frame(maxWidth: .infinity).padding(.vertical, 5)
                        .background(Capsule(style: .circular).fill(on ? Theme.ink.color : Color.clear))
                        .contentShape(Capsule(style: .circular))
                }
                .buttonStyle(LSPressStyle())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule(style: .circular).fill(Theme.cardFill.color))
        .overlay(Capsule(style: .circular).strokeBorder(Theme.cardBorder.color, lineWidth: 1))
        .frame(width: width)
    }
}

private struct LSPeriodCard: View {
    let title: String
    let totals: LibraryUsage.Totals
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).mLabelStyle()
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(LibraryUsage.compact(totals.tokens)).font(lsMono(22, .medium)).foregroundStyle(Theme.ink.color).contentTransition(.numericText())
                Text("tokens").font(.geist(12, .medium)).foregroundStyle(Theme.inkSecondary.color)
            }
            VStack(spacing: 6) {
                line("Input", LibraryUsage.compact(totals.input))
                line("Output", LibraryUsage.compact(totals.output))
                line("Cached", LibraryUsage.compact(totals.cached))
                Rectangle().fill(Theme.cardBorder.color).frame(height: 1)
                line("Cost", LibraryUsage.dollars(totals.cost))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lsCard()
    }
    private func line(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).font(.geist(12)).foregroundStyle(Theme.inkSecondary.color)
            Spacer()
            Text(value).font(lsMono(12)).foregroundStyle(Theme.ink.color).contentTransition(.numericText())
        }
    }
}

private struct LSBarChart: View {
    let days: [LibraryUsage.Day]
    private let height: CGFloat = 96
    @State private var drawn: CGFloat = Motion.still ? 1 : 0
    @State private var pulse = false

    var body: some View {
        let peak = max(1, days.map(\.tokens).max() ?? 1)
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 0) {
                Text(LibraryUsage.compact(peak)).font(lsMono(11)).foregroundStyle(Theme.inkTertiary.color)
                    .frame(width: 34, height: height, alignment: .topLeading)
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(Array(days.enumerated()), id: \.element.id) { i, day in
                        let today = i == days.count - 1
                        let h = day.tokens == 0 ? 2 : max(4, height * CGFloat(day.tokens) / CGFloat(peak))
                        Rectangle()
                            .fill(day.tokens == 0 ? Theme.cardBorder.color : (today ? Theme.ink.color : Theme.inkTertiary.color))
                            .frame(height: h)
                            .clipShape(RoundedRectangle(cornerRadius: 1.5, style: .continuous))
                            .scaleEffect(x: 1, y: today && pulse ? 1.08 : 1, anchor: .bottom)
                    }
                }
                .frame(height: height, alignment: .bottom)
                .mask(alignment: .leading) {
                    GeometryReader { g in Rectangle().frame(width: g.size.width * drawn) }
                }
            }
            HStack(spacing: 0) {
                Spacer().frame(width: 34)
                Text(days.first.map { $0.start.formatted(.dateTime.month(.abbreviated).day()) } ?? "")
                Spacer()
                Text("Today")
            }
            .font(.geist(12, .medium)).foregroundStyle(Theme.inkSecondary.color)
        }
        .onAppear {
            guard !Motion.still else { return }
            withAnimation(Motion.animation(.easeOut(duration: 0.6))) { drawn = 1 }
            guard !Motion.reduceMotion else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                withAnimation(.easeOut(duration: 0.18)) { pulse = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { withAnimation(.easeOut(duration: 0.3)) { pulse = false } }
            }
        }
    }
}

private struct LSSplitBar: View {
    let answers: Int
    let upkeep: Int
    var body: some View {
        GeometryReader { geo in
            let total = max(1, answers + upkeep)
            let gap: CGFloat = answers > 0 && upkeep > 0 ? 2 : 0
            let usable = geo.size.width - gap
            HStack(spacing: gap) {
                if answers + upkeep == 0 {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.cardBorder.color)
                } else {
                    if answers > 0 { RoundedRectangle(cornerRadius: 2).fill(Theme.ink.color).frame(width: max(4, usable * CGFloat(answers) / CGFloat(total))) }
                    if upkeep > 0 { RoundedRectangle(cornerRadius: 2).fill(Theme.inkTertiary.color) }
                }
            }
        }
        .frame(height: 10)
    }
}

private struct LSSplitLegend: View {
    let color: Color
    let title: String
    let totals: LibraryUsage.Totals
    let note: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
                Text(title).font(.geist(12, .medium)).foregroundStyle(Theme.ink.color)
            }
            Text("\(LibraryUsage.compact(totals.tokens)) tokens · \(LibraryUsage.dollars(totals.cost))")
                .font(lsMono(12)).foregroundStyle(Theme.ink.color).contentTransition(.numericText())
            Text(note).font(.geist(11)).foregroundStyle(Theme.inkTertiary.color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Pictures

extension LibrarySettingsView {
    /// Made-up usage and storage so every section can be drawn without touching real data.
    static func sampleData(now: Date = Date()) -> LibrarySettingsData {
        var entries: [UsageLog.Entry] = []
        let cal = Calendar.current
        let tokensPerDay = [0, 3200, 5400, 0, 8800, 12100, 6400, 2100, 0, 9300, 14200, 7600, 4100, 10800, 6900, 5200]
        for (i, base) in tokensPerDay.enumerated() where base > 0 {
            guard let day = cal.date(byAdding: .day, value: -(tokensPerDay.count - 1 - i), to: now) else { continue }
            var e = UsageLog.Entry(engine: "claude")
            e.time = day
            e.input = base / 4
            e.output = base / 6
            e.cached = base - e.input - e.output
            e.costUSD = Double(base) / 120_000
            e.why = "the highlight is enough"
            entries.append(e)
            if i % 3 == 0 {
                var h = UsageLog.Entry(engine: "claude")
                h.time = day
                h.lean = true
                h.why = LibraryUsage.Housekeeping.naming.label
                h.input = 420
                h.output = 40
                h.cached = 300
                h.costUSD = 0.002
                entries.append(h)
            }
            if i % 2 == 1 {
                var l = UsageLog.Entry(engine: "local", saved: 4200)
                l.time = day
                entries.append(l)
            }
        }
        var storage = LibraryUsage.StorageReport()
        storage.sizes[.chats] = .init(bytes: 2_400_000, files: 25)
        storage.sizes[.notes] = .init(bytes: 310_000, files: 9)
        storage.sizes[.screenshots] = .init(bytes: 86_000_000, files: 59)
        storage.sizes[.bin] = .init(bytes: 31_000_000, files: 143)
        storage.binItems = 71
        return LibrarySettingsData(entries: entries, storage: storage, sectorCount: 12,
                                   folder: NSHomeDirectory() + "/Library/Application Support/Merlin/Library",
                                   now: now)
    }

    /// Draws every section in the sidebar, light and dark, to `dir` as PNGs (`settings-<section>-<light|dark>.png`). Headless: the view is
    /// hosted in an NSHostingView that is never put in a window, the library and sectors are throwaways, no Claude is called.
    /// Also draws the page as it sits inside the Library window (`settings-window-<name>-<mode>.png`, search results included): the "‹ Library"
    /// button, and the window's three buttons drawn where macOS puts them. The hidden Library underneath reads a throwaway library.
    @MainActor
    static func renderShots(to dir: URL) {
        _ = NSApplication.shared
        Motion.still = true
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-settingsshots-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        Library.overrideDirectory = tmp.appendingPathComponent("shared", isDirectory: true) // before anything opens Library.shared
        let library = Library(directory: tmp)
        for (title, sector) in [("Standard deviation vs variance", "Math"), ("Chain rule", "Math"), ("Closures capture variables", "Computer Science"),
                                ("Pronouncing замок", "Language"), ("Supply shifts", "Economics")] {
            library.save(ChatRecord(title: title, sector: sector, app: "Safari", quote: "", turns: [.init(question: title, answer: "An answer.")]))
        }
        let store = SectorStore(directory: tmp, library: library)
        let data = sampleData()
        // Throwaway stores for the Answers pictures: your real Context and Rules never appear in them.
        let emptyName = "com.kien.merlin.shots.empty", filledName = "com.kien.merlin.shots.filled"
        defer { for name in [emptyName, filledName] { UserDefaults.standard.removePersistentDomain(forName: name) } }
        let emptyStore = UserDefaults(suiteName: emptyName)!
        let filledStore = UserDefaults(suiteName: filledName)!
        filledStore.set("Second-year economics student. I know calculus but not statistics yet.", forKey: Settings.contextKey)
        filledStore.set("Straight forward answer: no beating around the bush.\nUse metric units.", forKey: Settings.rulesKey)
        // Both sets draw dark, as the window does in both modes.
        let modes: [(String, Bool, ColorScheme, NSAppearance)] = [("light", false, .dark, NSAppearance(named: .darkAqua)!),
                                                                 ("dark", true, .dark, NSAppearance(named: .darkAqua)!)]
        for (mode, isDark, scheme, appearance) in modes {
            NSApp.appearance = appearance
            var pages = sidebarGroups.flatMap(\.sections).map { (section: $0, file: $0.rawValue, answers: $0 == .rules ? filledStore : emptyStore) }
            pages.append((section: .rules, file: "rules-empty", answers: emptyStore))
            for (section, file, answers) in pages {
                let view = LibrarySettingsView(section: section, data: data, sectorStore: store, shot: true, dark: isDark, answersStore: answers)
                    .libraryLook(frost: false) // as in the window: the card's tint, dark in both modes
                    .background(Color(white: 0.16))
                    .environment(\.colorScheme, scheme)
                let heights: [Section: CGFloat] = [.sectors: 700, .usage: 1100, .storage: 1100, .shortcuts: 1040]
                let size = CGSize(width: 1000, height: heights[section] ?? 640)
                var image: CGImage?
                appearance.performAsCurrentDrawingAppearance {
                    let host = NSHostingView(rootView: view)
                    host.appearance = appearance
                    host.frame = NSRect(origin: .zero, size: size)
                    host.settleLayout(passes: 4, interval: 0.12)
                    image = host.snapshotRep()?.cgImage
                }
                let name = "settings-\(file)-\(mode).png"
                guard let image,
                      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                    print("  (no image for \(name))"); continue
                }
                try? png.write(to: dir.appendingPathComponent(name))
                print("  saved \(name)")
            }
            // Inside the Library window: at its usual size and at its smallest (920 × 520), and "Find a setting" results.
            let usual = LibraryPanel.usual, smallest = CGSize(width: 920, height: 520)
            for (file, section, size, query) in [("general", Section.general, usual, ""), ("sectors", .sectors, usual, ""),
                                                 ("storage", .storage, usual, ""), ("appearance", .appearance, usual, ""), ("answers", .rules, usual, ""),
                                                 ("shortcuts", .shortcuts, usual, ""), ("usage", .usage, usual, ""), ("min", .general, smallest, ""),
                                                 ("min-storage", .storage, smallest, ""), ("min-sectors", .sectors, smallest, ""),
                                                 ("search", .general, usual, "delete"), ("search-empty", .general, smallest, "zzqx")] {
                let plain = inWindowShot(section: section, size: size, dark: isDark, data: data, sectorStore: store, answersStore: emptyStore)
                // The window's page can't be handed a search, so the results are drawn by the page itself, set up the same way.
                let searched = LibrarySettingsView(data: data, sectorStore: store, shot: true, answersStore: emptyStore,
                                                   onBack: {}, query: query)
                    .libraryLook(frost: false).background(Color(white: 0.16))
                    .frame(width: size.width, height: size.height)
                    .overlay(alignment: .topLeading) { WindowButtonStandIns(frames: windowButtonFrames(size: size)) }
                let view = Group { if query.isEmpty { plain } else { searched } }
                    .environment(\.colorScheme, scheme)
                var image: CGImage?
                appearance.performAsCurrentDrawingAppearance {
                    let host = NSHostingView(rootView: view)
                    host.appearance = appearance
                    host.frame = NSRect(origin: .zero, size: size)
                    host.settleLayout(passes: 4, interval: 0.12)
                    image = host.snapshotRep()?.cgImage
                }
                let name = "settings-window-\(file)-\(mode).png"
                guard let image, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                    print("  (no image for \(name))"); continue
                }
                try? png.write(to: dir.appendingPathComponent(name))
                print("  saved \(name)")
            }
        }
    }

    /// The settings page as it sits inside the Library window, ready to draw: the window's content on its settings page, with
    /// the window's close / minimize / zoom buttons drawn in where macOS puts them (pictures only; the real ones are the window's).
    @MainActor
    static func inWindowShot(section: Section, size: CGSize, dark: Bool, data: LibrarySettingsData, sectorStore: SectorStore,
                             answersStore: UserDefaults) -> some View {
        let state = LibraryState()
        state.settingsDataSource = { data }
        state.openSettings(section: section)
        return LibraryShell(state: state, onAsk: { _, _ in }, sectorStore: sectorStore, answersStore: answersStore, shot: true, dark: dark)
            .frame(width: size.width, height: size.height)
            .overlay(alignment: .topLeading) { WindowButtonStandIns(frames: windowButtonFrames(size: size)) }
    }

    /// Where macOS puts the window's three buttons, measured on a Library-style window that is built but never shown
    /// (top-left origin, points).
    @MainActor
    static func windowButtonFrames(size: CGSize) -> [CGRect] {
        let w = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView, .nonactivatingPanel],
                        backing: .buffered, defer: true)
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.contentView?.layoutSubtreeIfNeeded()
        w.contentView?.superview?.layoutSubtreeIfNeeded()
        let height = w.frame.height
        return [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { type in
            guard let b = w.standardWindowButton(type) else { return nil }
            let r = b.convert(b.bounds, to: nil)
            return CGRect(x: r.minX, y: height - r.maxY, width: r.width, height: r.height)
        }
    }
}

/// Pictures only: the window's close / minimize / zoom buttons, drawn where the real ones would float.
private struct WindowButtonStandIns: View {
    let frames: [CGRect]
    private let colors: [NSColor] = [.systemRed, .systemYellow, .systemGreen]

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(frames.enumerated()), id: \.offset) { i, f in
                Circle().fill(Color(nsColor: colors[i % colors.count]))
                    .frame(width: min(f.width, f.height) - 2, height: min(f.width, f.height) - 2)
                    .position(x: f.midX, y: f.midY)
            }
        }
        .allowsHitTesting(false)
    }
}


/// The Shortcuts section: every command that has a shortcut, grouped by where it works, with a recorder to change each.
/// A chord two commands share is saved and both rows turn red, each with a button that jumps to the other.
private struct LSShortcuts: View {
    let store: KeybindStore
    @State private var binds: Keybinds
    @State private var recording: String?
    @State private var tabDown: Bool
    @State private var note = ""
    @State private var monitor: Any?
    /// The row that was just jumped to, and whether its border is lit right now (it blinks).
    @State private var pulseID: String?
    @State private var pulseOn = false
    private let live: Bool
    @Environment(\.lsActive) private var pageActive

    /// `recording` starts a row in the "Press keys…" state without listening to the keyboard: that's for the screenshots.
    init(store: KeybindStore = .shared, recording: String? = nil, tabDown: Bool = false) {
        self.store = store
        self.live = recording == nil
        _binds = State(initialValue: store.current)
        _recording = State(initialValue: recording)
        _tabDown = State(initialValue: tabDown)
    }

    var body: some View {
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 24) {
                let conflicting = binds.conflicting
                if let first = conflicting.first {
                    HStack(spacing: 12) {
                        Text("\(conflicting.count) shortcut\(conflicting.count == 1 ? "" : "s") conflict\(conflicting.count == 1 ? "s" : "")")
                            .font(.geist(13, .medium)).foregroundStyle(Theme.alert.color)
                        Spacer(minLength: 8)
                        LSSmallButton("Go to \(first.title)") { jump(to: first, proxy) }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.container, style: .continuous).strokeBorder(Theme.alert.color, lineWidth: 1))
                }
                ForEach(ShortcutScope.allCases.filter { !ShortcutCommand.inScope($0).isEmpty }, id: \.self) { scope in
                    LSGroup(scope.heading) {
                        ForEach(ShortcutCommand.inScope(scope)) { command in row(command, proxy) }
                        if scope == .global {
                            LSRow("doubleShift", "Adds a screenshot of your screen to the open chat, for your next question.") {
                                LSSwitch("Tap Shift twice", isOn: Binding(get: { binds.doubleShift },
                                                       set: { on in store.update { $0.doubleShift = on } }))
                            }
                        }
                    }
                }
                if !note.isEmpty {
                    Text(note).font(.geist(12, .medium)).foregroundStyle(Theme.alert.color).fixedSize(horizontal: false, vertical: true)
                }
                HStack(alignment: .top) {
                    Text("Shortcuts need ⌘, ⌥ or ⌃ (or Tab held, for the ones that work anywhere) so typing never triggers them. Esc cancels. "
                         + "If two shortcuts clash, the one higher in this list is used and the other does nothing until you change it.")
                        .font(.geist(12)).foregroundStyle(Theme.inkTertiary.color).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    LSButton("Reset all", enabled: !binds.isDefault) { stop(); note = ""; store.resetAll() }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: KeybindStore.changed)) { _ in binds = store.current }
            .onReceive(NotificationCenter.default.publisher(for: .merlinShortcutsPage)) { n in
                // The tests' way of pressing a button (the buttons themselves call the same two functions).
                if let id = n.userInfo?["jump"] as? String, let c = ShortcutCommand.named(id) { jump(to: c, proxy) }
                if let id = n.userInfo?["record"] as? String, let c = ShortcutCommand.named(id) { start(c) }
            }
            .onDisappear { if live { stop() } }
            // The page is kept (hidden) behind the Library, so leaving it doesn't remove this view. Recording must still end
            // when the page goes back, the window closes or loses focus, or the app is left: otherwise the key monitor keeps
            // eating keys and `Hotkeys.paused` stays on, which silences every shortcut that works anywhere.
            .onChange(of: pageActive) { _, on in if !on { stopRecording() } }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in stopRecording() }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stopRecording() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in stopRecording() }
        }
    }

    private func row(_ command: ShortcutCommand, _ proxy: ScrollViewProxy) -> some View {
        let chord = binds.chord(command)
        let isRecording = recording == command.id
        let isDefault = chord == command.defaultChord
        let clash = binds.clash(of: command)
        let red = !clash.isEmpty && !isRecording
        return VStack(alignment: .trailing, spacing: 8) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(command.title).font(.geist(13, .medium)).foregroundStyle(Theme.ink.color)
                    Text(command.detail).font(.geist(12)).foregroundStyle(Theme.inkSecondary.color).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Text(isRecording ? (tabDown ? "Tab + …" : "Press keys…") : chord.display)
                    .font(lsMono(13, .medium))
                    .foregroundStyle(isRecording ? Theme.inkSecondary.color : (red ? Theme.alert.color : Theme.ink.color))
                    .padding(.horizontal, 10).frame(minWidth: 70, minHeight: 26)
                    .background(Capsule(style: .circular).fill(Theme.cardFill.color))
                    .overlay(Capsule(style: .circular)
                        .strokeBorder(isRecording ? Theme.ink.color : (red ? Theme.alert.color : Theme.cardBorder.color), lineWidth: 1))
                    .accessibilityLabel("\(command.title): \(chord.display)\(red ? ", clashes" : "")")
                LSButton(isRecording ? "Cancel" : "Change") { isRecording ? stop() : start(command) }
                if !isDefault && !isRecording { LSButton("Reset") { stop(); note = ""; store.reset(command) } }
            }
            if !isRecording {
                ForEach(clash.rivals) { other in
                    HStack(spacing: 10) {
                        Text("Also used by \(other.title)").font(.geist(12, .medium)).foregroundStyle(Theme.alert.color)
                        LSSmallButton("Go to \(other.title)") { jump(to: other, proxy) }
                    }
                }
                if let fixed = clash.fixedUse {
                    Text("Used by \(fixed)").font(.geist(12, .medium)).foregroundStyle(Theme.alert.color)
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
            .strokeBorder(Theme.alert.color, lineWidth: 2).padding(3)
            .opacity(pulseID == command.id && pulseOn ? 1 : 0).allowsHitTesting(false))
        .modifier(LSMark(SettingsIndex.shortcutID(command)))
    }

    /// Scrolls to `command`'s row and blinks its border so the eye finds it. Nothing else happens: you press Change there as usual.
    private func jump(to command: ShortcutCommand, _ proxy: ScrollViewProxy) {
        stop()
        note = ""
        let reduce = Motion.reduceMotion
        withAnimation(reduce ? nil : .easeInOut(duration: 0.3)) { proxy.scrollTo(SettingsIndex.shortcutID(command), anchor: .center) }
        pulseID = command.id
        Task { @MainActor in
            // Reduce Motion: no blinking, the border simply stays lit for a moment.
            for _ in 0..<(reduce ? 1 : 3) {
                withAnimation(reduce ? nil : .easeInOut(duration: 0.2)) { pulseOn = true }
                try? await Task.sleep(nanoseconds: reduce ? 1_400_000_000 : 380_000_000)
                withAnimation(reduce ? nil : .easeInOut(duration: 0.2)) { pulseOn = false }
                try? await Task.sleep(nanoseconds: 260_000_000)
            }
            if !pulseOn { pulseID = nil }
        }
    }

    private func start(_ command: ShortcutCommand) {
        stop()
        note = ""
        recording = command.id
        Hotkeys.paused = true // let the window see every key, including the ones Merlin normally takes
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { event in
            let code = Int64(event.keyCode)
            let global = command.scope == .global // hold-Tab is a global-only idea
            if event.type == .keyUp { if code == 48 { tabDown = false }; return event }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if code == 53, mods.isEmpty { stop(); return nil } // Esc
            if global, code == 48, mods.isEmpty { tabDown = true; return nil } // Tab on its own: the first half of a hold-Tab chord
            let chord = Chord(keyCode: code, command: mods.contains(.command), shift: mods.contains(.shift),
                              option: mods.contains(.option), control: mods.contains(.control),
                              holdTab: global && CGEventSource.keyState(.hidSystemState, key: 48) && code != 48)
            // Only a chord that can never work is refused (its reason shows below); a clash is saved and shown in red.
            if let why = store.set(chord, for: command) { note = why; tabDown = false } else { note = ""; stop() }
            return nil
        }
    }

    /// `stop()`, but only when a recording is on (so an unrelated window event never touches `Hotkeys.paused`).
    private func stopRecording() { if monitor != nil || recording != nil { stop() } }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
        tabDown = false
        Hotkeys.paused = false
    }
}

/// A smaller button for a row's second line.
private struct LSSmallButton: View {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title).font(.geist(12, .medium))
                .pillLook(height: 24)
        }
        .buttonStyle(LSPressStyle())
    }
}

extension LibrarySettingsView {
    /// Draws the Shortcuts section in three states, light and dark, to `dir` as `shortcuts-<state>-<light|dark>.png`:
    /// the defaults, one clash (both rows red), and a row part-way through recording. Every picture has its own in-memory
    /// store (never your saved shortcuts) and no key monitor is installed.
    @MainActor
    static func renderShortcutShots(to dir: URL) {
        _ = NSApplication.shared
        Motion.still = true
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // The clash: the Library's "New chat" is moved onto the chord "Library" opens with (a global one), so a Library row
        // and an "Anywhere" row are both red, far apart. Plus a chord macOS uses ("Move to the Bin" on ⌘C).
        let clashStore = KeybindStore(memory: nil)
        clashStore.set(KeybindStore(memory: nil).current.chord(.history), for: .libraryNewChat)
        clashStore.set(Chord(keyCode: 8, command: true), for: .libraryBin)
        let states: [(String, KeybindStore, String?)] = [("defaults", KeybindStore(memory: nil), nil), ("conflict", clashStore, nil),
                                                         ("recording", KeybindStore(memory: nil), ShortcutCommand.chat.id)]
        // Both sets draw dark, as the window does in both modes.
        let modes: [(String, ColorScheme, NSAppearance)] = [("light", .dark, NSAppearance(named: .darkAqua)!), ("dark", .dark, NSAppearance(named: .darkAqua)!)]
        for (mode, scheme, appearance) in modes {
            NSApp.appearance = appearance
            for (state, store, recording) in states {
                let view = LSShortcuts(store: store, recording: recording)
                    .frame(width: 560, alignment: .leading)
                    .padding(.horizontal, 36).padding(.vertical, 32)
                    .frame(width: 632, height: 1180, alignment: .topLeading)
                    .libraryLook(frost: false)
                    .background(Color(white: 0.16))
                    .environment(\.colorScheme, scheme)
                var image: CGImage?
                appearance.performAsCurrentDrawingAppearance {
                    let host = NSHostingView(rootView: view)
                    host.appearance = appearance
                    host.frame = NSRect(origin: .zero, size: CGSize(width: 632, height: 1180))
                    host.settleLayout(passes: 4, interval: 0.12)
                    image = host.snapshotRep()?.cgImage
                }
                let name = "shortcuts-\(state)-\(mode).png"
                guard let image, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                    print("  (no image for \(name))"); continue
                }
                try? png.write(to: dir.appendingPathComponent(name))
                print("  saved \(name)")
            }
        }
        // The same section inside the Library window at its smallest (920 × 520), in the conflict state: "Open a chat" and
        // "Library" share a chord. The window's own page reads KeybindStore.shared, which is in memory only for this flag.
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-shortcutshots-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let sectors = SectorStore(directory: tmp, library: Library(directory: tmp))
        KeybindStore.shared.resetAll()
        KeybindStore.shared.set(KeybindStore(memory: nil).current.chord(.history), for: .chat)
        defer { KeybindStore.shared.resetAll() }
        for (mode, scheme, appearance) in modes {
            NSApp.appearance = appearance
            let size = CGSize(width: 920, height: 520)
            let view = inWindowShot(section: .shortcuts, size: size, dark: mode == "dark", data: sampleData(), sectorStore: sectors, answersStore: .standard)
                .environment(\.colorScheme, scheme)
            var image: CGImage?
            appearance.performAsCurrentDrawingAppearance {
                let host = NSHostingView(rootView: view)
                host.appearance = appearance
                host.frame = NSRect(origin: .zero, size: size)
                host.settleLayout(passes: 4, interval: 0.12)
                image = host.snapshotRep()?.cgImage
            }
            let name = "settings-window-shortcuts-conflict-\(mode).png"
            guard let image, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                print("  (no image for \(name))"); continue
            }
            try? png.write(to: dir.appendingPathComponent(name))
            print("  saved \(name)")
        }
    }
}


// MARK: - Appearance

/// Light or dark, and one accent colour anywhere on the wheel.
private struct LSAppearance: View {
    @ObservedObject private var store = ThemeStore.shared
    @State private var draft = ThemeStore.shared.choice
    @State private var dragging = false
    @Environment(\.colorScheme) private var scheme

    private var modeBinding: Binding<String> {
        Binding(get: { store.mode.rawValue }, set: { store.setMode(AppearanceMode(rawValue: $0) ?? .system) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            LSGroup("Theme") {
                LSRow("mode", "For menus and alerts. The Library and the answer card stay dark.") {
                    LSChoice(options: AppearanceMode.allCases.map { ($0.rawValue, $0.title) }, selection: modeBinding, width: 210)
                }
            }
            LSGroup("Colour") {
                LSRow("accent", "For links and highlights. Reset also puts Mode back to System.") {
                    LSButton("Reset", enabled: store.choice != .music || store.mode != .system) {
                        store.setAccent(.music); store.setMode(.system); draft = .music
                    }
                }
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 10) {
                        ForEach(AccentTheme.presets, id: \.name) { preset in swatch(preset.name, preset.theme) }
                    }
                    HueSlider(hue: Binding(get: { draft.hue ?? AccentTheme.limeHue },
                                           set: { draft = AccentTheme(hue: $0) }),
                              onCommit: { store.setAccent(draft) })
                        .frame(height: 28)
                    preview
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onChange(of: store.revision) { _, _ in draft = store.choice }
    }

    private func swatch(_ name: String, _ theme: AccentTheme) -> some View {
        let on = isSame(draft, theme)
        return Button {
            withAnimation(Motion.still ? nil : Motion.animation(Motion.snappy)) { draft = theme }
            store.setAccent(theme)
        } label: {
            Circle().fill(Color(nsColor: theme.fill)).frame(width: 22, height: 22)
                .padding(3)
                .overlay(Circle().strokeBorder(on ? Theme.ink.color : Color.clear, lineWidth: 2))
                .scaleEffect(on ? 1.06 : 1)
        }
        .buttonStyle(.plain).help(name).accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func isSame(_ a: AccentTheme, _ b: AccentTheme) -> Bool {
        if a.followsMusic != b.followsMusic { return false } // cyan and lime both have no hue
        switch (a.hue, b.hue) {
        case (nil, nil): return true
        case let (x?, y?): return abs(x - y) < 0.004
        default: return false
        }
    }

    /// How the chosen colour looks in use: a link and a highlight.
    private var preview: some View {
        let dark = scheme == .dark
        return HStack(spacing: 16) {
            Text("A link in an answer").font(.geist(13, .medium)).foregroundStyle(Color(nsColor: draft.text(dark: dark)))
            Text("Highlight").font(.geist(13))
                .foregroundStyle(Theme.ink.color)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color(nsColor: draft.wash(dark: dark))))
            Spacer(minLength: 0)
        }
    }
}

/// A rainbow track with a knob. Updates as you drag; commits when you let go.
private struct HueSlider: View {
    @Binding var hue: Double
    var onCommit: () -> Void

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, knob: CGFloat = 22
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LinearGradient(colors: stride(from: 0.0, through: 1.0, by: 0.05).map { Color(hue: $0, saturation: 0.76, brightness: 1) },
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(height: 12)
                    .overlay(Capsule().strokeBorder(Theme.cardBorder.color, lineWidth: 1))
                Circle().fill(Color(hue: hue, saturation: 0.76, brightness: 1))
                    .frame(width: knob, height: knob)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 2.5))
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .offset(x: CGFloat(hue) * (w - knob))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in hue = Double(min(max((v.location.x - knob / 2) / (w - knob), 0), 1)) }
                .onEnded { _ in onCommit() })
        }
        .accessibilityElement()
        .accessibilityLabel("Accent hue")
        .accessibilityValue("\(Int(hue * 360)) degrees")
        .accessibilityAdjustableAction { dir in
            hue = min(max(hue + (dir == .increment ? 0.03 : -0.03), 0), 1)
            onCommit()
        }
    }
}
