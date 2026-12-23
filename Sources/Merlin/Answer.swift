import Foundation

/// Splits Claude's answer into what the chat shows. Blocks and tags from removed features in old chats become plain
/// words (`OldBlocks`, `withoutSayTags`). A <meta title="…" sector="…"/> at the end of the first answer is never shown:
/// it names the chat and files it under a sector.
enum Answer {
    enum Piece: Equatable {
        case text(String)
        /// The answer to a practice question: covered until you ask for it. `done` false: still being written.
        case covered(String, done: Bool)
        /// The script of an explainer video (see `Film`).
        case film(String, done: Bool)
    }

    /// What Claude says a chat is about, and which sector it belongs in.
    struct Meta: Equatable {
        var title: String
        var sector: String
    }

    private static let metaTag = try! NSRegularExpression(pattern: #"<meta\b([^>]*?)/?>"#, options: [.caseInsensitive])

    /// The chat's name and sector, if the answer carries them.
    static func meta(in answer: String) -> Meta? {
        let ns = answer as NSString
        // The last tag with a title is Merlin's own; an HTML <meta charset…> in the answer is not.
        guard let m = ownMetaTags(in: answer).last else { return nil }
        let attrs = attributes(ns.substring(with: m.range(at: 1)))
        guard var title = attrs["title"]?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
        title = title.trimmingCharacters(in: CharacterSet(charactersIn: "\"'«»“”"))
        if title.count > 60 { title = String(title.prefix(60)).trimmingCharacters(in: .whitespaces) + "…" }
        return Meta(title: title, sector: attrs["sector"] ?? "")
    }

    /// The <meta> tags that carry a title: the ones Merlin asks Claude for. Others are part of the answer (HTML code).
    private static func ownMetaTags(in answer: String) -> [NSTextCheckingResult] {
        let ns = answer as NSString
        return metaTag.matches(in: answer, range: NSRange(location: 0, length: ns.length)).filter {
            ns.substring(with: $0.range(at: 1)).range(of: #"\b(?:title|sector)\s*="#, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    /// Older chats may hold <heard>…</heard>, the tidied form of a spoken question. Never shown.
    private static let heardTag = try! NSRegularExpression(pattern: #"<heard\b[^>]*>(.*?)</heard\s*>"#,
                                                           options: [.dotMatchesLineSeparators, .caseInsensitive])

    /// The answer without its hidden tags, <meta> and <heard> (and the blank space they leave).
    static func withoutMeta(_ answer: String) -> String {
        let buffer = NSMutableString(string: answer)
        let ns = answer as NSString
        let hidden = ownMetaTags(in: answer) + heardTag.matches(in: answer, range: NSRange(location: 0, length: ns.length))
        for m in hidden.sorted(by: { $0.range.location < $1.range.location }).reversed() { buffer.replaceCharacters(in: m.range, with: "") }
        let cleaned = buffer as String
        return cleaned == answer ? answer : cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let attribute = try! NSRegularExpression(pattern: #"(\w+)\s*=\s*"([^"]*)""#)

    /// With `hidePartial`, a tag that's still streaming in is hidden instead of flashing raw markup.
    static func pieces(_ answer: String, hidePartial: Bool = false) -> [Piece] {
        var text = OldBlocks.readable(withoutSayTags(withoutMeta(answer)))
        if hidePartial {
            // Any hidden tag still coming in is unfinished.
            let opens = ["<meta", "<heard"].compactMap { text.range(of: $0, options: [.backwards, .caseInsensitive]) }
            if let open = opens.max(by: { $0.lowerBound < $1.lowerBound }) {
                text = String(text[..<open.lowerBound])
            }
            let halves = ["</answer>", "<answer>", "</film>", "<film>"].flatMap { tag in (2..<tag.count).reversed().map { String(tag.prefix($0)) } }
            for prefix in halves + ["<meta", "<met", "<me", "<m", "<hear", "<hea", "<he", "<h", "<"] where text.hasSuffix(prefix) {
                text.removeLast(prefix.count)
                break
            }
        }
        var pieces: [Piece] = []
        // Practice questions carry their answers in <answer>…</answer>, a video its script in <film>…</film>, on lines of
        // their own. Inside a code block it is only code.
        let ns = text as NSString
        var from = 0, look = 0
        while let open = openTag.firstMatch(in: text, range: NSRange(location: look, length: ns.length - look)) {
            look = NSMaxRange(open.range)
            guard fence.numberOfMatches(in: text, range: NSRange(location: from, length: open.range.location - from)).isMultiple(of: 2) else { continue }
            appendText(ns.substring(with: NSRange(location: from, length: open.range.location - from)), to: &pieces)
            let isFilm = ns.substring(with: open.range(at: 1)).lowercased() == "film"
            let close = (isFilm ? closeFilm : closeTag).firstMatch(in: text, range: NSRange(location: look, length: ns.length - look))
            let end = close?.range.location ?? ns.length
            let inside = ns.substring(with: NSRange(location: look, length: end - look)).trimmingCharacters(in: .whitespacesAndNewlines)
            let whole = !hidePartial || close != nil
            pieces.append(isFilm ? .film(inside, done: whole) : .covered(inside, done: whole))
            from = close.map { NSMaxRange($0.range) } ?? ns.length
            look = from
        }
        appendText(ns.substring(from: from), to: &pieces)
        return pieces
    }

    private static let openTag = try! NSRegularExpression(pattern: #"^[ \t]*<(answer|film)>"#, options: [.anchorsMatchLines, .caseInsensitive])
    private static let closeTag = try! NSRegularExpression(pattern: #"</answer\s*>"#, options: .caseInsensitive)
    private static let closeFilm = try! NSRegularExpression(pattern: #"</film\s*>"#, options: .caseInsensitive)
    private static let fence = try! NSRegularExpression(pattern: #"^[ \t]*```"#, options: .anchorsMatchLines)

    static func hasCovered(_ answer: String) -> Bool {
        pieces(answer).contains { if case .covered = $0 { return true } else { return false } }
    }

    /// Something in it is more than words and pictures: a covered answer or a video.
    static func isLive(_ answer: String) -> Bool {
        pieces(answer).contains { if case .text = $0 { return false } else { return true } }
    }

    /// Stands over a worked answer in plain text.
    static let answerHeading = "**Answer:**"

    /// Older chats have voice clips, `<say lang="ru-RU" ipa="…">word</say>`. They read as their words, in place, so a
    /// sentence or a table row stays whole. A clip that never closed (a stopped answer) keeps its words too.
    static func withoutSayTags(_ answer: String) -> String {
        answer.replacingOccurrences(of: #"(?is)<say(?=[\s>])[^>]*>\s*(.*?)\s*</say\s*>"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)<say\s[^>]*\blang\s*=\s*"[^"]*"[^>]*>"#, with: "", options: .regularExpression)
    }

    /// The answer as plain words, for putting back into a prompt: an old voice clip or block becomes its words.
    /// A picture becomes its name, or with `keepPictures` stays as it is (a kept answer still shows it).
    /// With `keepCovers`, the answers of practice questions keep their tags, so they can be covered again.
    static func plainText(_ answer: String, keepPictures: Bool = false, keepCovers: Bool = false) -> String {
        let pieces = pieces(answer)
        return pieces.compactMap { piece -> String? in
            switch piece {
            case .covered(let t, _):
                let inside = plainText(t, keepPictures: keepPictures)
                return keepCovers ? "<answer>\n\(inside)\n</answer>" : "\(answerHeading)\n\n\(inside)"
            case .film(let script, _):
                if keepCovers { return "<film>\n\(script)\n</film>" }
                let film = Film(script)
                return "**Video: \(film.title)**\n\n\(film.spoken)"
            // Key-word marks are for the screen only; a table becomes readable lines ("Term: … Definition: …"), never pipes.
            case .text(let t):
                func words(_ t: String) -> String { Highlights.strip(MarkdownTable.plainText(t)).trimmingCharacters(in: .whitespacesAndNewlines) }
                guard keepPictures, t.range(of: "<svg", options: .caseInsensitive) != nil else { return words(Drawing.withoutPictures(t)) }
                return Drawing.parts(t).map { part in
                    switch part {
                    case .prose(let p): return words(p)
                    case .code(let c): return "```\n\(c)\n```"
                    case .picture(let svg, _): return "```svg\n\(svg)\n```"
                    }
                }.joined(separator: "\n\n")
            }
        }.filter { !$0.isEmpty }.joined(separator: pieces.count > 1 ? "\n\n" : " ")
    }

    private static func appendText(_ s: String, to pieces: inout [Piece]) {
        if !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { pieces.append(.text(s)) }
    }

    private static func attributes(_ s: String) -> [String: String] {
        var out: [String: String] = [:]
        let ns = s as NSString
        for m in attribute.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out[ns.substring(with: m.range(at: 1)).lowercased()] = ns.substring(with: m.range(at: 2))
        }
        return out
    }
}
