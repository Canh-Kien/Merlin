import AppKit

extension FeatureTests {
    /// The study tools: which model and rules each one uses, its levels, how the chat turns it on, and the covered answers.
    @MainActor
    static func toolChecks(_ check: (String, Bool) -> Void) {
        check("tools: practice questions and videos use Opus, the others Sonnet",
              StudyTool.practice.model == .opus && StudyTool.video.model == .opus && StudyTool.allCases.filter { $0 != .practice && $0 != .video }.allSatisfy { $0.model == .sonnet })
        check("tools: only Research searches when web search is off", StudyTool.allCases.filter { $0.web(setting: false) } == [.research]
              && StudyTool.allCases.allSatisfy { $0.web(setting: true) })
        check("tools: every level has its own rules", [StudyTool.practice, .simplify].allSatisfy { tool in Set((0..<3).map(tool.rule)).count == 3 })
        check("tools: a level that doesn't exist changes nothing", StudyTool.practice.rule(level: 9) == StudyTool.practice.rule(level: 2)
              && ToolMode(tool: .practice, level: 9).label == "Practice")
        check("tools: the label names the level", ToolMode(tool: .practice, level: 2).label == "Practice · Hard" && ToolMode(tool: .mark, level: 0).label == "Mark my work")
        let prompt = ClaudeSession(model: .sonnet, webSearch: true, mode: ToolMode(tool: .research, level: 0)).startingSystemPrompt
        check("tools: a tool's rules come last in the prompt", prompt.hasSuffix(StudyTool.research.rule(level: 0)))
        check("tools: a normal chat has none of them", !ClaudeSession(model: .sonnet, webSearch: true).startingSystemPrompt.contains("RESEARCH is on"))

        // The levels you picked are remembered, one for each tool.
        do {
            let suite = "merlin.tools.test.\(UUID().uuidString)"
            let d = UserDefaults(suiteName: suite)!
            defer { d.removePersistentDomain(forName: suite) }
            let s = Settings(defaults: d)
            check("tools saved: Practice starts at Medium, Simplify at Basic", s.toolLevel(.practice) == 1 && s.toolLevel(.simplify) == 0)
            s.setToolLevel(2, for: .practice)
            check("tools saved: a level stays, for that tool only", Settings(defaults: d).toolLevel(.practice) == 2 && s.toolLevel(.simplify) == 0)
            d.set(7, forKey: "toolLevel.simplify")
            check("tools saved: a value that makes no sense is ignored", s.toolLevel(.simplify) == 0)
        }

        // In a chat.
        func chat(_ text: String) -> (AskModel, () -> [String]) {
            let model = AskModel(selection: Selection(text: text, appName: "Safari", context: ContextBox(resolved: nil), pid: 0, mouse: .zero), footnote: "")
            var sent: [String] = []
            model.onAsk = { sent.append($0) }
            return (model, { sent })
        }
        let (model, sent) = chat("supply shifts right")
        var levels: [String] = []
        model.onToolLevel = { levels.append("\($1.rawValue) \($0)") }
        model.learnMode = true
        model.pick(.practice)
        check("tools: a click turns it on, at its level", model.toolMode == ToolMode(tool: .practice, level: 1))
        check("tools: Learn waits while a tool is on", !model.learnApplies)
        model.setLevel(2)
        model.setLevel(3)
        check("tools: the level changes and is remembered", model.toolMode?.level == 2 && levels == ["practice 2"])
        model.submit()
        check("tools: Return on an empty box uses what you highlighted", sent() == ["Give me practice questions on this."])
        check("tools: the question says which tool it used", model.turns.last?.tool == "Practice · Hard")
        model.pick(.simplify)
        check("tools: only one is on at a time", model.toolMode?.tool == .simplify)
        model.pick(.simplify)
        check("tools: a second click turns it off, and Learn is back", model.toolMode == nil && model.learnApplies)
        model.finishTurn()
        model.pick(.practice)
        model.setLevel(2)
        model.submit()
        check("tools: a stray Return after the answer starts no second job", sent().count == 1 && !model.toolHasMaterial)
        model.setLevel(0)
        model.submit()
        check("tools: at another level it does", sent().count == 2)
        let (blank, none) = chat("")
        blank.pick(.practice)
        blank.submit()
        check("tools: with nothing to work on, an empty box sends nothing", none().isEmpty && blank.turns.isEmpty)

        // Covered answers.
        let two = "**Question 1** (2 marks)\nFind x.\n<answer>\nx = 3 *[2]*\n</answer>\n\n**Question 2** (1 mark)\nWhy?\n<answer>\nBecause.\n</answer>"
        check("covered: each answer is its own piece", Answer.pieces(two) == [
            .text("**Question 1** (2 marks)\nFind x.\n"), .covered("x = 3 *[2]*", done: true),
            .text("\n\n**Question 2** (1 mark)\nWhy?\n"), .covered("Because.", done: true)])
        var leaked = false, tags = false
        for n in 1...two.count { // as it streams, nothing of an answer may show, and no half-written tag
            for piece in Answer.pieces(String(two.prefix(n)), hidePartial: true) {
                if case .text(let t) = piece {
                    leaked = leaked || t.contains("x = 3") || t.contains("Because")
                    tags = tags || t.contains("<")
                }
            }
        }
        check("covered: no answer shows while it is written", !leaked)
        check("covered: no half of a tag shows while it is written", !tags)
        check("covered: a stopped answer can still be opened", Answer.pieces("Q\n<answer>\nhalf") == [.text("Q\n"), .covered("half", done: true)])
        check("covered: the word in a sentence covers nothing", Answer.pieces("Write it in <answer> tags.") == [.text("Write it in <answer> tags.")])
        check("covered: copied and saved text has the answers, without tags",
              Answer.plainText(two) == "**Question 1** (2 marks)\nFind x.\n\n**Answer:**\n\nx = 3 *[2]*\n\n**Question 2** (1 mark)\nWhy?\n\n**Answer:**\n\nBecause.")
        check("covered: a kept note covers them again", Answer.hasCovered(Answer.plainText(two, keepCovers: true)) && Answer.pieces(Answer.plainText(two, keepCovers: true)).count == 4)
        let code = "```xml\n<answer>\n42\n</answer>\n```\nThat is all."
        check("covered: in a code block it is only code", Answer.pieces(code) == [.text(code)] && !Answer.hasCovered(code))

        // A new session hears the practice questions whole, also after other turns, and knows which pictures are old.
        let set = String(repeating: "q", count: 3000) + " end"
        let told = Prompts.first(app: "Safari", selection: "x", context: nil, question: "?", earlier: [("a", set + "\n\n" + Answer.answerHeading), ("b", "short")])
        check("tools: a tool change keeps the practice questions whole", told.contains(set))
        let photo = { (name: String) in AskModel.Attachment(images: [Data([1])], thumb: nil, name: name) }
        let note = FileAttach.note([photo("page1.jpg"), photo("page2.jpg")], firstImage: 2, carried: 1)
        check("tools: a new session knows which photo is the new one", note.contains("earlier questions") && note.contains("(image 2)")
              && note.range(of: "New, sent with this question")!.lowerBound < note.range(of: "page2.jpg")!.lowerBound
              && note.range(of: "page1.jpg")!.lowerBound < note.range(of: "New, sent")!.lowerBound && note.contains("“page2.jpg”: image 3"))
        check("tools: with nothing from before, the note stays as it was", FileAttach.note([photo("p.jpg")], carried: 0) == FileAttach.note([photo("p.jpg")]))
    }
}
