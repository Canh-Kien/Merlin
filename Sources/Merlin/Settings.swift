import AppKit
import Foundation
import ServiceManagement

enum ModelChoice: String, CaseIterable {
    case sonnet, haiku, opus

    var title: String {
        switch self {
        case .haiku: return "Haiku 5.5"
        case .sonnet: return "Sonnet 5.6"
        case .opus: return "Opus 5.6"
        }
    }

    /// The model every answer comes from, unless you pick another.
    static let answerID = "claude-sonnet-5-6"
    /// What the CLI is started with (`--model`): always the full id, never an alias such as "opus", which can move.
    var cliID: String {
        switch self {
        case .haiku: return "claude-haiku-5-5"
        case .sonnet: return Self.answerID
        case .opus: return "claude-opus-5-6"
        }
    }

    /// The order in menus and settings: from the lightest to the strongest.
    static let inOrder: [ModelChoice] = [.haiku, .sonnet, .opus]
}

/// How long a normal chat thinks before it answers. The study tools choose for themselves.
enum ChatEffort: String, CaseIterable {
    case usual, low, medium, high

    var title: String { self == .usual ? "Automatic" : rawValue.capitalized }
    /// What the CLI gets with `--effort`. Automatic: nothing, so the model's own default counts.
    var cliValue: String? { self == .usual ? nil : rawValue }
}

/// What appears beside words you highlight.
enum AskStyle: String, CaseIterable {
    case box, logo

    var title: String { self == .box ? "Question box" : "Small logo" }
}

/// What gets screenshotted when you click the ? (sent with your first question).
enum ScreenContext: String, CaseIterable {
    case smart, screen, window, off

    var title: String {
        switch self {
        case .smart: return "Smart (only when needed)"
        case .screen: return "Whole Screen"
        case .window: return "Just the App Window"
        case .off: return "Off"
        }
    }
}

extension ScreenContext {
    /// For a small button.
    var short: String { switch self { case .smart: "Smart"; case .screen: "Screen"; case .window: "Window"; case .off: "Off" } }
}

/// Starting with the Mac.
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }
    /// What went wrong, in words, or nil.
    static func set(_ on: Bool) -> String? {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { return error.localizedDescription }
        return nil
    }
}

extension Settings {
    /// You chose what Claude sees of your screen. macOS asks for its permission here, the first time.
    func pick(_ mode: ScreenContext) {
        screenContext = mode
        if mode != .off, !ScreenCapture.hasPermission { ScreenCapture.requestPermission() }
    }

    func setSaveScreenshots(_ on: Bool) {
        saveScreenshots = on
        // Turning it back on: pick up from now (screenshots taken while it was off aren't brought in).
        if on { lastScreenshotScan = Date() }
    }
}

/// What the Library opens on.
enum LibraryDefaultView: String, CaseIterable {
    case desk, all, last

    var title: String {
        switch self {
        case .desk: return "Desk"
        case .all: return "All"
        case .last: return "Last used"
        }
    }
}

enum LibraryRowDensity: String, CaseIterable {
    case comfortable, compact

    var title: String { rawValue.capitalized }
}

/// Small UserDefaults-backed settings store.
final class Settings {
    static let shared = Settings()

    private let defaults: UserDefaults

    /// Tests pass a throwaway suite, so a crash mid-test can never leave a deleting setting in your real preferences.
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var paused: Bool {
        get { defaults.bool(forKey: "paused") }
        set { defaults.set(newValue, forKey: "paused") }
    }

    /// The model that answers chats: Sonnet 5.6 unless you pick another one in the menu bar.
    var model: ModelChoice {
        get { ModelChoice(rawValue: defaults.string(forKey: "model") ?? "") ?? .sonnet }
        set { defaults.set(newValue.rawValue, forKey: "model") }
    }

    var chatEffort: ChatEffort {
        get { ChatEffort(rawValue: defaults.string(forKey: "chatEffort") ?? "") ?? .usual }
        set { defaults.set(newValue.rawValue, forKey: "chatEffort") }
    }

    var askStyle: AskStyle {
        get { AskStyle(rawValue: defaults.string(forKey: "askStyle") ?? "") ?? .box }
        set { defaults.set(newValue.rawValue, forKey: "askStyle") }
    }

