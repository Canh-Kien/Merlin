import AppKit

/// Round 20 (B3): the focus log of a task run. At the run's start, after each tool call and at the end it reads the
/// front app (its name only: no window title, no content) and writes one line only when the front app changed: the
/// time, the tool, the app before, the app after. The file is capped in size (the older half goes).
final class TaskFocusLog {
    static let maxBytes = 64 * 1024

    let url: URL
    private let front: () -> String?
    /// R20-C: one serial queue for every log: the front read, the compare and the file write happen in one step, so two
    /// runs at once neither lose a line (two read-modify-writes of the file) nor write a line out of order.
    private static let queue = DispatchQueue(label: "merlin.task-focus-log")
    private var last: String?

    /// `front`: the front app's name, nil when it cannot be read (then nothing is written and the base stays).
    init(url: URL, front: @escaping () -> String? = TaskFocusLog.liveFront) {
        self.url = url
        self.front = front
    }

    /// Reads the front app after `tool` ("start", a tool name, "end"). The first read sets the base. A change writes
    /// one line and gives it; no change gives nil. R20-D: "start" only sets the base (a change the owner made by hand
    /// before the run is not the run's).
    @discardableResult
    func mark(_ tool: String, now: Date = Date()) -> String? {
        Self.queue.sync { () -> String? in
            guard let app = front() else { return nil }
            if tool == "start" { last = app; return nil }
            guard let before = last else { last = app; return nil }
            guard before != app else { return nil }
            last = app
            let line = "\(Self.stamp(now))\t\(tool)\t\(before)\t\(app)\n"
            append(line)
            return line
        }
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

    /// The app's log for one run; nil in the tests and pictures (the same rule as `TaskTray.live()`). R20-C: every run
    /// writes the one file through the one serial queue. R20-D: each run has its own front base (`run()`), so one
    /// run's "start" never hides a change that another run made.
    static func live() -> TaskFocusLog? {
        guard !DockAgents.harness, NSApp?.delegate is AppDelegate else { return nil }
        return shared.run()
    }
    private static let shared = TaskFocusLog(url: defaultURL)

    /// R20-D: a log for one run: the same file, the same front reader and the same serial queue, its own base.
    func run() -> TaskFocusLog { TaskFocusLog(url: url, front: front) }

    /// The front app's name: the app with the keyboard focus (`SpotifyDesk.focusedAppPid`, Accessibility), else the
    /// frontmost app that the system reports (without the Accessibility permission). Names only.
    static func liveFront() -> String? {
        guard let pid = SpotifyDesk.focusedAppPid() ?? NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        return NSRunningApplication(processIdentifier: pid)?.localizedName
    }
}

/// Round 20 (B1): may a tool inside a task run bring an app, a page or a folder to the front? Case (1) of the rule,
/// decided by code: the owner's own words name the SAME app display name, URL host (or its main label: "youtube" for
/// youtube.com) or folder name after an open verb ("open", "show", "go to", "launch", "bring up"), with no negation
/// ("don't", "do not", "never") before the verb. A bare verb is not enough; no words (an unattended run) is no. Cases
/// (2) and (3), a yes dialog that says so and a work-window button, never come here.
/// R20-C (item 9): the open must be the WHOLE order. Every clause with real content (pure filler such as "please" or
/// "can you" is skipped) must start with an open verb and name only a thing to open: "open Gmail and send a message to
/// Sam" stays behind (the work window keeps its Open page button). The clause that names the target holds the verb,
/// the target and small words ("the", "my", "folder") only, so "open Gmail to send Sam a message" stays behind too.
/// A wrong "behind" is safe; a wrong "front" is not.
enum FrontRule {
    static let verbs = ["bring up", "go to", "open", "show", "launch"]
    /// R20-D: the open verbs whose clause may name a thing that is not this call's target ("open the file then open Finder").
    static let plainVerbs = ["open", "launch"]
    static let negations = ["don't", "dont", "do not", "never"]
    /// Pure filler: a clause made only of these is skipped, and they are taken out of every clause.
    static let fillers = ["can you", "could you", "would you", "will you", "thank you", "for me", "please", "thanks", "now",
                          "quickly", "hey", "merlin"]
    /// Small words around the thing to open ("show me my downloads folder").
    static let smallWords: Set<String> = ["the", "my", "a", "an", "me", "app", "application", "folder", "page", "site", "website",
                                          "tab", "window"]
    /// Words that make an open clause more than an open ("show me flights to Rome", "open Gmail to send ...").
    static let workWords: Set<String> = ["to", "for", "about", "with", "that", "which", "where", "how", "what", "from", "in", "on",
                                         "of", "if", "when", "who", "and", "then", "but"]
    /// R20-C (item 7): spoken names for a real app name or web host (lower case, as `normal` gives it). A fixed table
    /// in code, no model call; it widens only the whole-order case above.
    static let aliases: [String: [String]] = [
        "google chrome": ["chrome"],
        "mail.google.com": ["gmail"],
        "microsoft word": ["word"],
        "microsoft excel": ["excel"],
        "microsoft powerpoint": ["powerpoint"],
        "microsoft outlook": ["outlook"],
        "microsoft teams": ["teams"],
        "visual studio code": ["vs code", "vscode"],
        "system settings": ["settings", "system preferences"],
    ]
    /// The most words of a thing to open in a clause that does not name the target ("go to youtube").
    static let maxOtherWords = 3

