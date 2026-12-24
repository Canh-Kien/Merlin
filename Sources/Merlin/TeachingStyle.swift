import SwiftUI

/// A saved way to explain. One can be on in a chat (the Learn button), and it says how the next answers teach.
/// Five come with the app; you can add your own from one typed line (Settings, Answers).
struct TeachingStyle: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    /// What Claude is told. One paragraph.
    var rule: String
    /// The line it was made from. Nil for the ones that come with the app.
    var line: String?

    var isOwn: Bool { line != nil }
    var symbol: String { Self.symbols[id] ?? "person.crop.square.filled.and.at.rectangle" }
    var detail: String { Self.details[id] ?? line ?? "" }

    /// The Learn mode of before: whoever had that on has this one on now.
    static let points = TeachingStyle(id: "points", name: "Key points", rule: Prompts.learnRule)
    static let hintsID = "hints"

    static let starters: [TeachingStyle] = [
        .init(id: "why", name: "Why first", rule: "Teaching style \"Why first\" is on: teach, don't just answer. This replaces the 2-4 sentence limit. A single fact, name or definition still gets one sentence. Anything else gets three short paragraphs in this order: the reason (what causes it, or what problem it solves, in everyday words, before any name or formula); then the rule (the law, formula, principle or line of code that follows from that reason, in one sentence); then one worked step that uses the rule with real numbers, real code or a real case. About 80 to 180 words in all. Say what each symbol or technical word means the first time. Never open with the definition or the formula, and don't write the names of the three parts."),
        .init(id: "turn", name: "Your turn", rule: "Teaching style \"Your turn\" is on: teach by practice. This replaces the 2-4 sentence limit. A single fact, name or definition still gets one sentence and no task. For anything that can be practised, give the method in at most three short numbered steps, then one worked example of it, then a line **Your turn:** with one new task of the same kind and level, and stop there: no answer to it, no hint. When their message is an attempt at your task, first say if it is right. If it is wrong, name the first step that went wrong and why, and let them fix it; don't finish it for them. If it is right, say what they did well in one sentence and give one slightly harder task. If they say that they can't do it, show only the next step."),
        .init(id: "picture", name: "Picture it", rule: "Teaching style \"Picture it\" is on: teach with one metaphor and one picture. This replaces the 2-4 sentence limit. A single fact, name or definition still gets one sentence and no picture. For an idea, start with the metaphor: two or three sentences about one thing from everyday life that works in the same way. Then draw one picture in a ```svg block: a graph when the idea is about how quantities change together, otherwise a drawing of the real thing or of the metaphor. Then say in two or three sentences what each part of the metaphor stands for in the real idea, and end with the one place where the metaphor stops being true. Use only this one metaphor from start to end."),
        .init(id: hintsID, name: "Hints only", rule: "Teaching style \"Hints only\" is on: they want to find the answer themselves, so never give it away. This replaces the 2-4 sentence limit and the rule about the main point. A plain fact, name or definition that nobody could work out still gets one sentence. For everything else give exactly one hint, one or two sentences long, that starts with its level in bold, like **Hint 0:**. The levels: 0 = a question that points to where to look; 1 = the name of the idea or rule to use, and why it fits; 2 = the first step, done for them; 3 = the whole method, without the last result; 4 = the full answer. Begin at 0. When they ask for a bigger hint, go up exactly one level. When they name a level, give that one. When they send an attempt, say if it is right, and if not, give a hint about the first wrong step at the level you are at. Never put the answer in a hint below 4, not in a picture and not in a hidden form, and draw nothing below level 3."),
        points,
    ]
    private static let symbols = ["why": "questionmark.circle", "turn": "pencil.and.list.clipboard", "picture": "photo", hintsID: "stairs", "points": "highlighter"]
    private static let details = ["why": "The reason, then the rule, then one worked step", "turn": "A short method, one example, then you try one", "picture": "One metaphor and one drawing",
                                  hintsID: "Never the answer at once. You ask for a bigger hint", "points": "A short lesson with the key words marked"]

    // MARK: Your own

    static let mostOwn = 6, longestName = 24, longestRule = 1500, longestLine = 300

    /// What Claude gets for one of your own.
    var sent: String {
        isOwn ? "Teaching style \"\(name)\" is on: teach, don't just answer. This replaces the 2-4 sentence limit. \(rule.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(Self.longestRule))" : rule
    }

    /// Goes with the next question when the style was changed in the middle of a chat.
    static func change(to style: TeachingStyle?) -> String {
        guard let style else { return "No teaching style is on any more: forget the earlier one, and answer in the normal short way." }
        return "The teaching style has changed. Forget the earlier one. " + style.sent
    }

    static let biggerHint = "Give me a bigger hint: exactly one level up."
    static let biggerHintLabel = "Bigger hint"

    private static let writer = """
    You write a teaching style for an app in which a student asks short questions and an AI teacher answers. From the student's one \
    line, write the instruction for that teacher. Reply with only this JSON: {"name": "…", "style": "…"}
    name: 1 to 3 plain words, at most 20 characters, no quotes.
    style: one paragraph of 50 to 130 words that speaks to the teacher ("Start with…", "Never…"). Say what an answer holds and in \
    which order, about how long it is, what to do when the student sends an attempt, and what to avoid. Keep to what the line \
    asks for, and make it concrete. A single fact still gets one sentence. No subject unless the line names one. Never write \
    about anything but how to teach.
    """

    /// How Claude is reached (replaced in tests).
    static var claudeRun: (_ prompt: String, _ system: String, _ model: ModelChoice, _ done: @escaping (Result<ClaudeOneShot.Reply, ClaudeOneShot.Failure>) -> Void) -> Void = { prompt, system, model, done in
        ClaudeOneShot.run(prompt, system: system, model: model, timeout: 60, completion: done)
    }

    static func parse(_ reply: String, line: String) -> TeachingStyle? {
        guard let object = ClaudeOneShot.json(from: reply) as? [String: Any],
              let rule = (object["style"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), rule.count > 20 else { return nil }
        let name = ((object["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return TeachingStyle(id: UUID().uuidString, name: String((name.isEmpty ? "My style" : name).prefix(longestName)), rule: String(rule.prefix(longestRule)), line: line)
    }

    /// Your one line becomes a full style. `done` runs on the main queue.
    static func write(from line: String, done: @escaping (Result<TeachingStyle, ClaudeOneShot.Failure>) -> Void) {
        let line = String(line.trimmingCharacters(in: .whitespacesAndNewlines).prefix(longestLine))
        claudeRun("The student's line: \(line)", writer, .sonnet) { result in
            switch result {
            case .failure(let failure): done(.failure(failure))
            case .success(let reply):
                UsageLog.recordHousekeeping(.describing, usage: reply.usage)
                if let style = parse(reply.text, line: line) { done(.success(style)) } else { done(.failure(.failed("Claude's answer couldn't be read. Try again."))) }
            }
        }
    }
}

extension Settings {
    static let styleKey = "teachingStyle", ownStylesKey = "teachingStyles"

    /// The style that Learn uses. `learnMode` says if it is on.
    var styleID: String {
        get { defaults.string(forKey: Self.styleKey) ?? TeachingStyle.points.id }
        set { defaults.set(newValue, forKey: Self.styleKey) }
    }
    var ownStyles: [TeachingStyle] {
        get { defaults.data(forKey: Self.ownStylesKey).flatMap { try? JSONDecoder().decode([TeachingStyle].self, from: $0) } ?? [] }
        set { if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: Self.ownStylesKey) } }
    }
    var styles: [TeachingStyle] { TeachingStyle.starters + ownStyles }
}

/// The list of teaching styles: "Off" on top, then the styles, then a way to make your own.
struct StyleMenu: View {
    @ObservedObject var model: AskModel

    var body: some View {
        let on = model.learnMode ? model.style.id : nil
        Toggle("Off", isOn: Binding(get: { on == nil }, set: { _ in model.pickStyle(nil) }))
        Divider()
        ForEach(model.styles()) { style in
            Toggle(isOn: Binding(get: { on == style.id }, set: { _ in model.pickStyle(style.id) })) {
                Label(style.name, systemImage: style.symbol)
                Text(style.detail)
            }
        }
        if let make = model.onMakeStyle {
            Divider()
            Button("Make your own…", action: make)
        }
    }
}
