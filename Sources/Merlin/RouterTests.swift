import AppKit

/// What each question's chat is given (screenshot, web tools), the model that answers, the usage log, and how the voice
/// clips in older chats read now.
extension FeatureTests {
    /// Takes what would go to Claude.
    private final class HeardSession: AnswerSession {
        var onEvent: ((ClaudeSession.Event) -> Void)?
        var onUsage: ((ClaudeSession.Usage) -> Void)?
        var isAlive: Bool { true }
        var sent: [(text: String, images: [Data])] = []
        func start() throws {}
        func send(_ text: String, images: [Data]) { sent.append((text, images)) }
        func stop() {}
        func say(_ parts: String...) { parts.forEach { onEvent?(.delta($0)) }; onEvent?(.turnDone) }
    }

    /// The real path of a chat's later messages, with a drawn screen.
    private static func lookChecks(_ check: (String, Bool) -> Void, page: Data, next: Data) {
        defer { AskPanelController.testScreen = nil }
        let blank = Selection(text: "", appName: "Safari", context: ContextBox(resolved: nil), pid: 0, mouse: .zero)
        var now = page
        func chat(_ mode: ScreenContext, front: String? = nil) -> (AskPanelController, HeardSession) {
            AskPanelController.testScreen = (mode, front, { now })
            let panel = AskPanelController(selection: blank, iconFrame: .zero), session = HeardSession()
            panel.debugWireHeadless()
            panel.debugModel.instantText = true
            panel.debugBegin(with: session, lean: true)
            return (panel, session)
        }
        /// Asks, and waits until it is sent.
        func ask(_ panel: AskPanelController, _ session: HeardSession, _ question: String) {
            pump(3) { panel.debugModel.canSubmit } // the answer before it is written out
            let before = session.sent.count
            panel.debugAsk(question)
            pump(3) { session.sent.count > before }
        }
        let (panel, session) = chat(.smart)
        ask(panel, session, "thanks")
        check("look, in a chat: thanks takes no picture", session.sent.last?.images.isEmpty == true)
        session.say("You're ", "welcome.")
        ask(panel, session, "What does this mean?")
        check("look, in a chat: a question about the screen gets one, with a note", session.sent.last?.images == [page] && session.sent.last?.text.hasSuffix(ScreenLook.note) == true)
        session.say("It asks for a derivative.")
        check("look, in a chat: an ordinary answer shows whole", panel.debugTurns.last?.answer == "It asks for a derivative.")
        ask(panel, session, "And what is this for?")
        check("look, in a chat: the same screen isn't sent again", session.sent.last?.images.isEmpty == true && session.sent.last?.text.contains(ScreenLook.note) == false)
        session.say("Slopes.")
        now = next
        ask(panel, session, "is this right?")
        check("look, in a chat: a changed one is", session.sent.last?.images == [next])
        session.say("Yes.")
        ask(panel, session, "Compare the two graphs")
        let count = session.sent.count
        session.say("<lo", "ok/>")
        pump(3) { session.sent.count > count }
        check("look, in a chat: when Claude asks for the screen it gets it, and you don't see that",
              session.sent.last?.images == [next] && session.sent.last?.text == ScreenLook.here && panel.debugModel.isStreaming && panel.debugTurns.last?.answer.isEmpty == true)
        session.say("The second is steeper.")
        check("look, in a chat: then the answer shows", panel.debugTurns.last?.answer == "The second is steeper." && !panel.debugModel.isStreaming)
        ask(panel, session, "Compare them again")
        session.say(ScreenLook.tag)
        pump(3) { session.sent.last?.text == ScreenLook.here }
        session.say(ScreenLook.tag)
        check("look, in a chat: once is enough", panel.debugTurns.last?.answer.contains("Take a screenshot") == true && !panel.debugModel.isStreaming)
        ask(panel, session, Prompts.deeper)
        let deeper = session.sent.count
        session.say(ScreenLook.tag)
        pump(0.3) { false }
        check("look, in a chat: a button's text never leads to a picture", session.sent.count == deeper)
        ask(panel, session, "What do they say about it?")
        let web = session.sent.count
        session.onEvent?(.activity("Reading a page"))
        session.say(ScreenLook.tag)
        pump(0.3) { false }
        check("look, in a chat: a web page can't ask for the screen", session.sent.count == web && !panel.debugModel.isStreaming)
        ask(panel, session, "Is x < 3?")
        session.say("<", "3 is the limit")
        check("look, in a chat: an answer that only begins like the sign shows whole", panel.debugTurns.last?.answer == "<3 is the limit")

        let (locked, quiet) = chat(.smart, front: Settings.shared.excludedBundleIDs.first { $0 != "com.apple.dock" } ?? "none")
        ask(locked, quiet, "What does this mean?")
        check("look, in a chat: never over a password manager", quiet.sent.last?.images.isEmpty == true)
        let (off, none) = chat(.off)
        ask(off, none, "What does this mean?")
        check("look, in a chat: never when it is Off", none.sent.last?.images.isEmpty == true)
        for one in [panel, locked, off] { one.close() }
    }

