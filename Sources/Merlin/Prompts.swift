import Foundation

enum Prompts {
    /// The parts of the system prompt that are long and only sometimes needed. Leaving out the ones a question won't
    /// use is the biggest single saving on what each chat costs (about 1,500 tokens of a 2,700-token prompt).
    struct Features: OptionSet {
        let rawValue: Int
        /// Just the short rule that makes equations come out typeset (LaTeX).
        static let maths = Features(rawValue: 4)
        /// Learn mode's one short rule (mark the key words). Never part of `.all` and never guessed from a question: the chat
        /// asks for it when Learn mode is on, so with Learn off every prompt is exactly what it was.
        static let learn = Features(rawValue: 8)
        /// The short table rule (`tableRule`), for a question that asks for a table, terms, definitions or a comparison.
        static let table = Features(rawValue: 64)
        static let all: Features = [.maths]
    }

    /// Part of the web rules.
    static let noNarrateRule = "Don't narrate what you're doing (no \"Let me search…\"). Just give the answer."
    static let sourcesRule = "When you used the web, end with \"Sources:\" followed by 1-3 markdown links."
    /// Short answers sometimes held a wrong number: the working goes in the thinking, so the answer stays short.
    static let calculateRule = "Before you give a number, work the calculation out step by step in your thinking, even when they ask for the number only."
    /// Answers ran past the word limits in this prompt.
    static let lengthRule = "When you're given a maximum word count, here or by the user, aim for about 70% of it, because your replies come out longer than you estimate. When you edit the user's own text or write a piece for a form or application, stay just under the limit instead. Go over a limit rather than leave out safety information."
    /// Claude draws by writing SVG, which Merlin shows as a picture (`Drawing`). In every chat: a request for a picture often has
    /// no word that gives it away ("make another cat in this style").
    static let drawRule = "You can draw, and a picture often explains better than words. Draw when they ask for a picture, drawing, icon, diagram, graph or chart, or another one like an image they show you. Also draw without being asked when they want something explained and a picture shows it better than words: a process or cycle, a structure, forces, rays, vectors, a circuit, geometry, a curve that shifts, a sequence in time, or numbers to compare. \(drawParts) Don't draw for a greeting, a single fact, a definition, a calculation, a translation or a yes/no question. To draw, write one complete SVG in a ```svg block and \(AppName.shown) shows it as a picture. Give it a viewBox and a short <title>; use no scripts, links, outside images or animation. \(drawLook) When they show you a style, match its colours, line weight and proportions instead. When they show you a diagram and ask about it, a new picture must agree with theirs: the same layout, angles, letters and values. Say so if you can't read one. The word limit doesn't count the SVG. Never say you can't make images, and never tell them to save or open code. If they want a photo, draw it and say in a few words that it's a drawing."
    /// One look for every picture: a figure from a textbook, always in colour. The free space round the edge and the check on labels are
    /// what stopped names from being cut off or written over each other.
    static let drawLook = """
        Look: a printed figure in a good A-level textbook, never a sketch made of boxes. Plan it in your thinking first: which parts, their true shapes and proportions, a coordinate for each, and where each label goes.
          - Real things look real: the true outline drawn with curves, a soft linear or radial gradient from a lighter to a darker tone of its own colour (light from the top left), an outline in a darker tone of the same colour, and one or two details that make it recognisable (wood grain, a glass highlight, the folds inside a mitochondrion). Ground and walls get short hatch lines, liquids a surface line, glass is see-through, metal has a bright band.
          \(drawSolid)
          - Graphs, circuits and ray diagrams stay flat and exact: thin axes with small solid arrowheads, curves and crossings from worked-out points, standard symbols. They are in colour too: each curve, ray or component has its own.
          - Lines: 1 for leader lines and dashed helper lines, 1.6 for outlines and axes, 2.6 for what matters most. Arrowheads are small, solid and sharp (a marker about 4 times the line width).
          - Type: names in system-ui 15, #2B2A26. Symbols for quantities in italic 'STIX Two Text', 'Times New Roman', serif at 18, with subscripts as smaller tspans. No title inside the picture.
          - Paper: background #FFFFFF, viewBox 720 wide, 32 or more free on every side with nothing past it. Colours, softly used: blue #3E6FD9, orange #E2803A, green #3A9B72, red #D2495A, purple #7D62C9, yellow #F2C230, and lighter and darker tones of these. One thing keeps one colour.
          - Before you place a label, check that its box is free of lines, edges and other labels, and move it if not. Labels of a picture of a thing stand in straight columns beside it, with thin leader lines that end in a small dot on the part and never cross.
        """
    /// Things with volume: a real object in isometric view, built from real parts.
    static let drawSolid = "- A machine, apparatus, or a block cut out of something (a leaf, skin, the ground, a building) is drawn solid, in isometric view: the point (x, y, z) stands at (X0 + 0.87(x - y), Y0 + 0.5(x + y) - z), so uprights stay vertical and both floor directions run at 30 degrees. Every solid has three tones of its own colour: top lightest, left side middle, right side darkest, with a thin light line on its front edges; round parts get a gradient across and an ellipse on top twice as wide as high. Draw from back to front and from the floor up, so what is in front covers what is behind. Every part stands on, in or through another one, with a soft shadow under the whole. Give it 5 to 10 small true details (bolts, seams, windings, terminals, tick marks), and let every line end on something. Flat things (graphs, circuits, ray and force diagrams, cells) stay flat."
    /// A picture of a thing is taken apart: the same numbers in the picture and in the list under it.
    static let drawParts = """
        Then the picture carries the explanation. When it shows a thing with parts, or steps, number the 3 to 7 parts that matter: a white number in a dark circle of radius 10, directly before the printed name of the part, never without a name. Under the picture write one sentence with the main point, then a numbered list with the same numbers: the part in bold and what it does or why it is there, in at most 14 words each. In the words, write symbols as maths ($P_1$), never as HTML. Graphs get names but no numbers, and 1-3 short sentences.
        """
    /// The first rules of a chat with nothing highlighted: most such messages are no question about the screen.
    static let blankRules = [
        "First work out why they wrote, and give only what that needs. A greeting or thanks gets one short friendly line and nothing else: to a greeting, a hello and \"How can I help you today?\". A question that makes sense by itself (\"Explain photosynthesis\") is about that topic, not about their screen: use the screen only to see what they study and at which level, and never mention it. Words that point at something (\"this\", \"it\", \"here\", \"is my answer right?\") are about their screen or the last answer: look there and answer about that. If you can't tell what they mean, ask one short question.",
        "Never describe their screen back to them, and ignore what is on it that they did not ask about.",
    ]
    /// People asked for a short answer and got the result without the reason.
    static let mainPointRule = "However short the answer must be, its first sentence gives the main point: the one idea that answers the question (for a why or how question, the actual cause, not only the result). To make it shorter, cut examples, background and side facts. Never cut the main point, or a condition without which it is wrong."

