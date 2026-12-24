import AppKit

/// The words you highlight in an answer of the chat itself, to ask about just those.
enum AnswerPart {
    /// What stands in the text where an equation is drawn.
    private static let picture = "\u{FFFC}"
    static let longest = 4000

    /// The highlighted words, with each equation as its LaTeX. `shown` is the paragraph as it is on screen, `answers` are what
    /// it can come from (the newest last). `place`: which one it is of the lines on screen that look the same, from the top.
    /// Nil: only space.
    static func words(_ shown: String, _ range: NSRange, answers: [String], place: (index: Int, of: Int)? = nil) -> String? {
        let all = shown as NSString
        guard range.length > 0, NSMaxRange(range) <= all.length else { return nil }
        var part = all.substring(with: range)
        if part.contains(picture) {
            let before = all.substring(to: range.location).components(separatedBy: picture).count - 1
            // "1. $2x = 4$" and "2. $x = 2$" look the same without their equations. If it isn't clear which one it is, none is
            // better than the wrong one.
            let found = answers.flatMap { sources(of: shown, in: $0) }
            let formulas = Set(found).count == 1 ? found[0] : place.flatMap { $0.of == found.count && found.indices.contains($0.index) ? found[$0.index] : nil }
            var pieces = part.components(separatedBy: picture)
            for i in pieces.indices.dropLast() {
                let k = before + i
                pieces[i] += formulas.flatMap { $0.indices.contains(k) ? "$\($0[k])$" : nil } ?? "(formula)"
            }
            part = pieces.joined()
        }
        part = part.trimmingCharacters(in: .whitespacesAndNewlines)
        return part.isEmpty ? nil : part.count > longest ? part.prefix(longest) + "…" : part
    }

    /// The equations of every line that looks like `shown`, from the top.
    private static func sources(of shown: String, in answer: String) -> [[String]] {
        func squeeze(_ s: String) -> String { s.filter { !$0.isWhitespace } }
        let wanted = squeeze(shown)
        func matches(_ lines: [String]) -> [[String]] {
            lines.compactMap { line in
                var plain = "", formulas: [String] = []
                for piece in MathRender.inlinePieces(Highlights.withoutMarkers(line)) {
                    switch piece {
                    case .text(let t): plain += String(MarkdownText.inline(t).characters)
                    case .inline(let l), .block(let l), .auto(let l, _):
                        guard MathRender.render(l, size: 15, display: false, dark: true).image != nil else { continue }
                        plain += picture
                        formulas.append(l)
                    }
                }
                return !formulas.isEmpty && squeeze(plain) == wanted ? formulas : nil
            }
        }
        return answer.components(separatedBy: "\n\n").flatMap { block -> [[String]] in
            // Each line, or run of lines, that is drawn as one text; and the cells of a table.
            let lines = block.components(separatedBy: "\n"), rows = lines.filter { MarkdownTable.hasPipe($0) }
            let found = matches(MarkdownText.lines(block).map(\.text).filter { !MarkdownTable.hasPipe($0) }) + matches(rows.flatMap(MarkdownTable.cells))
            return found.isEmpty ? matches(lines) : found
        }
    }

    /// What is highlighted in this window's answers now. A field you type in is not an answer.
    /// `start`: where the drag began, in the window. Words that were highlighted before don't count when you press something else.
    static func highlighted(in window: NSWindow, from start: NSPoint, answers: [String]) -> String? {
        guard let text = window.firstResponder as? NSTextView, !text.isEditable,
              text.convert(text.bounds, to: nil).insetBy(dx: -8, dy: -8).contains(start) else { return nil }
        return words(text.string, text.selectedRange(), answers: answers, place: place(of: text, in: window))
    }

    /// Which one this line is of those with the same text on screen, from the top (cells of a table row: from the left).
    private static func place(of text: NSTextView, in window: NSWindow) -> (index: Int, of: Int)? {
        func fields(_ v: NSView) -> [NSTextField] { (v as? NSTextField).map { [$0] } ?? v.subviews.flatMap(fields) }
        guard text.string.contains(picture), let content = window.contentView else { return nil }
        typealias Line = (field: NSTextField, frame: NSRect)
        func isBefore(_ a: Line, _ b: Line) -> Bool {
            let sameRow = abs(a.frame.midY - b.frame.midY) < min(a.frame.height, b.frame.height) / 2
            return sameRow ? a.frame.minX < b.frame.minX : a.frame.midY > b.frame.midY
        }
        let alike: [NSTextField] = fields(content).filter { $0.isSelectable && $0.stringValue == text.string }
        let same: [Line] = alike.map { ($0, $0.convert($0.bounds, to: nil)) }.sorted(by: isBefore)
        return same.firstIndex { text.isDescendant(of: $0.field) }.map { ($0, same.count) }
    }

    /// How the question stands in the chat, the saved chat and its search: the part first, then your words.
    static func lead(_ part: String) -> String { "“" + (part.count > 240 ? part.prefix(240) + "…" : part) + "”\n\n" }

    static let emptyQuestion = "Explain this part."

    static func prompt(_ part: String, _ question: String) -> String {
        "The question is about this part of your answer:\n\"\"\"\n\(part)\n\"\"\"\n\n\(question)"
    }
}