    /// `places`: true only for `open_folder` (R20-D): there a "show" clause may name another place, one call per place.
    static func allows(words: String?, names: [String], places: Bool = false) -> Bool {
        guard let words else { return false }
        let real = names.map(normal).filter { !$0.isEmpty }
        let targets = Set(real + real.flatMap { aliases[$0] ?? [] }) // R20-C (item 7): the spoken name counts too
        guard !targets.isEmpty else { return false }
        // A sentence end splits clauses too ("Open Gmail. Send Sam a message.").
        let text = words.replacingOccurrences(of: "\\.(\\s|$)", with: "\n", options: .regularExpression)
        var named = false
        for clause in clauses(normal(text)) {
            let c = withoutFiller(clause)
            if c.isEmpty { continue } // pure filler
            guard let thing = openThing(c) else { return false } // other work (or a negation): the run stays behind
            if targets.contains(thing) { named = true; continue }
            // R20-D: a "show", "go to" or "bring up" clause is an open only for this call's own target ("open Gmail
            // and show me my unread emails" stays behind); only an "open" or "launch" clause may name another thing.
            // For `open_folder` only, a place counts too (`isPlace`: "show my downloads folder, then show essay.pdf").
            guard plainVerbs.contains(where: { c == $0 || c.hasPrefix($0 + " ") }) || (places && isPlace(thing)) else { return false }
            let parts = thing.split(separator: " ").map(String.init)
            guard parts.count <= maxOtherWords, !parts.contains(where: workWords.contains) else { return false }
        }
        return named
    }

    /// The clause without its filler words, one space.
    static func withoutFiller(_ clause: String) -> String {
        var padded = " " + clause + " "
        for f in fillers { while padded.contains(" " + f + " ") { padded = padded.replacingOccurrences(of: " " + f + " ", with: " ") } }
        return padded.split(separator: " ").joined(separator: " ")
    }

    /// R20-D: a place another `open_folder` call of the same order can show: one of the owner's folders (`SystemTools.folderNames`)
    /// or one word with a dot inside (a file name or a web address: "essay.pdf", "youtube.com").
    static func isPlace(_ thing: String) -> Bool {
        SystemTools.folderNames.contains(thing) || (!thing.contains(" ") && thing.dropFirst().dropLast().contains("."))
    }

    /// The thing an open clause opens (its small words out): nil when the clause does not start with an open verb.
    static func openThing(_ clause: String) -> String? {
        guard let verb = verbs.first(where: { clause == $0 || clause.hasPrefix($0 + " ") }) else { return nil }
        return clause.dropFirst(verb.count).split(separator: " ").map(String.init).filter { !smallWords.contains($0) }.joined(separator: " ")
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
