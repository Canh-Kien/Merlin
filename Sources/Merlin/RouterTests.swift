import Foundation

/// What each question's chat is given (screenshot, web tools), the model that answers, the usage log, and how the voice
/// clips in older chats read now.
extension FeatureTests {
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
