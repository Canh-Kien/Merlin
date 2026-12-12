import AppKit

/// Round 20 (B3): the focus log of a task run. At the run's start, after each tool call and at the end it reads the
/// front app (its name only: no window title, no content) and writes one line only when the front app changed: the
/// time, the tool, the app before, the app after. The file is capped in size (the older half goes).
final class TaskFocusLog {
    static let maxBytes = 64 * 1024

    let url: URL
    private let front: () -> String?
    private let lock = NSLock()
    private var last: String?

    /// `front`: the front app's name, nil when it cannot be read (then nothing is written and the base stays).
    init(url: URL, front: @escaping () -> String? = TaskFocusLog.liveFront) {
        self.url = url
        self.front = front
    }

    /// Reads the front app after `tool` ("start", a tool name, "end"). The first read sets the base. A change writes
    /// one line and gives it; no change gives nil.
    @discardableResult
    func mark(_ tool: String, now: Date = Date()) -> String? {
        guard let app = front() else { return nil }
        lock.lock()
        defer { lock.unlock() }
        guard let before = last else { last = app; return nil }
        guard before != app else { return nil }
        last = app
        let line = "\(Self.stamp(now))\t\(tool)\t\(before)\t\(app)\n"
        append(line)
        return line
    }

    static func stamp(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: d)
    }

    private func append(_ line: String) {
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = (try? Data(contentsOf: url)) ?? Data()
        data.append(Data(line.utf8))
        if data.count > Self.maxBytes {
            let tail = data.suffix(Self.maxBytes / 2)
            let cut = tail.firstIndex(of: UInt8(ascii: "\n")).map { tail.index(after: $0) } ?? tail.startIndex
            data = Data(tail[cut...])
        }
        try? data.write(to: url, options: .atomic)
    }

    /// The app's log file: Merlin/task-focus.log in Application Support (only the app's own run path uses it).
    static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Merlin/task-focus.log")
    }

    /// The app's log for one run; nil in the tests and pictures (the same rule as `TaskTray.live()`).
    static func live() -> TaskFocusLog? {
        guard !DockAgents.harness, NSApp?.delegate is AppDelegate else { return nil }
        return TaskFocusLog(url: defaultURL)
    }

    /// The front app's name: the app with the keyboard focus (`SpotifyDesk.focusedAppPid`, Accessibility), else the
    /// frontmost app that the system reports (without the Accessibility permission). Names only.
    static func liveFront() -> String? {
        guard let pid = SpotifyDesk.focusedAppPid() ?? NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        return NSRunningApplication(processIdentifier: pid)?.localizedName
    }
}

/// Round 20 (B1): may a tool inside a task run bring an app, a page or a folder to the front? Case (1) of the rule,
/// decided by code: the owner's own words name the SAME app display name, URL host (or its main label: "youtube" for
/// youtube.com) or folder name after an open verb ("open", "show", "go to", "launch", "bring up") in one clause, with
/// no negation ("don't", "do not", "never") before the verb in that clause. A bare verb is not enough; no words (an
/// unattended run) is no. Cases (2) and (3), a yes dialog that says so and a work-window button, never come here.
enum FrontRule {
    static let verbs = ["bring up", "go to", "open", "show", "launch"]
    static let negations = ["don't", "dont", "do not", "never"]

    static func allows(words: String?, names: [String]) -> Bool {
        guard let words else { return false }
        let targets = Set(names.map(normal).filter { !$0.isEmpty })
        guard !targets.isEmpty else { return false }
        for clause in clauses(normal(words)) {
            let padded = " " + clause + " "
            for verb in verbs {
                var from = padded.startIndex
                while let r = padded.range(of: " " + verb + " ", range: from..<padded.endIndex) {
                    from = padded.index(before: r.upperBound)
                    let before = String(padded[..<r.lowerBound]) + " "
                    let after = " " + String(padded[padded.index(before: r.upperBound)...])
                    if negations.contains(where: { before.contains(" " + $0 + " ") }) { continue }
                    if targets.contains(where: { after.contains(" " + $0 + " ") }) { return true }
                }
            }
        }
        return false
    }

    /// The names a web address goes by in the words: its host without "www." and the host's main label.
    static func names(host: String) -> [String] {
        var h = host.lowercased()
        if h.hasPrefix("www.") { h = String(h.dropFirst(4)) }
        let labels = h.split(separator: ".")
        return labels.count >= 2 && labels[labels.count - 2].count >= 3 ? [h, String(labels[labels.count - 2])] : [h]
    }

    /// Lower case, one kind of apostrophe, punctuation as spaces (dots and slashes inside a word stay), one space.
    static func normal(_ s: String) -> String {
        var t = s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        t = t.replacingOccurrences(of: "\\.(\\s|$)", with: " ", options: .regularExpression)
        t = String(t.map { $0.isLetter || $0.isNumber || "'./-\n,;!?".contains($0) ? $0 : " " })
        return t.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
    }

    static func clauses(_ s: String) -> [String] {
        var t = s
        for cut in [" and ", " then ", " but "] { t = t.replacingOccurrences(of: cut, with: "\n") }
        return t.split(whereSeparator: { "\n,;!?".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

/// Round 20 (B2): an open that a task run held back (the front rule said no). The work window offers it as a button:
/// the owner's click is case (3) of the rule.
enum TaskHeldOpen: Equatable {
    case draft
    case page(URL)
    case folder(URL)
}