    /// `blank`: nothing is highlighted. `look`: Claude may ask for a new picture of the screen (`ScreenLook`).
    static func system(webSearch: Bool, sectors: [String] = Sector.defaults, sectorHints: [String: String] = [:], features: Features = .all, blank: Bool = false, look: Bool = false, teach: String = learnRule) -> String {
        var rules = [
            "Answer only what they asked, in 2-4 short plain-language sentences (aim for under ~80 words) unless they ask for more.",
            "Use the screenshot and surrounding text to figure out what \"this\", \"it\", or a term refers to. Ignore unrelated things on screen and never describe the screenshot back to them.",
            "Sometimes they can't highlight text (a scanned PDF, an image, a diagram), so instead they snip the area they're asking about and send it as an image. Treat that snip exactly like highlighted text.",
            "A greeting or thanks gets one short friendly line and nothing else.",
        ]
        if blank { rules = blankRules + [rules[0]] }
        if look { rules.append(ScreenLook.rule) }
        rules.append(mainPointRule)
        if webSearch {
            rules += [
                "Accuracy matters more than speed. If the answer depends on specific facts, versions, numbers, names, recent events, or anything you aren't sure about, use web search to check before answering. Skip searching for simple concept explanations you're confident about.",
                "For facts that change (prices, fares, times, opening hours, the weather, news), search first, then answer with the source; never say you can't see live data before a search.",
                noNarrateRule,
                sourcesRule,
            ]
        }
        if features.contains(.table) { rules.append(tableRule) }
        if features.contains(.maths) { rules.append(mathsRule) }
        if features.contains(.learn) { rules.append(teach) }
        rules += [
            calculateRule,
            lengthRule,
            drawRule,
            "Add one tiny concrete example only if it genuinely makes it click.",
            "No headers, no long bullet lists, no preamble, and don't restate or summarize the passage back to them.",
            "If they ask you to go deeper, give a fuller explanation (up to ~200 words), still in plain language.",
            blank ? "Follow-up questions continue this chat." : "Follow-up questions refer to the same highlighted text and your earlier answers.",
            metaRule(sectors, hints: sectorHints),
        ]
        let intro = blank ? """
        You are \(AppName.shown), a study helper that lives next to the user's cursor. The user opened you with a keyboard \
        shortcut and wrote a message. They highlighted nothing. A picture of their screen may come along, in case the \
        message is about it.
        """ : """
        You are \(AppName.shown), a quick clarifier that lives next to the user's cursor. The user highlighted a bit of \
        text (often from an explanation Claude gave them in another chat) and is confused about one part of it. \
        You get the highlighted text, sometimes the text around it, often a screenshot of their screen at the \
        moment they asked, and their question.
        """
        return """
        \(intro)

        How to answer:
        \(rules.map { "- " + $0 }.joined(separator: "\n"))
        """
    }