    static func routerChecks(_ check: (String, Bool) -> Void) {
        func plan(_ prompt: String, selection: String = "a parabola", web: Bool = true, smart: Bool = false,
                  snip: Bool = false, blank: Bool = false) -> Router.Plan {
            Router.plan(.init(prompt: prompt, selection: selection, hasSnip: snip, isBlank: blank, smart: smart, webSearch: web))
        }
        let ask = "What's the latest stable version of Swift?"

        // What the first call carries.
        for kind in Prompts.Summary.allCases {
            check("router: a \(kind.title) summary is a lean Claude call", plan(kind.prompt).lean)
        }
        check("router: a summary of the screen (nothing highlighted) keeps the screenshot",
              !plan(Prompts.Summary.meaning.prompt, selection: "", blank: true).lean)
        check("router: a blank chat goes to Claude with the screenshot", !plan("What is this?", selection: "", blank: true).lean)
        check("router: a snip with a typed question goes to Claude in full", !plan("What is this?", selection: "", snip: true).lean)
        check("language: counts only other scripts",
              Router.nonLatinLetterCount("замок") == 5 && Router.nonLatinLetterCount("θ π σ ℝ 𝑥 é") == 0)

        let web = ["What's the latest version of this?", "Is this still current?", "Verify this for me", "Is this accurate?",
                   "Fact-check that", "Check if that's right", "What happened in 2026?", "What's the price of it?",
                   "Look up the source", "Give me a source", "Is it true?", "Can you search for it?"]
        check("router: web words are seen (\(web.filter { !Router.needsWeb($0) }))", web.allSatisfy { Router.needsWeb($0) })
        check("router: screen words are seen",
              Router.needsScreen("What does this button do?") && Router.needsScreen("What's in the screenshot?"))
        let neither = ["Why does that matter?", "What does 'source code' mean here?", "What is open source?",
                       "Can you give me a real-life example?", "I don't get the second sentence", "What's opportunity cost?",
                       "How is that different from a sunk cost?", "Say that in simpler words", "Explain it like I'm ten",
                       "What does 'marginal' mean?", "Who first described this idea?"]
            + Prompts.chips.prefix(3).map(\.prompt) + [Prompts.deeper, Prompts.emptySubmit]
        check("router: ordinary questions and the chips trip neither (\(neither.filter { Router.needsWeb($0) || Router.needsScreen($0) }))",
              neither.allSatisfy { !Router.needsWeb($0) && !Router.needsScreen($0) })
        check("router: a summary of a long highlight is still lean",
              plan(Prompts.Summary.meaning.prompt, selection: String(repeating: "word ", count: 900)).lean)

        // Lean chats: lean is about the screenshot only.
        let smart = plan("Why does this work?", smart: true)
        check("web: 'the highlight is enough' is lean (no screenshot) and has the tools", smart.lean && smart.web && smart.why == "the highlight is enough")
        check("web: ... and stays lean for a web question", plan(ask, smart: true).lean && plan(ask, smart: true).web)
        check("web: ... with the setting off it is as before (a web question gets a full chat, no tools)",
              !plan(ask, web: false, smart: true).lean && !plan(ask, web: false, smart: true).web
              && plan("Why does this work?", web: false, smart: true).lean && !plan("Why does this work?", web: false, smart: true).web)
        check("web: a screen question still gets a full chat", !plan("What does this button on my screen do?", smart: true).lean)
        check("web: Summarize on Claude is lean with no tools",
              Prompts.Summary.allCases.allSatisfy { let p = plan($0.prompt, smart: true); return p.lean && !p.web })
        check("web: ... also with a snip", !plan(Prompts.Summary.meaning.prompt, selection: "", snip: true).web)
        check("web: a full chat has the tools exactly when the setting is on", plan("Explain").web && !plan("Explain", web: false).web)
        check("web: fixed tasks are the chips only", Router.isFixedTask(Prompts.Summary.meaning.prompt) && !Router.isFixedTask("Explain this more simply."))

        // Follow-ups
        let chip = plan(Prompts.Summary.meaning.prompt)
        check("follow-up: a lean Claude chat can still draw", !Router.needsEscalation("Draw it", from: chip))
        check("follow-up: a lean Claude chat moves to a full one for the web", Router.needsEscalation("What's the latest on this?", from: chip))
        check("follow-up: ... or for the screen", Router.needsEscalation("What does this button do?", from: chip))
        check("follow-up: a full Claude chat never moves", !Router.needsEscalation("What's the latest on this?", from: plan("Explain")))
        check("web: a lean chat with the tools doesn't move for a web follow-up, but does for the screen",
              !Router.needsEscalation("Is that the latest?", from: smart) && Router.needsEscalation("What does this button do?", from: smart))

        // Why did they write? A greeting needs no picture, and a new picture goes along only when the message can be about the screen.
        let hello = ["hi", "Hi!", "hello there", "Hey Askling", "thanks", "Thank you so much!", "ok thanks", "good morning", "Привет", "спасибо", "cảm ơn bạn"]
        let real = ["hi, what is this?", "ok but why?", "thanks, and the second one?", "Explain photosynthesis", "help", "this", "no", "Great Depression", "ok", ""]
        check("look: greetings are seen (\(hello.filter { !Router.isSmallTalk($0) }))", hello.allSatisfy(Router.isSmallTalk))
        check("look: questions are no greetings (\(real.dropLast(2).filter(Router.isSmallTalk)))", !real.dropLast(2).contains(where: Router.isSmallTalk) && !Router.isSmallTalk(""))
        let hi = plan("hi", selection: "", blank: true)
        check("look: a greeting sends no picture and keeps the web tools", hi.lean && hi.web)
        let must = ["What is on my screen now?", "is my answer right?", "what about question 4?", "I changed it, look again", "what's the next problem asking?"]
        let mustNot = ["hi", "thanks", "why?", "Explain photosynthesis", "give me an example", Prompts.deeper] + Prompts.chips.map(\.prompt)
        check("look: with a highlight, only a message about the screen takes a picture",
              must.allSatisfy { ScreenLook.mayNeed($0, blank: false, hasAttachments: false) } && !mustNot.contains { ScreenLook.mayNeed($0, blank: false, hasAttachments: false) }
                && !ScreenLook.mayNeed("What does this mean?", blank: false, hasAttachments: false))
        check("look: with nothing highlighted, \"this\" is the screen, unless you added something",
              ScreenLook.mayNeed("What does this mean?", blank: true, hasAttachments: false) && !ScreenLook.mayNeed("What does this mean?", blank: true, hasAttachments: true)
                && !mustNot.contains { ScreenLook.mayNeed($0, blank: true, hasAttachments: false) })
        check("look: Off and an app that is never looked at stop it",
              !ScreenLook.allowed(.off, front: "a", excluded: []) && !ScreenLook.allowed(.smart, front: "a", excluded: ["a"])
                && ScreenLook.allowed(.smart, front: "b", excluded: ["a"]) && ScreenLook.allowed(.smart, front: nil, excluded: ["a"]))
        check("look: a chat that may look doesn't move for a screen question",
              !Router.needsEscalation("What does this button do?", from: smart, canLook: true) && Router.needsEscalation("What does this button do?", from: smart))
        func screen(_ text: String, _ clock: String) -> Data {
            let image = NSImage(size: NSSize(width: 1200, height: 750), flipped: true) { r in
                NSColor.white.setFill(); r.fill()
                (clock as NSString).draw(at: NSPoint(x: 1100, y: 6), withAttributes: [.font: NSFont.systemFont(ofSize: 14)])
                (text as NSString).draw(in: NSRect(x: 100, y: 120, width: 900, height: 500), withAttributes: [.font: NSFont.systemFont(ofSize: 22)])
                return true
            }
            return NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .jpeg, properties: [.compressionFactor: 0.6])!
        }
        let page = screen("Question 3. Differentiate y = x sin x.\nShow each step of your working.", "10:41")
        check("look: the clock is no change, another question is",
              !ScreenLook.changed(page, screen("Question 3. Differentiate y = x sin x.\nShow each step of your working.", "10:42"))
                && ScreenLook.changed(page, screen("Question 4. Find the area under the curve\nbetween x = 0 and x = 2.", "10:42")) && ScreenLook.changed(nil, page))
        let quiet = Prompts.system(webSearch: true, blank: true, look: true), marked = Prompts.system(webSearch: true, look: false)
        check("look: the chat knows how to ask for a picture only when it may",
              quiet.contains(ScreenLook.tag) && !marked.contains(ScreenLook.tag) && quiet.contains("How can I help you today?") && !quiet.contains("the highlighted text and your earlier"))
        check("prompt: the main point comes first, however short", quiet.contains(Prompts.mainPointRule) && marked.contains(Prompts.mainPointRule))

