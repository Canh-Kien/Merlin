import Foundation

/// Old chats hold the JSON of features Merlin no longer has: graphs, quizzes, calendar cards, boards, 3D scenes
/// (<graph>{json}</graph> and so on) and saved diagrams (<visual …/>). Here each becomes readable plain words, so an
/// old chat still opens. The stored chat is not changed.
enum OldBlocks {
    private static let names = "graph|quiz|event|board|scene"

    /// A finished block, or one that never closed, with the ``` fence around it. A finished one needs its closing tag
    /// and a body in braces. One that never closed needs a body that starts `{"key":`, so code such as
    /// `Result<Event> {` and ordinary XML or HTML in an answer are left as written.
    private static let block = try! NSRegularExpression(
        pattern: "(?:```[A-Za-z]*[ \\t]*\\n\\s*)?<(\(names))\\b[^>]*>\\s*"
            + "(?:(?=\\{)((?:(?!<\\1\\b).)*?)</\\1\\s*>(?:\\s*```)?"
            + "|(?=\\{\\s*\"[^\"\\n]*\"\\s*:)(.*)$)",
        options: [.dotMatchesLineSeparators, .caseInsensitive])
    private static let visual = try! NSRegularExpression(pattern: #"<visual\b[^>]*\bfile\s*=[^>]*>(?:\s*</visual\s*>)?"#,
                                                         options: [.caseInsensitive])

    static func readable(_ answer: String) -> String {
        guard answer.contains("<") else { return answer }
        let ns = answer as NSString
        let out = NSMutableString(string: answer)
        for m in block.matches(in: answer, range: NSRange(location: 0, length: ns.length)).reversed() {
            let kind = ns.substring(with: m.range(at: 1)).lowercased()
            let body = ns.substring(with: m.range(at: m.range(at: 2).location == NSNotFound ? 3 : 2))
            out.replaceCharacters(in: m.range, with: "\n" + words(kind, body) + "\n")
        }
        visual.replaceMatches(in: out, range: NSRange(location: 0, length: out.length), withTemplate: "")
        let result = out as String
        return result == answer ? answer
            : result.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func words(_ kind: String, _ body: String) -> String {
        let what = ["graph": "a graph", "quiz": "a quiz", "event": "a calendar event",
                    "board": "a diagram", "scene": "a 3D scene"][kind] ?? "a picture"
        let none = "[\(what) was shown here]"
        guard let data = body.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return none }

        func text(_ d: [String: Any], _ keys: String...) -> String? {
            for key in keys {
                if let s = d[key] as? String {
                    let t = Highlights.strip(s).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { return t }
                }
            }
            return nil
        }
        func list(_ keys: String...) -> [[String: Any]] {
            for key in keys { if let a = root[key] as? [Any] { return a.compactMap { $0 as? [String: Any] } } }
            return []
        }
        func head(_ label: String, _ title: String?) -> String { title.map { "\(label): \($0)" } ?? none }

        var lines: [String] = []
        switch kind {
        case "quiz":
            lines.append(head("Quiz", text(root, "title") ?? "questions and answers"))
            for (i, q) in list("questions").enumerated() {
                guard let question = text(q, "q", "question") else { continue }
                lines.append("\(i + 1). \(question)")
                let options = (q["options"] as? [Any])?.map { Highlights.strip("\($0)") } ?? []
                lines += options.map { "- \($0)" }
                var answer = text(q, "answer")
                if let n = q["answer"] as? NSNumber, options.indices.contains(n.intValue) { answer = options[n.intValue] }
                if let answer { lines.append("Answer: \(answer)") }
                if let why = text(q, "why") { lines.append(why) }
            }
        case "event":
            lines.append(head("Calendar event", text(root, "title")))
            let times = ["start", "end"].compactMap { text(root, $0) }.compactMap { date($0, allDay: root["allDay"] as? Bool ?? false) }
            if !times.isEmpty { lines.append(times.joined(separator: " to ")) }
        case "board":
            lines.append(head("Diagram", text(root, "title") ?? "boxes and steps"))
            for node in list("n", "nodes") {
                guard let title = text(node, "t", "title") else { continue }
                lines.append("- " + [title, text(node, "sub", "s")].compactMap { $0 }.joined(separator: ": "))
            }
            lines += list("s", "steps").compactMap { text($0, "c", "caption") }
        case "scene":
            var labels: [String] = []
            for part in list("p", "parts") {
                if let label = text(part, "x", "text") { labels.append(label) }
            }
            let caption = text(root, "cap", "caption")
            guard caption != nil || !labels.isEmpty else { return none }
            lines.append("3D scene: " + [caption, labels.isEmpty ? nil : "(\(labels.joined(separator: ", ")))"].compactMap { $0 }.joined(separator: " "))
        default: // graph
            lines.append(head("Graph", text(root, "title") ?? text(root, "caption")))
            let axes = [("x", "Across"), ("y", "Up")].compactMap { key, label in
                (root[key] as? [String: Any]).flatMap { text($0, "label") }.map { "\(label): \($0)." }
            }
            if !axes.isEmpty { lines.append(axes.joined(separator: " ")) }
            let shown = ["plots", "lines", "points", "areas"].flatMap { list($0).compactMap { text($0, "label", "name") } }
            if !shown.isEmpty { lines.append("Shows: " + shown.joined(separator: ", ")) }
            if text(root, "title") != nil, let caption = text(root, "caption") { lines.append(caption) }
        }
        return lines.joined(separator: "\n")
    }

    private static func date(_ iso: String, allDay: Bool) -> String? {
        guard let date = ISO8601DateFormatter().date(from: iso) else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateStyle = .medium
        f.timeStyle = allDay ? .none : .short
        return f.string(from: date)
    }
}