    // MARK: Context and Rules

    /// How much of each box is sent. The boxes go in every chat's system prompt, so a huge paste can't quietly get expensive.
    static let maxPersonal = 4000
    /// Where the boxes are read from. Tests swap in a throwaway store.
    static var personalSource = Settings.shared

    /// "Always answer in English" was forgotten when the question came in Russian, and "short" made answers hardly shorter.
    static let rulesHold = "Follow them in every answer, even where they differ from the guidance above. Where they ask for short answers without a number, that is one or two sentences, about 30 words. Where they name a language, every answer is wholly in that language, whatever language the question or the text is in; before you answer, check which language that is"

    /// The Context and Rules text for a system prompt, or "" when both are empty.
    static func personalBlock(context: String, rules: String) -> String {
        let about = context.trimmingCharacters(in: .whitespacesAndNewlines)
        let must = rules.trimmingCharacters(in: .whitespacesAndNewlines)
        var parts: [String] = []
        if !about.isEmpty {
            parts.append("What the user has told you about themselves. Use it when it helps, and don't recite it back:\n" + clip(about, maxPersonal))
        }
        if !must.isEmpty {
            parts.append("The user's rules. \(rulesHold):\n" + clip(must, maxPersonal))
        }
        return parts.joined(separator: "\n\n")
    }

