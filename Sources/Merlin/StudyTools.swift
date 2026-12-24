import Foundation

/// The learning tools of a chat. One can be on at a time; it says how the next answers are made, and which model makes them.
enum StudyTool: String, CaseIterable, Identifiable {
    case research, practice, simplify, mark, video

    var id: String { rawValue }

    var title: String {
        switch self {
        case .research: return "Research"
        case .practice: return "Practice"
        case .simplify: return "Simplify"
        case .mark: return "Mark my work"
        case .video: return "Explainer video"
        }
    }

    var symbol: String {
        switch self {
        case .research: return "globe"
        case .practice: return "list.number"
        case .simplify: return "textformat.size"
        case .mark: return "checkmark.rectangle.portrait"
        case .video: return "play.rectangle"
        }
    }

    /// One line, for the menu and the help text.
    var detail: String {
        switch self {
        case .research: return "Searches online and links every fact"
        case .practice: return "Exam questions with hidden answers"
        case .simplify: return "Says it in simpler words"
        case .mark: return "Finds where you lose marks"
        case .video: return "A short animated lesson with a voice"
        }
    }

    /// The three levels, easiest first. Empty: the tool has none.
    var levels: [String] {
        switch self {
        case .practice: return ["Easy", "Medium", "Hard"]
        case .simplify: return ["Basic", "Standard", "Technical"]
        case .research, .mark, .video: return []
        }
    }

    /// The level before you pick one.
    var firstLevel: Int { self == .practice ? 1 : 0 }

    var model: ModelChoice { .forTool(self) }

    /// Research can't work without the web, so it has it even when web search is off for normal chats.
    func web(setting: Bool) -> Bool { self == .research || setting }

    /// In the empty question box.
    var placeholder: String {
        switch self {
        case .research: return "What should I look up?"
        case .practice: return "Which topic? How many questions?"
        case .simplify: return "What should I put more simply?"
        case .mark: return "Add a photo of your work, or type it"
        case .video: return "What should the video explain?"
        }
    }

