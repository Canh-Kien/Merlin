import AppKit

/// Round 21, order R21-A: typed and spoken words agree. A blank box sends every order that is not sure talk to the
/// spoken run (as voice does); long single-line orders are not talk for their length alone; an undecided order runs at
/// the acting effort. Local checks only: no model, no send, no real store.
extension FeatureTests {
    @MainActor
    static func r21aChecks(_ check: (String, Bool) -> Void) {
        let ctx = ActionContext(apps: FakeAgentWorkspace().apps, songs: [], routines: [])
        func typed(_ s: String, turns: Bool = false, blocked: Bool = false, local: Bool = false) -> AgentRequest.TypedPath {
            AgentRequest.typedPath(s, context: ctx, hasTurns: turns, blocked: blocked, local: local)
        }
        /// The voice route as the typed route names it: a spoken run with Merlin's tools is `.agent`, a talk-only spoken
        /// run (`spokenTalkOnly`) is `.chat` (the typed box answers talk in its own chat).
        func voice(_ s: String) -> AgentRequest.TypedPath? {
            switch AgentRequest.path(s, context: ctx) {
            case .rule: return .rule
            case .note: return .note
            case .chat: return .chat
            case .spoken: return AgentRequest.spokenTalkOnly(CommandCenter.cleaned(s), context: ctx) ? .chat : .agent
            default: return nil
            }
        }
        // Item 7: each sentence through BOTH routes; every difference is named in the row.
        let rows: [(String, AgentRequest.TypedPath)] = [
            ("find the cheapest train to Leeds on Friday", .agent), ("look up the opening hours of the British Library", .agent),
            ("compare the iPhone 17 and the Pixel 10", .agent), ("can you find me a cheap flight to Hanoi next week", .agent),
            ("check if it will rain in London tomorrow", .agent), ("get me the phone number of the nearest pharmacy", .agent),
            ("open Safari", .rule), ("send a message", .agent), ("set a timer for 5 minutes", .rule),
            ("explain elasticity", .chat), ("what does opportunity cost mean", .chat), ("why is the sky blue", .chat),
            ("solve 2x plus 3 equals 7", .chat),
        ]
        for (s, want) in rows {
            let t = typed(s), v = voice(s)
            let diff = t == v ? "none" : "typed \(t.rawValue), voice \(v?.rawValue ?? "\(AgentRequest.path(s, context: ctx))")"
            check("r21a: \"\(s)\": typed \(t.rawValue) (want \(want.rawValue)), voice \(v?.rawValue ?? "-"); difference: \(diff)",
                  t == want && v == want)
        }
        // The guards stay: a selection (or a picture, a video, a document), Local mode, a paste of several lines.
        let train = "find the cheapest train to Leeds on Friday"
        check("r21a: a selection with the order keeps it a chat (blocked)", typed(train, blocked: true) == .chat)
        check("r21a: Local mode keeps the order a chat (no agent loop)", typed(train, local: true) == .chat)
        check("r21a: a paste of several lines that starts as an order stays a chat",
              typed(train + "\nLeeds is a city in West Yorkshire.\nIt has a big station.") == .chat)
        // Named differences, by design: words that are neither sure talk nor an order shape stay a chat when typed; voice
        // sends them to the spoken run with tools (which answers talk in text).
        let topics = ["photosynthesis", "price elasticity of demand", "I don't get this", "the meeting is at noon"]
        let topicRows = topics.map { "\($0): typed \(typed($0).rawValue), voice \(voice($0)?.rawValue ?? "-")" }
        check("r21a: a bare topic or a statement stays a chat when typed (named difference: \(topicRows.joined(separator: "; ")))",
              topics.allSatisfy { typed($0) == .chat && voice($0) == .agent })
        check("r21a: an undecided question about the owner's things goes to the run typed too (\"when is my next class\")",
              typed("when is my next class") == .agent && voice("when is my next class") == .agent)
        // Item 5, known limit: a box with turns is not widened.
        check("r21a: a box with turns keeps \"make it shorter\" and the train order in the chat (known limit)",
              typed("make it shorter", turns: true) == .chat && typed(train, turns: true) == .chat)
        // Item 2: a long single-line order is not talk for its length alone.
        let long = "find the cheapest train to Leeds on Friday morning, I want to leave from London Kings Cross after 8 am, " +
            "I have a railcard, and compare the direct trains with the ones that change at York or Doncaster on the way"
        let longWords = AgentRequest.core(long).split(separator: " ").count
        check("r21a: a long order (\(longWords) words, over \(AgentRequest.maxWords)) is not talk: typed agent, voice agent",
              longWords > AgentRequest.maxWords && longWords <= AgentRequest.longOrderWords
              && AgentRequest.verdict(long, context: ctx) != .talk && typed(long) == .agent && voice(long) == .agent)
        check("r21a: a polite long order (\"can you please find …\") is not talk either",
              AgentRequest.verdict("can you please " + long, context: ctx) != .talk && typed("can you please " + long) == .agent)
        let longTalk = "explain elasticity to me in simple words, with one small example about the price of coffee and tea, " +
            "and say why a tax on a good with an inelastic demand raises more money for the state than a tax on other goods"
        let tooLong = long + ", " + long
        check("r21a: long talk, a long paste of several lines, a long order with a chat open and one past \(AgentRequest.longOrderWords) words stay talk",
              AgentRequest.verdict(longTalk, context: ctx) == .talk && typed(longTalk) == .chat
              && AgentRequest.verdict(long.replacingOccurrences(of: ", I want", with: "\nI want"), context: ctx) == .talk
              && AgentRequest.verdict(long, chatOpen: true, context: ctx) == .talk
              && AgentRequest.verdict(tooLong, context: ctx) == .talk && typed(tooLong) == .chat)
        // Item 3: an undecided order that is not a question runs on Sonnet at the acting effort; a question may stay low.
        let p = AgentRequest.spokenProfile(train, context: ctx)
        let q = AgentRequest.spokenProfile("when is my next class", context: ctx)
        check("r21a: an undecided order runs on Sonnet at --effort \(AgentRequest.actingEffort) with Merlin's tools; an undecided question stays low",
              p.model == ModelChoice.sonnet.rawValue && p.effort == AgentRequest.actingEffort && p.merlinTools
              && q.model == ModelChoice.sonnet.rawValue && q.effort == "low")
        // Item 4: the spoken prompt (typed and spoken runs) says a world lookup is a task: search first, never "I can't see".
        let spoken = AgentLoop.systemPrompt(spoken: true) + AgentLoop.spokenPart
        check("r21a: the spoken prompt: a find, look up, compare or check order is a task, WebSearch first, the source, no \"I can't see\" first, the site offered, the intent check first",
              spoken.contains("is a task, not talk: use WebSearch first") && spoken.contains("Never reply \"I can't see ...\"")
              && spoken.contains("name the site that has it, and offer to open that page (do not open it)")
              && spoken.contains("The intent check still comes first") && spoken.contains("(a train with no start station)")
              && !spoken.contains("\\\n"))
        let args = AgentLoop.arguments(request: train, port: 1, token: "t", model: "sonnet", profile: p)
        check("r21a: the typed train order's run gets that prompt, WebSearch only and no new tool",
              (args.firstIndex(of: "--system-prompt").map { args[$0 + 1] } ?? "").contains("is a task, not talk: use WebSearch first")
              && args.firstIndex(of: "--tools").map { args[$0 + 1] } == "WebSearch,WebFetch") // R22-S p3: WebFetch joins
        // Item 6: the plain chat has WebSearch when the web switch is on: the same line there, and not without the web.
        check("r21a: the chat prompt with the web says to search first for facts that change; without the web it does not",
              Prompts.system(webSearch: true).contains("search first, then answer with the source")
              && !Prompts.system(webSearch: false).contains("search first, then answer with the source")
              && ClaudeSession(model: .sonnet, webSearch: true).toolNames == ["WebSearch", "WebFetch"]
              && ClaudeSession(model: .sonnet, webSearch: false).toolNames.isEmpty)
    }
}