    /// Goes with every question when the rules ask for answers in a language: in the system prompt alone it was forgotten now and
    /// then. Only for a rule that says so ("answer in English"), not for one that just mentions a language ("plain English").
    static func languageNote(rules: String) -> String {
        let all = NSRange(location: 0, length: (rules as NSString).length)
        guard let asked = answerIn.lazy.compactMap({ $0.firstMatch(in: rules, range: all) }).first else { return "" }
        let word = (rules as NSString).substring(with: asked.range(at: 1)).lowercased()
        // "English, but Russian for my homework": the rules decide, not this note.
        let others = Set(anyLanguage.matches(in: rules, range: all).map { languageName((rules as NSString).substring(with: $0.range).lowercased()) })
        let which = others.count > 1 ? "the language that my rules ask for" : languageName(word)
        return "\n\n(My rule: write the answer in \(which). Only words that I ask about or quote stay in their own language.)"
    }
    private static let tongues = "english|russian|vietnamese|spanish|french|german|italian|portuguese|chinese|mandarin|cantonese|japanese|korean|arabic|hindi|turkish|polish|ukrainian|dutch"
    private static let anyLanguage = regex(#"\b(?:\#(tongues))\b|русск|английск|вьетнамск|tiếng (?:anh|việt|nga)"#)
    private static let answerIn = [
        regex(#"\b(?:answers?|reply|replies|respond|responses?|speak|talk|write|explain)\b[^.;\n]{0,40}?\bin\s+(\#(tongues))\b"#),
        regex(#"\b(?:use|speak)\s+(?:only\s+)?(\#(tongues))\b(?=\s*(?:[.,;!\n]|$|only|always))"#),
        regex(#"(?:^|[.;\n])\s*(?:only\s+|always\s+)?(?:in\s+)?(\#(tongues))(?:\s+only|\s+always)?\s*(?=[.;!\n]|$)"#),
        regex(#"(?:отвеча|ответ|пиши|говори|объясня)[^.;\n]{0,40}?(?:на|по-)\s?(русск|английск|вьетнамск)"#),
        regex(#"(?:trả lời|viết|giải thích)[^.;\n]{0,40}?bằng\s+(tiếng (?:anh|việt|nga))"#),
    ]
    private static func languageName(_ word: String) -> String {
        ["русск": "Russian", "английск": "English", "вьетнамск": "Vietnamese", "tiếng anh": "English", "tiếng việt": "Vietnamese", "tiếng nga": "Russian"][word] ?? word.capitalized
    }

    /// A chat's system prompt with the user's Context and Rules added. This is set once when a chat starts, so follow-ups
    /// don't resend it. With both boxes empty, `base` comes back exactly as it went in.
    static func personalized(_ base: String, settings: Settings? = nil) -> String {
        let source = settings ?? personalSource
        let block = personalBlock(context: source.personalContext, rules: source.personalRules)
        return block.isEmpty ? base : base + "\n\n" + block
    }

    // MARK: Learn mode

    /// Learn mode: the answer's length follows the question (a line for a fact, a short lesson for one idea, as long as needed for a
    /// big summary or analysis, which gets a fixed scannable structure), in plain words, with the key terms marked for highlighting.
    static let learnRule = "Learn mode is on: teach, don't just answer. This replaces the 2-4 sentence limit. Size the answer to the question and the material: one sentence and nothing more when they ask for a single fact, name, unit, date or definition (no background, no worked example, no link back to the selected text); about 80-200 words for one idea (what it is, why it happens, then one everyday example or worked step); and for a big job (summarising, analysing or teaching a long text, a document or several ideas) as long as it takes to keep every important point, number, name, date, cause and step. Never drop a useful detail to save space: cut repetition, filler and recap instead. Always use everyday words, one idea per short sentence, and say what each technical term means in a few plain words the first time you use it. When an answer would pass about 200 words, structure it so it can be scanned: first a line starting **In short:** that gives the whole answer in one or two sentences; then 2-6 parts in the order a student should learn them, each a bold label alone on its line (**Label**; never # headings; use a table when the content is terms with definitions, or a comparison across the same fields) followed by short bullets written as \"- name: what it is or why it matters\", one fact per bullet, numbers kept exact; write steps or a sequence as numbered lines; finish with a line starting **Remember:** naming the 2-3 things to keep. Shorter answers stay plain paragraphs. In any answer that explains or works something out, mark the 2-5 terms a student should remember (up to 8 in a long structured answer) as ==like this==: concept names first (the law, principle, quantity or condition being used), then the key result. Example: Heating speeds a reaction up because of ==collision theory==: more particles reach the ==activation energy==. Mark words, not sentences, and never inside code, $…$ or links; if the key relation sits in $…$, mark its name beside it. No marks only for a one-line factual reply."

    /// Equations as LaTeX, which Merlin typesets. Without this the model writes x^(-3/2) as plain text.
    static let mathsRule = "Write maths as LaTeX that \(AppName.shown) typesets: $…$ for a symbol or short expression inside a sentence (like $v_y$, $\\theta$, $\\sqrt{2}$, $x^{-3/2}$), and $$…$$ on its own line for each key equation (like $$x = \\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}$$). Even a simple fraction or power goes in $…$. Write money as plain \\$5 or \"5 dollars\", never inside $…$. Everything else stays plain text."

    private static func regex(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: [.caseInsensitive]) }
    /// Maths in the question or highlight: carets, roots, number fractions, "2x", or maths words.
    private static let mathSymbols = regex(#"\^|√|∫|∑|π|≤|≥|\d\s*/\s*\d|\b\d+[a-z]\b|\b[a-z]\s*=\s*[-\d(]"#)
    private static let mathWords = regex(#"\b(?:solve|simplify|factor(?:ise|ize|ing)?|expand|integra\w*|differentiat\w*|derivatives?|equations?|formulas?|fractions?|exponents?|powers?|roots?|logs?|logarithms?|sin|cos|tan|lim|limits? (?:as|of)|matrix|matrices|proof|prove|theorem|algebra|calculus|calculate|compute|quadratic|polynomials?|inequalit\w*|radicals?|surds?|velocity|acceleration|energy|normal form|standard form)\b"#)
    /// More maths words, read in the question only: a highlight of code says "function" or "vector" too often.
    private static let askedMathWords = regex(#"\b(?:graphs?|plots?|equilibrium|curves?|parabolas?|tangent|vertex|slope|gradient|functions?|probability|distribution|vectors?|trigonometr\w*|sine|cosine|elasticity)\b"#)
    /// Questions a table answers: a table, terms, definitions, a glossary, or a comparison ("in terms of" is not one).
    private static let tableWords = regex(#"\b(?:tables?|tabulate|terms\b(?! of\b)|definitions?|glossary|compar\w*|contrast\w*|versus|vs|differen(?:ce|ces|t))\b"#)
    /// Which long prompt sections this question is likely to need, decided on this Mac from the words used and the highlight.
    static func features(question: String, selection: String, context: String? = nil) -> Features {
        func has(_ r: NSRegularExpression, _ t: String) -> Bool { r.firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)) != nil }
        var out: Features = []
        let text = question + " " + selection
        let sector = Sector.guess(from: selection) ?? ""
        // Maths, economics and physics highlights often want a small table, whatever the question says.
        if has(tableWords, question) || has(askedMathWords, question) || ["Math", "Economics", "Physics"].contains(sector) { out.insert(.table) }
        if has(mathSymbols, text) || has(mathWords, text) || has(askedMathWords, question)
            || ["Math", "Economics", "Physics", "Chemistry"].contains(sector) { out.insert(.maths) }
        return out
    }

    /// A section the chat's prompt left out but a later question needs: sent with that question instead.
    /// `learn`: Learn mode is on now, so a chat that started without its rule gets it here (once).
    static func extraInstructions(for question: String, selection: String = "", have: Features, learn: Bool = false, teach: String = learnRule) -> (text: String, added: Features)? {
        var needed = features(question: question, selection: selection).subtracting(have)
        if learn && !have.contains(.learn) { needed.insert(.learn) }
        guard !needed.isEmpty else { return nil }
        var parts: [String] = []
        if needed.contains(.table) { parts.append(tableRule) }
        if needed.contains(.maths) { parts.append(mathsRule) }
        if needed.contains(.learn) { parts.append(teach) }
        return ("Extra instructions for this answer:\n" + parts.joined(separator: "\n\n"), needed)
    }

    /// When Claude writes a table (Merlin draws Markdown tables; see MarkdownTable). Kept to 40 tokens or fewer (160 characters
    /// at about 4 per token). Sent for questions that ask for a table, terms or a comparison.
    static let tableRule = "Terms with definitions, or items compared on the same fields: a Markdown table (header row, |---| row, ≤5 short columns). Not for steps or one fact."

    /// How Claude names and files a chat without an extra call: one hidden line at the end of its first answer.
    static func metaRule(_ sectors: [String], hints: [String: String] = [:]) -> String {
        let described = sectors.filter { !(hints[$0] ?? "").isEmpty }
        let guide = described.isEmpty ? "" : " Sector guide: "
            + described.map { "\($0) = \(String((hints[$0] ?? "").prefix(90)))" }.joined(separator: "; ") + "."
        return "In your FIRST answer of a chat only, finish with one extra line that names and files the chat: "
            + "<meta title=\"a 3-6 word title\" sector=\"Math\"/>. The sector is one of: "
            + sectors.joined(separator: ", ")
            + " (or one new short sector name only if none of them fits)." + guide + " Never write it in later answers."
    }

    static let deeper = "Go deeper on that — a fuller explanation, still plain language."

    /// Quick-ask chips shown before the first question: (label, prompt).
    static let chips: [(label: String, prompt: String)] = [
        ("Simpler", "Explain this more simply."),
        ("Example?", "Give me a concrete example of what this means."),
        ("Define terms", "Define the jargon or technical terms in this, briefly."),
    ]

    static let emptySubmit = "Explain this more simply."
    /// Sent when you add a screenshot and press return without typing.
    static let aboutFile = "What's in what I attached? Explain what matters in it."
    static let aboutScreenshot = "What's in the screenshot I added? Explain what matters in it."

    static let maxSelection = 4000
    /// Summaries are usually of long passages, so they get more of the highlighted text.
    static let maxSummarySelection = 20000

    /// The two ways to summarize, offered after you tap Summarize.
    enum Summary: CaseIterable {
        case meaning, keywords

        var title: String { self == .meaning ? "Overall meaning" : "Keywords & concepts" }
        var symbol: String { self == .meaning ? "text.alignleft" : "tag" }
        /// The question line shown in the chat.
        var display: String { "Summarize: " + (self == .meaning ? "overall meaning" : "keywords & concepts") }
        var prompt: String {
            switch self {
            case .meaning:
                return "Summarize the overall meaning of this in plain language. Start with the main point in one or two "
                    + "sentences, then add up to three short points that support it. Skip minor details."
            case .keywords:
                return "Summarize this as its keywords and concepts: the 4-8 most important terms or ideas, most important "
                    + "first, each on its own line as \"- **term**: what it means here\" in one short line."
            }
        }
    }

    static func isSummary(_ prompt: String) -> Bool { Summary.allCases.contains { $0.prompt == prompt } }
    static let maxContext = 1800

    /// `earlier` is for a chat moving from a lean call to a full one: the questions already asked and the answers
    /// given, so Claude can pick the conversation up where it was.
    static func first(app: String, selection: String, context: String?, question: String,
                      hasScreenshot: Bool = false, hasSnip: Bool = false, selectionLimit: Int = maxSelection,
                      earlier: [(question: String, answer: String)] = [], diagrams: Bool = true) -> String {
        var parts = ["App: \(app)"]
        if hasSnip {
            parts.append("I couldn't highlight this as text, so I snipped the area I'm asking about. It's the first attached image.")
            if hasScreenshot {
                parts.append("(The second image is my whole screen at that moment, for context.)")
            }
        } else if selection.isEmpty {
            parts.append("Nothing is highlighted.")
            if hasScreenshot {
                parts.append("(A screenshot of my screen is attached, in case my message is about it.)")
            }
        } else {
            parts.append("Highlighted: «\(clip(selection, selectionLimit))»")
            if let context, !context.isEmpty {
                parts.append("Surrounding text: «\(clip(context, maxContext))»")
            }
            if hasScreenshot {
                parts.append("(A screenshot of my screen at the moment I asked is attached.)")
            }
        }
        if !earlier.isEmpty {
            // The newest practice questions and the newest answer go nearly whole: the next message is often about them.
            let practice = earlier.lastIndex { $0.answer.contains(Answer.answerHeading) }
            let lines = earlier.enumerated().map { i, e in
                let room = e.answer.contains("```svg") ? maxPicture : i == practice || i == earlier.count - 1 ? 6000 : 900
                return "Q: \(clip(e.question, 2000))\nA: \(clip(e.answer, room))"
            }
            parts.append("Earlier in this chat (answered without web search or a screenshot, so double-check anything "
                + "you build on):\n\n" + lines.joined(separator: "\n\n"))
        }
        // How to build the kind of diagram the question calls for, if any (`DiagramKind`).
        if diagrams, let note = DiagramKind.note(for: question, selection: selection) { parts.append(note) }
        parts.append("Question: \(question)")
        return parts.joined(separator: "\n\n")
    }

    /// The longest answer with a picture in it that is sent along whole when a chat starts a new session.
    static let maxPicture = 12_000

    static func clip(_ s: String, _ limit: Int) -> String {
        s.count <= limit ? s : String(s.prefix(limit)) + "…"
    }
}