    var webSearch: Bool {
        get { defaults.object(forKey: "webSearch") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "webSearch") }
    }

    var screenContext: ScreenContext {
        get { ScreenContext(rawValue: defaults.string(forKey: "screenContext") ?? "") ?? .smart }
        set { defaults.set(newValue.rawValue, forKey: "screenContext") }
    }

    /// The level you picked last for a study tool (its place in `StudyTool.levels`).
    func toolLevel(_ tool: StudyTool) -> Int {
        let saved = defaults.object(forKey: "toolLevel.\(tool.rawValue)") as? Int ?? tool.firstLevel
        return tool.levels.indices.contains(saved) ? saved : tool.firstLevel
    }
    func setToolLevel(_ level: Int, for tool: StudyTool) { defaults.set(level, forKey: "toolLevel.\(tool.rawValue)") }

    /// The chat size you picked last (a `ChatSize` name). Older builds saved a dragged size under `chatWidth` and `chatHeight`;
    /// those are left on disk and never read.
    var chatSizeName: String? {
        get { defaults.string(forKey: "chatSizeName") }
        set { defaults.set(newValue, forKey: "chatSizeName") }
    }

    // MARK: Personal settings. Stored on this Mac only, never in the repo. Empty means they add nothing to any prompt.

    static let contextKey = "personalContext"
    static let rulesKey = "personalRules"
    static let learnModeKey = "learnMode"

    /// Context: what Merlin should always know about you. Goes in the system prompt of every chat.
    var personalContext: String {
        get { defaults.string(forKey: Self.contextKey) ?? "" }
        set { defaults.set(newValue, forKey: Self.contextKey) }
    }

    /// Rules: how Merlin must always answer. Goes in the system prompt of every chat.
    var personalRules: String {
        get { defaults.string(forKey: Self.rulesKey) ?? "" }
        set { defaults.set(newValue, forKey: Self.rulesKey) }
    }

    /// "Delete chat when I close it": clicking × on a chat moves it to the Bin instead of keeping it in the Library.
    /// Off by default. Starred chats stay, and a chat with no answer was never saved, so there is nothing to move.
    var deleteChatOnClose: Bool {
        get { defaults.object(forKey: "deleteChatOnClose") as? Bool ?? false }
        set { defaults.set(newValue, forKey: "deleteChatOnClose") }
    }

    /// Learn mode: answers highlight the few key words to remember (the model is asked to mark them ==like this==, and the
    /// answer view draws them highlighted). Toggled in the popup's footer and remembered for the next chat.
    var learnMode: Bool {
        get { defaults.bool(forKey: Self.learnModeKey) }
        set { defaults.set(newValue, forKey: Self.learnModeKey) }
    }

    /// Chats are saved to the History (on this Mac) so you can find them later. Turn off to keep nothing.
    var saveHistory: Bool {
        get { defaults.object(forKey: "saveHistory") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "saveHistory") }
    }

    /// Kept notes are also written as Markdown files in Documents/Merlin Notes.
    /// When a chat is closed, Claude gives it a better name and sector (unless you named or filed it yourself).
    var nameChatsOnClose: Bool {
        get { defaults.object(forKey: "nameChatsOnClose") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "nameChatsOnClose") }
    }

    var mirrorNotes: Bool {
        get { defaults.object(forKey: "mirrorNotes") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "mirrorNotes") }
    }


    /// Chats stay on screen, as many as you like at once, until you close or minimize them yourself: clicking elsewhere or
    /// leaving one alone doesn't put it away. Off = the old way (one chat at a time, tidied away when you click off it).
    var chatsStayOpen: Bool {
        get { defaults.object(forKey: "chatsStayOpen") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "chatsStayOpen") }
    }

    /// Every screenshot you take (⌘⇧3/4/5 or Tab+\) is saved to the Screenshots part of the dashboard and labeled by what's in it.
    var saveScreenshots: Bool {
        get { defaults.object(forKey: "saveScreenshots") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "saveScreenshots") }
    }

    /// When Merlin last looked at the screenshots folder, so one taken while Merlin was closed is still picked up.
    var lastScreenshotScan: Date? {
        get { defaults.object(forKey: "lastScreenshotScan") as? Date }
        set { defaults.set(newValue, forKey: "lastScreenshotScan") }
    }

    // MARK: Library settings (LibrarySettingsView). The defaults match how the Library behaved before they existed.

    /// What the Library shows when it opens.
    var libraryDefaultView: LibraryDefaultView {
        get { LibraryDefaultView(rawValue: defaults.string(forKey: "libraryDefaultView") ?? "") ?? .desk }
        set { defaults.set(newValue.rawValue, forKey: "libraryDefaultView") }
    }

    /// The view the Library was on when it was last closed (used by "Last used"). A free-form key the window owns.
    var libraryLastView: String {
        get { defaults.string(forKey: "libraryLastView") ?? "" }
        set { defaults.set(newValue, forKey: "libraryLastView") }
    }

    var libraryRowDensity: LibraryRowDensity {
        get { LibraryRowDensity(rawValue: defaults.string(forKey: "libraryRowDensity") ?? "") ?? .comfortable }
        set { defaults.set(newValue.rawValue, forKey: "libraryRowDensity") }
    }

    /// Show the first line of the answer under each title in the list.
    var libraryShowPreviews: Bool {
        get { defaults.object(forKey: "libraryShowPreviews") as? Bool ?? false }
        set { defaults.set(newValue, forKey: "libraryShowPreviews") }
    }

    /// Items in the Bin are deleted for good after this many days. 0 = never.
    var binAutoEmptyDays: Int {
        get { defaults.object(forKey: "binAutoEmptyDays") as? Int ?? 30 }
        set { defaults.set(newValue, forKey: "binAutoEmptyDays") }
    }

    /// Screenshots kept with chats are deleted after this many days. 0 = keep them.
    var screenshotRetentionDays: Int {
        get { defaults.object(forKey: "screenshotRetentionDays") as? Int ?? 0 }
        set { defaults.set(newValue, forKey: "screenshotRetentionDays") }
    }

    /// Apps where Merlin never looks at selections (password managers, the Dock).
    let excludedBundleIDs: Set<String> = [
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "com.apple.keychainaccess",
        "com.apple.Passwords",
        "com.apple.dock",
    ]

    /// Apps where the ⌘C fallback is skipped because ⌘C copies files, not text.
    let noCopyFallbackBundleIDs: Set<String> = [
        "com.apple.finder",
    ]
}
