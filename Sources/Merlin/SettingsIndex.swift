import Foundation

/// One setting that "Find a setting" can find. `id` is also the row's scroll and highlight target on its page.
struct SettingEntry: Equatable, Identifiable {
    let id: String
    let title: String
    let section: LibrarySettingsView.Section
    var keywords = ""
}

/// The settings page's pure logic: the table of settings (row titles come from here), the search, and two small sums.
enum SettingsIndex {
    static let rows: [SettingEntry] = [
        .init(id: "model", title: "Model", section: .general, keywords: "haiku sonnet opus claude ai speed cost strong"),
        .init(id: "chatEffort", title: "Effort", section: .general, keywords: "think low medium high automatic speed cost"),
        .init(id: "askStyle", title: "When I highlight text", section: .general, keywords: "ask box question logo small icon popup selection"),
        .init(id: "screenContext", title: "Your screen", section: .general, keywords: "screen context screenshot smart window whole privacy picture"),
        .init(id: "webSearch", title: "Web search", section: .general, keywords: "internet online browse look up"),
        .init(id: "chatsStayOpen", title: "Chats stay open", section: .general, keywords: "close click outside away window"),
        .init(id: "saveHistory", title: "Save history", section: .general, keywords: "keep chats remember forget"),
        .init(id: "nameChatsOnClose", title: "Name chats when they close", section: .general, keywords: "title rename sector tokens"),
        .init(id: "deleteChatOnClose", title: "Delete chat when I close it", section: .general, keywords: "bin trash remove auto"),
        .init(id: "saveScreenshots", title: "Save screenshots", section: .general, keywords: "pictures keep library snip"),
        .init(id: "libraryDefaultView", title: "Open on", section: .general, keywords: "start default view all items last used"),
        .init(id: "libraryRowDensity", title: "Card size", section: .general, keywords: "compact comfortable density rows"),
        .init(id: "libraryShowPreviews", title: "Show previews", section: .general, keywords: "answer snippet"),
        .init(id: "accent", title: "Colour", section: .general, keywords: "color accent hue theme highlight link appearance"),
        .init(id: "launchAtLogin", title: "Open at login", section: .general, keywords: "launch start startup automatically mac"),
        .init(id: "context", title: "Context", section: .rules, keywords: "about me memory remember personal answers"),
        .init(id: "rules", title: "Chat rules", section: .rules, keywords: "instructions style how reply never answers"),
        .init(id: "styles", title: "Teaching styles", section: .rules, keywords: "learn mode teach explain hints tutor own make"),
        .init(id: "sectors", title: "Edit sectors", section: .sectors, keywords: "subjects folders categories icon rename merge delete"),
        .init(id: "refile", title: "Re-file all chats", section: .sectors, keywords: "sort move organise organize"),
        .init(id: "screenshotDays", title: "Keep screenshots for", section: .storage, keywords: "delete pictures images retention days"),
        .init(id: "binDays", title: "Empty the Bin after", section: .storage, keywords: "delete trash automatically retention days"),
        .init(id: "storageUse", title: "Space used", section: .storage, keywords: "disk size storage megabytes"),
        .init(id: "folder", title: "Library folder", section: .storage, keywords: "reveal finder files where location path"),
        .init(id: "openBin", title: "Bin", section: .storage, keywords: "open trash deleted restore recover empty delete remove now"),
        .init(id: "leaves", title: "What leaves this Mac", section: .storage, keywords: "privacy send claude server analytics stored data notes markdown documents"),
        .init(id: "export", title: "Export library", section: .storage, keywords: "json zip backup download save copy"),
        .init(id: "deleteAll", title: "Delete everything", section: .storage, keywords: "erase wipe remove reset privacy data"),
        .init(id: "usagePeriods", title: "This week and month", section: .usage, keywords: "tokens cost spend input output cached"),
        .init(id: "usageDays", title: "Tokens per day", section: .usage, keywords: "chart graph history"),
    ]

    /// The rows above plus one entry for every keyboard shortcut.
    static var all: [SettingEntry] {
        rows + [.init(id: "doubleShift", title: "Tap Shift twice", section: .shortcuts, keywords: "shortcut key screenshot snip")]
            + ShortcutCommand.all.map { .init(id: shortcutID($0), title: $0.title, section: .shortcuts, keywords: "shortcut key hotkey") }
    }

    static func shortcutID(_ command: ShortcutCommand) -> String { "shortcut-row-" + command.id }

    static func title(_ id: String) -> String { all.first { $0.id == id }?.title ?? id }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Every word typed must start a word of the setting's title, keywords or section. Title matches come first.
    static func search(_ query: String) -> [SettingEntry] {
        let typed = words(query)
        guard !typed.isEmpty else { return [] }
        func matches(_ text: String) -> Bool {
            let have = words(text)
            return typed.allSatisfy { t in have.contains { $0.hasPrefix(t) } }
        }
        let found = all.filter { matches("\($0.title) \($0.keywords) \($0.section.title)") }
        return found.filter { matches($0.title) } + found.filter { !matches($0.title) }
    }

    /// "Open on" offers two choices over three stored values: anything but "last" (so "desk" too) shows as All items.
    static func openOn(_ stored: String) -> String {
        stored == LibraryDefaultView.last.rawValue ? stored : LibraryDefaultView.all.rawValue
    }

    /// Segment widths for the storage bar. Empty kinds get 0; the others get at least `minimum`, and with the gaps between
    /// them they fill `width` exactly.
    static func barWidths(_ bytes: [Int64], width: CGFloat, gap: CGFloat = 2, minimum: CGFloat = 4) -> [CGFloat] {
        let used = bytes.filter { $0 > 0 }.count
        guard used > 0 else { return bytes.map { _ in 0 } }
        let total = CGFloat(bytes.reduce(0) { $0 + max(0, $1) })
        let spare = max(0, width - gap * CGFloat(used - 1) - minimum * CGFloat(used))
        return bytes.map { $0 > 0 ? minimum + spare * CGFloat($0) / total : 0 }
    }
}
