import Foundation

/// Decides what a question's chat is given: the screenshot and the web tools. Claude answers every question.
/// Pure functions only, so the whole policy can be unit-tested.
///
/// The policy, in one place:
/// - A *lean* call has no whole-screen screenshot. For Visualize, Quiz and Summarize it has no web tools either (they
///   never use them, and dropping both roughly halves what each call costs); a free-form question in a lean chat keeps
///   the web tools when the web setting is on, and the model decides whether to search.
/// - With the web setting on, every other chat can search.
enum Router {
    struct Plan: Equatable {
        /// No whole-screen screenshot for this chat.
        var lean: Bool
        /// Why, in a few words (for tests and the log).
        var why: String
        /// This chat has the web tools (WebSearch and WebFetch): the setting is on and it isn't a fixed-task chip.
        /// Independent of `lean`, which is only about the screenshot.
        var web = false
    }

    struct Input {
        var prompt: String
        var selection: String
        var hasSnip = false
        var isBlank = false
        /// Screen Context is "Smart": a highlight is enough for most questions, so the screenshot and web tools stay out unless asked for.
        var smart = false
        /// The web setting is on.
        var webSearch = false
    }

    static func plan(_ i: Input) -> Plan {
        let chipLean = isFixedTask(i.prompt)
        if i.hasSnip { return Plan(lean: chipLean, why: "snip", web: i.webSearch && !chipLean) }
        if i.isBlank { return Plan(lean: false, why: "nothing highlighted: needs the screenshot", web: i.webSearch) }

        // The fixed-task chips never need the web, so they carry no web tools (the tool definitions cost tokens).
        if Prompts.isSummary(i.prompt) { return Plan(lean: true, why: "summary") }

        // A highlight is enough: no screenshot. The web tools stay in when the setting is on, so a question that needs them
        // doesn't have to leave this chat.
        if i.smart, !i.selection.isEmpty, !needsScreen(i.prompt), i.webSearch || !needsWeb(i.prompt) {
            return Plan(lean: true, why: "the highlight is enough", web: i.webSearch)
        }
        return Plan(lean: false, why: "needs the full chat", web: i.webSearch)
    }

    /// A follow-up: does it need more than the chat has? A lean chat moves to a full one when the follow-up needs the
    /// screen, or the web it doesn't have.
    static func needsEscalation(_ prompt: String, from plan: Plan) -> Bool {
        plan.lean && ((needsWeb(prompt) && !plan.web) || needsScreen(prompt))
    }

    /// The fixed-task chips: they never need the web, so a chat that starts from one has no web tools.
    static func isFixedTask(_ prompt: String) -> Bool {
        Prompts.isSummary(prompt)
    }

    /// Facts that change, or that should be checked.
    static func needsWeb(_ prompt: String) -> Bool { webWords.matches(prompt) }

    /// Questions about what's on the screen.
    static func needsScreen(_ prompt: String) -> Bool { screenWords.matches(prompt) }

    private static let webWords = Words(#"""
        \b(?:latest|newest|current|currently|recent|recently|news|today|tonight|yesterday|this (?:week|month|year)
        |re-?check|check
        |20(?:2[4-9]|[3-9]\d)|prices?|pricing|versions?|release date|stock|weather|search|look ?up|google|cites?
        |citations?|verify|fact[- ]?check|double[- ]?check|accurate|accuracy|up[- ]to[- ]date|outdated|reliable
        |trustworthy|is (?:it|this|that) (?:true|correct|right|real))\b
        |\b(?<!open[- ])sources?\b(?!\s+(?:code|files?|control|maps?|of truth))
        """#)

    private static let screenWords = Words(#"""
        \b(?:screenshot|my screen|the screen|on screen|on-screen|this screen
        |this (?:button|icon|menu|tab|window|image|picture|photo|page|site|website|app)
        |in the (?:image|picture|photo|screenshot))\b
        """#)

    /// A case-insensitive pattern, compiled once. Line breaks and indentation in the source are ignored.
    private struct Words {
        let regex: NSRegularExpression

        init(_ pattern: String) {
            let flat = pattern.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined()
            regex = try! NSRegularExpression(pattern: flat, options: [.caseInsensitive])
        }

        func matches(_ text: String) -> Bool {
            regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
        }
    }

    // MARK: - Language

    /// How many letters are in a script other than Latin (Greek and math letters don't count: they're ordinary
    /// in the formulas the local model handles fine).
    static func nonLatinLetterCount(_ text: String) -> Int {
        var n = 0
        for u in text.unicodeScalars where u.value >= 0x370 && u.properties.isAlphabetic {
            let v = u.value
            if v <= 0x3FF || (0x1E00...0x1EFF).contains(v) || (0x2100...0x214F).contains(v) || (0x1D400...0x1D7FF).contains(v) {
                continue
            }
            n += 1
        }
        return n
    }
}