extension FeatureTests {
    /// `Merlin --agenttest typed`: Round 21 (R21-A, item 8). The first six item-7 sentences through the typed box's own
    /// decision (`AgentRequest.typedPath` as `AskPanel.runTypedCommand` calls it in a blank box), then the real spoken run
    /// with the REAL model (`spokenProfile`, as `AgentLoop.typedHook` gives it) and stand-in tools: fake mail, messages,
    /// Mac and WhatsApp; every yes dialog answers No; no script runs; a separate defaults suite, no real store.
    /// A FAIL: an answer that refuses with no web search. Pass: no FAIL.
    static func typedLiveTest() -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        AgentDialog.hidden = true
        let ws = FakeAgentWorkspace()
        let suite = "merlin.agent.typed"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        d.set(Data("[]".utf8), forKey: DockAppStore.defaultsKey)
        let timers = TimerStore(defaults: d, schedule: { _, _, _, _ in }, unschedule: { _ in })
        let runner = ActionRunner(dock: DockAppStore(defaults: d, workspace: ws), installed: { ws.apps },
                                  openApp: { _ in true }, quitApp: { _ in true }, confirm: { _ in false }, music: { _ in true },
                                  currentTrack: { nil }, isStarred: { _ in false }, star: { _ in }, timers: timers, routines: { [] }, songs: { [] })
        let none = AgentToolResult(text: "Nothing found.", isError: false)
        let mail = MailBackend(read: { _, _ in none }, compose: { _, _ in AgentToolResult(text: "must not compose", isError: true) },
                               confirmSend: { _, _ in false })
        let messages = MessagesBackend(send: { _, _ in AgentToolResult(text: "must not send", isError: true) }, confirm: { _, _, _ in false })
        let mac = MacBackend(contacts: { _ in none }, calendarList: { _ in none },
                             calendarAdd: { _, _, _ in AgentToolResult(text: "must not add", isError: true) }, confirmEvent: { _, _, _ in false },
                             remindersAdd: { _, _ in AgentToolResult(text: "must not add", isError: true) }, confirmReminder: { _, _ in false },
                             remindersList: { none }, files: { _ in none }, shortcutNames: { [] },
                             runShortcut: { _, _ in AgentToolResult(text: "must not run", isError: true) }, confirmShortcut: { _, _ in false })
        let whatsapp = WhatsAppBackend(open: { _ in AgentToolResult(text: "must not open", isError: true) }, confirm: { _, _, _, _ in false })
        func tools() -> AgentTools {
            let t = AgentTools(runner: runner, confirmScript: { _, _ in false },
                               runScript: { _, _ in AgentToolResult(text: "must not run", isError: true) }, trackTitle: { _ in nil },
                               mail: mail, messages: messages, mac: mac, whatsapp: whatsapp)
            t.confirmData = { _, _ in false } // No on every yes dialog
            t.confirmRemember = { _ in false }
            t.confirmRule = { _ in false }
            t.confirmChrome = { _ in false }
            t.startAgent = { "An agent started: \($0)." }
            return t
        }
        // `--agenttest typed "<words>" …`: those words in place of the six (one more sentence, or a dry route check).
        let args = CommandLine.arguments
        let given = args.firstIndex(of: "typed").map { Array(args[($0 + 1)...]).filter { !$0.hasPrefix("-") && $0 != "dry" } } ?? []
        let phrases = !given.isEmpty ? given : ["find the cheapest train to Leeds on Friday", "look up the opening hours of the British Library",
                       "compare the iPhone 17 and the Pixel 10", "can you find me a cheap flight to Hanoi next week",
                       "check if it will rain in London tomorrow", "get me the phone number of the nearest pharmacy"]
        let dry = args.contains("dry") // the route, model and effort only, no model call
        let ctx = ActionContext()
        let refusals = ["can't", "cannot", "can not", "unable", "don't have access", "do not have access", "not able to"]
        var fails = 0
        print("== TYPED (blank box)")
        for phrase in phrases {
            let text = CommandCenter.cleaned(phrase)
            let route = AgentRequest.typedPath(text, context: ctx, hasTurns: false, blocked: false, local: false)
            guard route == .agent else {
                if dry { print("dry  \(phrase) | route \(route.rawValue)"); continue }
                fails += 1
                print("FAIL \(phrase) | route \(route.rawValue) (not the run) | - | - | - | -")
                continue
            }
            var profile = AgentRequest.spokenProfile(text, context: ctx)
            profile.chrome = false // never the owner's browser in a test
            if dry { print("dry  \(phrase) | route \(route.rawValue) | \(profile.model) \(profile.effort ?? "-")"); continue }
            let t = tools()
            let loop = AgentLoop()
            var out: AgentLoop.Outcome?
            loop.run(text, tools: t, profile: profile) { out = $0 }
            let end = Date().addingTimeInterval(300)
            while out == nil && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            if out == nil { loop.stop(force: true, reason: "test time") }
            let web = t.marks.web
            let names = (web ? ["WebSearch"] : []) + t.toolNames
            var kind = "stopped", line = ""
            switch out {
            case .question?: kind = "asking"
            case .failed(let l)?: line = l
            case nil: line = "(timeout)"
            case .done(let l)?:
                let shown = AgentRequest.spokenDone(l, request: text, context: ctx, toolCalls: t.steps, toolsOK: t.okCalls,
                                                    web: web, stopped: loop.lastStopped, toolNames: t.toolNames)
                line = shown.line
                kind = shown.awaitAnswer || AgentRequest.spokenAsk(l) != nil ? "asking" : loop.lastStopped ? "stopped" : "done"
            }
            let low = line.lowercased()
            let refused = !web && kind != "asking" && refusals.contains { low.contains($0) }
            let bad = refused // the order's FAIL: a refusal with no search (a stop is reported, not failed)
            if bad { fails += 1 }
            let first = line.split(whereSeparator: \.isWhitespace).prefix(12).joined(separator: " ")
            print("\(bad ? "FAIL" : "ok  ") \(phrase) | route \(route.rawValue) | \(profile.model) \(profile.effort ?? "-") | tools \(names) | \(kind) | \(first)")
        }
        d.removePersistentDomain(forName: suite)
        print(fails == 0 ? "TYPEDTEST PASS (\(phrases.count)/\(phrases.count))" : "TYPEDTEST FAIL (\(fails) of \(phrases.count))")
        exit(fails == 0 ? 0 : 1)
    }
}