        let asks = ["Always answer in English": "English", "Keep it short. Reply only in Russian, please.": "Russian", "Отвечай всегда на русском языке.": "Russian", "Объясняй по-английски": "English",
                    "Trả lời bằng tiếng Việt": "Vietnamese", "Use English.": "English", "English only": "English", "Short answers.\nIn French": "French"]
        let mentions = ["", "Keep answers short. Use metric units.", "Use simple language.", "Explain in plain English.", "Write in simple English", "When I ask about a Russian word, show the stress.", "Объясняй по-простому.",
                        "I study English and Russian.", "Use English names for chemicals", "No French quotes"]
        check("rules: a rule for the answer's language goes with every question (\(asks.filter { !Prompts.languageNote(rules: $0.key).contains("in \($0.value).") }.keys))",
              asks.allSatisfy { Prompts.languageNote(rules: $0.key).contains("in \($0.value).") })
        check("rules: one that only mentions a language doesn't (\(mentions.filter { !Prompts.languageNote(rules: $0).isEmpty }))", mentions.allSatisfy { Prompts.languageNote(rules: $0).isEmpty })
        check("rules: with two languages, the rules decide", Prompts.languageNote(rules: "Answer in English, but in Russian when I write Russian.").contains("that my rules ask for"))

        lookChecks(check, page: page, next: screen("Question 4. Find the area under the curve\nbetween x = 0 and x = 2.", "10:42"))