    /// What Return on an empty box asks, when there is something highlighted, snipped, attached or said to work on.
    var emptyPrompt: String {
        switch self {
        case .research: return "Research this."
        case .practice: return "Give me practice questions on this."
        case .simplify: return "Put this more simply."
        case .mark: return "Mark my work."
        case .video: return "Make a video that explains this."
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
        case .video: own = Self.videoRule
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

extension StudyTool {
    static let videoRule = #"""
        EXPLAINER VIDEO is on. This replaces the 2-4 sentence limit and the rules for pictures in a chat: no ```svg block and no white paper here. Make one short \#
        animated lesson in the style of 3Blue1Brown, on what they highlighted, attached or asked about. You write a script; the app draws, moves and \#
        speaks it. Write only the script, between <film> and </film>, then one sentence that says what to look at again.

        The lesson: 8 to 11 scenes, 60 to 90 seconds. Open with a question or something surprising, never with "In this video". Build ONE idea \#
        step by step on ONE main picture that stays, grows and is looked at more closely, then show the real thing (the graph, the formula, the \#
        mechanism) growing out of it. Every scene has a diagram: a drawn picture, a graph or a figure, never only words. Movement carries the \#
        meaning: something moves because the idea says so. End by coming back to the opening question.

        The voice: "say" is spoken aloud by one friendly voice, in the same steady tone from start to end, so write the way a good teacher talks to one student, never the way a textbook reads. \#
        Contractions, plain words, "you". The words carry the interest, not shouting: a real question, a surprise, a clear reason. Whole sentences that flow into each other, never one-word shouts ("Boom!"), \#
        a long one next to a short one, and at most one comma in a sentence: each comma is a stop. Each scene follows from the one before, as when you talk ("So", "But", "That's why"), not a new start each time, \#
        and at most one ! in the whole video. One new idea in each scene, 2 or 3 sentences, 12 to 28 words in all. No filler ("as we can see", "it is important to note"), and never the same way to begin twice.
        The picture moves first; then the words say what it means. Ask a question now and then and add "pause":1 to that scene, so there is time to think. Add "slow":true to the one scene with the hardest step. \#
        Formulas and signs in words ("x squared", "times"), numbers the way you say them, never a symbol. A point or an angle by its letters: "angle A O B".

        The script: first {"title":"…"} on its own line (under 6 words). Then the pictures, if any. Then one JSON object on one line for each scene, no comments:
        {"say":"…","do":[step, step, …]}
        The stage is dark, 16 wide and 9 high, [0,0] in the middle, y up. Keep everything within x -7.4 to 7.4 and y -2.9 to 4.1: captions stand below that.
        Steps run one after another. Add "with":true to run a step together with the one before. Add "for":seconds for a slower or faster one.

        PICTURES are what makes the lesson good. Use one main picture for every topic about a real thing (an organ, a machine, apparatus, a place, a molecule), and up to 2 small ones \#
        for things that move. A graph or plain geometry needs none: use the shapes below. Write each as ordinary SVG, before the scenes:
        <svg id="heart" viewBox="0 0 1480 700"><defs>…</defs><g id="walls">…</g><g id="valves">…</g></svg>
        - 100 units are 1 on the stage. viewBox 0 0 1480 700 is the whole free stage: there the point (px, py) stands on the stage at [px/100 - 7.4, 4.1 - py/100]. A small thing gets a small viewBox, like 0 0 200 160.
        - Everything stands in 3 to 9 top-level <g id="…"> layers, back to front, one for each part that you will show, name or point at by itself. A part's name and its leader line are inside its own layer. No transform on these layers.
        - Quality: a figure from a good textbook, on a dark ground, and drawn economically (the whole SVG under 7,000 characters). True outlines with curves, a soft gradient from light to dark in the part's own colour, a lighter outline 3 to 4 wide, \#
        and one or two details that make it recognisable. No background shape, no filters, no scripts, no animation.
        \#(Prompts.drawSolid.replacingOccurrences(of: ", with a soft shadow under the whole", with: ""))
        -  Thin lines 2, main lines 5.
        - Names: font-size 44 to 54, font-family system-ui, fill #F7F5EE, beside the part, with a thin line (#9C978E) that ends in a small dot on it. Never on an edge, a line or another name, never past the viewBox. \#
        A letter is about 0.55 of its size wide.
        {"show":"picture","id":"h","svg":"heart"} puts it on the stage, layer after layer ("at" is its middle, default [0,0.6]). With "parts":["walls"] only these layers.
        {"change":"h","add":["valves"]} brings in more layers · {"change":"h","remove":["valves"]} · {"change":"h","focus":["walls"]} dims all the others · {"change":"h","focus":[]} all bright again
        {"change":"h","zoom":2,"at":[3,-1]} makes it twice its size, with its middle there; "zoom":1 and "at":[0,0.6] go back. Never below 0.75: its names get too small to read. For something beside it, hide the picture, or draw it small from the start and name it with "text".

        Other things:
        {"show":"text","id":"a","text":"Income","at":[0,3.4],"size":0.7}  size is the height of the letters (0.55 to 1.1: the video is often watched small); "align":"left" makes "at" its left edge
        {"show":"math","id":"m","tex":"\\frac{dy}{dx} = 2x","at":[3,2],"size":0.9}
        {"show":"line","id":"l","from":[-3,0],"to":[3,0]} · {"show":"arrow",…same…}
        {"show":"circle","id":"c","at":[0,0],"r":1,"fill":0.3} · {"show":"dot","id":"d","at":[0,0]} · {"show":"rect","id":"r","at":[0,0],"w":3,"h":1.4,"fill":0.3}
        {"show":"path","id":"p","points":[[0,0],[1,2],[3,1]],"smooth":true,"closed":false,"fill":0.3}
        {"show":"axes","id":"ax","at":[-2,0.6],"w":8,"h":5.6,"x":[0,10,2],"y":[0,20,5],"xlabel":"Quantity","ylabel":"Price"}  x and y: from, to, step of the numbers (step 0: no numbers). Numbers and names stand outside w and h: leave 0.9 free to the left, below and above
        {"show":"plot","id":"f","on":"ax","y":"0.2x^2 + 1","x":[0,8]} · {"show":"area","id":"s","on":"ax","y":"0.2x^2 + 1","x":[2,5]}  y is a formula in x: + - * / ^ ( ) sin cos tan exp ln sqrt abs pi e
        {"move":"d","to":[2,1]} · {"move":"d","along":"f","x":[0,6],"for":4} · {"move":"d","along":"p","for":3} from the start of a path to its end · {"change":"f","y":"0.2x^2 + 3"} · {"change":"c","r":2,"color":"red"} · {"flash":"m"} · {"hide":["a","m"]} · {"hide":"all"}
        "change" takes any property and glides to it. "move" also moves a small picture. Colours: white grey yellow blue teal green red orange purple pink (in an SVG: #F7F5EE #9C978E #FFD93B #5BB8F0 #4FD1B5 #86D06B #FF7A6B #FFA94D #B79CF5 #F58CBB and darker tones of them). Each colour means one thing for the whole film.
        On axes, a point (x, y) stands on the stage at [at.x - w/2 + (x - x0)/(x1 - x0)*w, at.y - h/2 + (y - y0)/(y1 - y0)*h]. Work it out for labels.

        Before you write, plan each scene's picture and check it: no words on top of other words, of a curve or of a picture's names, at most 6 things at once beside the main picture, hide what is no longer \#
        needed before new things take its place, words of at most 5 at a time, and something moves in every scene. Letters are about 0.55 of their size wide, \#
        so 20 letters of size 0.6 take 6.6. Use the whole stage: one big picture, not a small one in a corner. Check every fact, number and curve: what is said and what is shown must agree.
        """#
}

/// A tool with the level it was set to: what one session of a chat is made for.
struct ToolMode: Equatable {
    let tool: StudyTool
    let level: Int

    /// Above the question it went with: "Practice · Hard".
    var label: String { tool.levels.indices.contains(level) ? "\(tool.title) · \(tool.levels[level])" : tool.title }
    var rule: String { tool.rule(level: level) }
}
