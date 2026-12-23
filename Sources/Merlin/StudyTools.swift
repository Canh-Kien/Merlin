import Foundation

/// The learning tools of a chat. One can be on at a time; it says how the next answers are made, and which model makes them.
enum StudyTool: String, CaseIterable, Identifiable {
    case research, practice, simplify, mark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .research: return "Research"
        case .practice: return "Practice"
        case .simplify: return "Simplify"
        case .mark: return "Mark my work"
        }
    }

    var symbol: String {
        switch self {
        case .research: return "globe"
        case .practice: return "list.number"
        case .simplify: return "textformat.size"
        case .mark: return "checkmark.rectangle.portrait"
        }
    }

    /// One line, for the menu and the help text.
    var detail: String {
        switch self {
        case .research: return "Searches online and links every fact"
        case .practice: return "Exam questions with hidden answers"
        case .simplify: return "Says it in simpler words"
        case .mark: return "Finds where you lose marks"
        }
    }

    /// The three levels, easiest first. Empty: the tool has none.
    var levels: [String] {
        switch self {
        case .practice: return ["Easy", "Medium", "Hard"]
        case .simplify: return ["Basic", "Standard", "Technical"]
        case .research, .mark: return []
        }
    }

    /// The level before you pick one.
    var firstLevel: Int { self == .practice ? 1 : 0 }

    /// Practice questions need the strongest model. The others use Sonnet, whatever the menu bar says.
    var model: ModelChoice { self == .practice ? .opus : .sonnet }

    /// Research can't work without the web, so it has it even when web search is off for normal chats.
    func web(setting: Bool) -> Bool { self == .research || setting }

    /// In the empty question box.
    var placeholder: String {
        switch self {
        case .research: return "What should I look up?"
        case .practice: return "Which topic? How many questions?"
        case .simplify: return "What should I put more simply?"
        case .mark: return "Add a photo of your work, or type it"
        }
    }

    /// What Return on an empty box asks, when there is something highlighted, snipped, attached or said to work on.
    var emptyPrompt: String {
        switch self {
        case .research: return "Research this."
        case .practice: return "Give me practice questions on this."
        case .simplify: return "Put this more simply."
        case .mark: return "Mark my work."
        }
    }

    /// Added to the system prompt. It comes last, so it wins over the short-answer rules.
    func rule(level: Int) -> String {
        let own: String
        switch self {
        case .research: own = Self.researchRule
        case .practice: own = Self.practiceRule(level)
        case .simplify: own = Self.simplifyRule(level)
        case .mark: own = Self.markRule
        }
        return own + "\n" + Self.followUpRule
    }

    /// The parts of the system prompt this tool always needs.
    var features: Prompts.Features { self == .research ? [] : [.maths, .table] }

    /// The tool stays on until you turn it off, so an ordinary follow-up must still get an ordinary answer.
    static let followUpRule = "If a later message is an ordinary follow-up question about what is already here, and not a new job of this kind, just answer it normally and briefly."

    private static let researchRule = """
        RESEARCH is on. This replaces the 2-4 sentence limit and the "Sources:" rule. Always search the web, and open the best pages: \
        read at least three good ones (official, academic or well-known sources first), even when you think you know the answer. \
        Start with the answer in one or two sentences. Then give the facts that support it as short bullets, each with its own \
        markdown link right after the fact, like ([BBC](https://…)). Only link pages you opened, and only for what they say. \
        If sources disagree, say so in one line and give both. If you could not find something, say that too. Aim for 120-300 words.
        """

    private static func practiceRule(_ level: Int) -> String {
        let hard = [
            "EASY: one idea per question, familiar settings, numbers that work out cleanly, 1-3 marks each.",
            "MEDIUM: normal exam standard: two or three steps, some chosen data to read, 3-5 marks each.",
            "HARD: the last questions of a real paper: several ideas joined, an unfamiliar setting, no hints about the method, 5-9 marks each.",
        ][min(max(level, 0), 2)]
        return """
            PRACTICE QUESTIONS is on. This replaces the 2-4 sentence limit. Write exam-style questions on what they highlighted, attached \
            or asked about, in the style of their exam board if you know it (otherwise UK A-level). Unless they say how many: 3 questions. \
            Level: \(hard)
            Mix the kinds: at least one in words, and at least one that uses a diagram, graph or table when the topic has one. Draw it \
            as an exam paper does: black lines on white, clear labels, no colour unless it carries meaning, and never the answer in it.
            Format, for each question:
            **Question 1** (4 marks)
            the question, with parts (a), (b) and their marks when it has them; then the diagram, if any; then
            <answer>
            the full worked answer, one line per mark, each line ending with its mark like *[1]*, then "Common mistake:" in one line
            </answer>
            Solve each question fully in your thinking first and check the numbers and units, so that question, diagram and answer agree. \
            Write nothing about the answer outside <answer>. No introduction, and no closing line.
            """
    }

    private static func simplifyRule(_ level: Int) -> String {
        let how = [
            "BASIC: everyday words only, no technical terms at all. Explain it with one single metaphor from daily life and stay with it to the end. 60-120 words.",
            "STANDARD: plain sentences, and keep the key terms: say what each one means in a few plain words the first time. 80-160 words.",
            "TECHNICAL: the exact words that an exam mark scheme expects, in full sentences, with every key term used correctly and in bold. No metaphor. 80-160 words.",
        ][min(max(level, 0), 2)]
        return """
            SIMPLIFY is on. This replaces the 2-4 sentence limit. Say again what they highlighted, attached or asked about, at this level. \(how)
            Keep every idea that matters and stay correct: where the simple version leaves something out that would mislead them, say so in \
            one short sentence. Only the text itself: no introduction and no question at the end.
            """
    }

    private static let markRule = """
        MARK MY WORK is on. This replaces the 2-4 sentence limit. They send their own working (a photo of a page, or typed). Read all of it \
        first. Solve each question yourself in your thinking before you judge, and mark like an examiner: give method marks and carry errors \
        forward. Use the marks on the page; with none, estimate them and say "about".
        Answer as a short list, one part for each question:
        **Question 2 · 3 of 5 marks**
        their working, line by line exactly as they wrote it, as a numbered list. Put ✓ after a line that is right. On the line where the \
        mark is lost put ✗, then in the same line say in a few words what went wrong and write that line as it should be.
        Then "To get full marks:" and one sentence.
        A question with full marks needs only its heading and "All correct." If you cannot read a line, write (I can't read this) and never \
        guess it. If there is no working to mark, ask for a clear photo in one sentence. End with one line: "Total: x of y".
        """
}

/// A tool with the level it was set to: what one session of a chat is made for.
struct ToolMode: Equatable {
    let tool: StudyTool
    let level: Int

    /// Above the question it went with: "Practice · Hard".
    var label: String { tool.levels.indices.contains(level) ? "\(tool.title) · \(tool.levels[level])" : tool.title }
    var rule: String { tool.rule(level: level) }
}