        let moved = Prompts.first(app: "Safari", selection: "foo", context: nil, question: "Is that the latest?",
                                  earlier: [("Explain this more simply.", "It means foo.")])
        check("prompt: an escalated chat carries what was said, before the new question",
              moved.contains("Q: Explain this more simply.\nA: It means foo.")
              && (moved.range(of: "A: It means foo.")!.upperBound <= moved.range(of: "Question: Is that the latest?")!.lowerBound))
        check("prompt: no earlier exchanges adds nothing",
              !Prompts.first(app: "Safari", selection: "foo", context: nil, question: "why?").contains("Earlier in this chat"))

        // What the session is launched with, and what the footnote claims.
        func tools(_ web: Bool) -> [String] { ClaudeSession(model: .sonnet, webSearch: web, features: []).launchArguments(systemPrompt: "x") }
        func toolsValue(_ args: [String]) -> String? { args.firstIndex(of: "--tools").map { args[$0 + 1] } }
        check("web args: a full or lean-with-web chat gets the tools; a chip chat doesn't",
              toolsValue(tools(true)) == "WebSearch,WebFetch" && toolsValue(tools(false)) == "" && !tools(false).contains("WebFetch"))
        check("web prompt: the full chat's rule lines are the shared ones",
              Prompts.system(webSearch: true).contains(Prompts.noNarrateRule) && Prompts.system(webSearch: true).contains(Prompts.sourcesRule))
        func note(_ p: Router.Plan) -> String { AskPanelController.footnote(choice: .sonnet, web: true, screen: .smart, plan: p) }
        check("web footnote: a lean chat with the tools says web search on", note(smart).contains("text only") && note(smart).contains("web search on"))
        check("web footnote: a lean chip chat says web search off", note(chip).contains("web search off"))

        modelChecks(check)
        oldVoiceClipChecks(check)
        usageChecks(check)
    }

    /// Answers come from Sonnet 5.6 unless the menu's Model item picks another; old quick-answer settings are ignored.
    private static func modelChecks(_ check: (String, Bool) -> Void) {
        let suite = "merlin-modeltest-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { return check("model: a throwaway settings suite", false) }
        defer { defaults.removePersistentDomain(forName: suite) }
        func value(_ flag: String, _ args: [String]) -> String? { args.firstIndex(of: flag).map { args[$0 + 1] } }
        let ids: [String?: String] = [nil: "claude-sonnet-5-6", "sonnet": "claude-sonnet-5-6", "haiku": "claude-haiku-5-5", "opus": "claude-opus-5-6"]
        for (saved, id) in ids {
            defaults.set(saved, forKey: "model")
            defaults.set(true, forKey: "localMode")
            defaults.set("claude-haiku-5-5", forKey: "localModel")
            let chat = ClaudeSession(model: Settings(defaults: defaults).model, webSearch: true, features: []).launchArguments(systemPrompt: "x")
            check("model: a saved \"\(saved ?? "nothing")\" starts chats on \(id), with no --effort, whatever the old quick answers said",
                  value("--model", chat) == id && chat.filter { $0 == "--model" }.count == 1 && !chat.contains("--effort"))
        }
        check("model: one-shot Sonnet calls pass the full id too; chat naming stays on Haiku",
              value("--model", ClaudeOneShot.launchArguments(system: "x", model: .sonnet)) == "claude-sonnet-5-6"
              && value("--model", ClaudeOneShot.launchArguments(system: "x", model: .haiku)) == "claude-haiku-5-5")
        // The exact words both doors to Claude start with, for every model and effort.
        let known: [ModelChoice: String] = [.haiku: "claude-haiku-5-5", .sonnet: "claude-sonnet-5-6", .opus: "claude-opus-5-6"]
        for choice in ModelChoice.allCases {
            for effort in [nil, "low", "medium", "high"] as [String?] {
                let tail = effort.map { ["--effort", $0] } ?? []
                let once = ["-p", "--output-format", "json", "--model", known[choice]!, "--tools", "", "--strict-mcp-config",
                            "--setting-sources", "", "--no-session-persistence", "--system-prompt", "x"] + tail
                let chat = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--include-partial-messages", "--verbose",
                            "--model", known[choice]!, "--tools", "WebSearch,WebFetch", "--allowedTools", "WebSearch", "WebFetch"] + tail
                    + ["--strict-mcp-config", "--setting-sources", "", "--no-session-persistence", "--system-prompt", "x"] + ClaudeSession.debugExtraArguments
                check("model: \(choice.rawValue) with \(effort ?? "no") effort starts Claude with the known words",
                      ClaudeOneShot.launchArguments(system: "x", model: choice, effort: effort) == once
                        && ClaudeSession(model: choice, effort: effort, webSearch: true, features: []).launchArguments(systemPrompt: "x") == chat)
            }
        }
        check("model: which model does which job", StudyTool.allCases.map(\.model) == [.sonnet, .opus, .sonnet, .sonnet, .opus]
              && StudyTool.allCases == [.research, .practice, .simplify, .mark, .video])
        check("effort: nothing saved, or an unknown word, is automatic", Settings(defaults: defaults).chatEffort == .usual && Settings(defaults: defaults).askStyle == .box)
        for effort in ChatEffort.allCases {
            Settings(defaults: defaults).chatEffort = effort
            let chat = ClaudeSession(model: .opus, effort: Settings(defaults: defaults).chatEffort.cliValue, webSearch: true, features: []).launchArguments(systemPrompt: "x")
            check("effort: \(effort.rawValue) reaches the chat", value("--effort", chat) == (effort == .usual ? nil : effort.rawValue) && value("--system-prompt", chat) == "x")
        }
    }

    /// Chats saved while Merlin could speak hold `<say>` clips.
    private static func oldVoiceClipChecks(_ check: (String, Bool) -> Void) {
        let old = "Say it: <say lang=\"ru-RU\" ipa=\"zɐˈmok\">замо́к</say> — lock."
        check("say: an old voice clip reads as its words, inside its sentence", Answer.pieces(old) == [.text("Say it: замо́к — lock.")])
        let table = "| Lock | <say lang=\"ru-RU\">замок</say> |"
        check("say: a clip in a table cell stays in its row", Answer.pieces(table) == [.text("| Lock | замок |")])
        check("say: a clip that never closed keeps its words", Answer.pieces("Hear <say lang=\"ru-RU\" ipa=\"x\">замок") == [.text("Hear замок")])
        check("say: an old clip goes back into a prompt as plain words",
              Answer.plainText(old) == "Say it: замо́к — lock.")
    }

    private static func usageChecks(_ check: (String, Bool) -> Void) {
        check("savings: a lean call saves the screenshot and web tools", UsageLog.savedByLean(screenshot: true, web: true) == 3500)
        check("web usage: a lean chat that has the tools saves the screenshot only",
              UsageLog.savedByLean(screenshot: true, web: false) == UsageLog.screenshotTokens
              && UsageLog.savedByLean(screenshot: true, web: true) == UsageLog.screenshotTokens + UsageLog.webToolTokens)
        func entry(_ engine: String, lean: Bool = false, input: Int = 0, cached: Int = 0, output: Int = 0, saved: Int = 0, daysAgo: Double = 0) -> UsageLog.Entry {
            var e = UsageLog.Entry(engine: engine, saved: saved)
            e.lean = lean
            e.input = input
            e.cached = cached
            e.output = output
            e.time = Date().addingTimeInterval(-daysAgo * 86_400)
            return e
        }
        // "local" and "reask" entries are in logs written by older versions.
        let log = [entry("claude", input: 100, cached: 3000, output: 150),
                   entry("claude", lean: true, input: 80, cached: 1500, output: 120, saved: 3500),
                   entry("local", input: 400, output: 60, saved: 7000),
                   entry("local", input: 450, output: 70, saved: 7000),
                   UsageLog.Entry.reask(saving: 7000)]
        let sum = UsageLog.summarize(log)
        check("log: counts each engine", sum.claudeAnswers == 2 && sum.leanCalls == 1 && sum.localAnswers == 2)
        check("log: totals Claude tokens, cached included", sum.claudeTokens == 100 + 3000 + 150 + 80 + 1500 + 120)
        check("log: an \"Ask Claude\" takes its saving back", sum.saved == 3500 + 7000)
        check("log: percent of what it would have been", sum.savedPercent == Int((Double(10_500) / Double(4950 + 10_500) * 100).rounded()))
        let old = [entry("claude", input: 10, output: 10, daysAgo: 30)]
        check("log: the report separates the last week", UsageLog.report(old + log).contains("Last 7 days"))
        check("log: an empty log says so", UsageLog.report([]).contains("Nothing recorded yet"))

        let saved = UsageLog.url
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-usage-\(UUID().uuidString).jsonl")
        UsageLog.url = temp
        UsageLog.record(UsageLog.Entry(engine: "local", lean: false, why: "quick question", first: true,
                                       usage: ClaudeSession.Usage(inputTokens: 5, outputTokens: 7), saved: 7000))
        UsageLog.record(.reask(saving: 7000))
        let back = UsageLog.load()
        UsageLog.url = saved
        try? FileManager.default.removeItem(at: temp)
        check("log: written and read back", back.count == 2 && back[0].engine == "local" && back[0].input == 5
              && back[0].output == 7 && back[1].saved == -7000)
        check("log: no text is ever stored",
              Set(Mirror(reflecting: back[0]).children.compactMap { $0.label })
                  .isSubset(of: ["time", "engine", "lean", "why", "first", "input", "output", "cached", "costUSD", "seconds", "saved"]))
    }
}
