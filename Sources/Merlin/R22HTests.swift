import AppKit

/// Round 22 (R22-H): what the entry harness gives a fixture `AppDelegate` (nil in the app). The run code
/// (`installTaskHooks`, `runAgent`) is the app's own; only these parts are stand-ins.
struct TaskRunHarness {
    /// The fixture commands (a temporary Library, the stand-in action runner).
    let commands: CommandRunner
    /// The spend meter in the harness's own defaults suite.
    let spokenSpend: SpokenSpend
    /// The run's tools (stand-in backends; every yes dialog answers No).
    let makeTools: (ActionRunner) -> AgentTools
    /// Called after the run wires its live note writer and hand-off: the stand-ins again.
    let rewire: (AgentTools) -> Void
    /// A run that goes to a chat: recorded, no chat opens.
    let chat: (String) -> Void
}

extension FeatureTests {
    /// `Merlin --agenttest entry [battery | "<words>" …]`: Round 22 (R22-H). Each sentence starts at the typed box's own
    /// decision (`AskPanelController.typedEntry`, the body of `runTypedCommand`, with a blank box's values) and goes through the
    /// REAL hooks of a fixture `AppDelegate` (`installTaskHooks`: `typedHook` -> `runAgent` -> `TaskTray.beginRun`) with
    /// the REAL model. Stand-ins: fake mail, messages, Mac, WhatsApp and system (no volume, no open, no lock); a fake
    /// action runner (no app opens, no music plays); No on every yes dialog; no script runs; a temporary Library; a
    /// fixture tray; a separate defaults suite. A sentence the box sends to a chat: one chat-prompt call (no tools); its
    /// hand-off token goes through the real `chatHook`. With no words: the two assert rows (train -> asking, British
    /// Library -> done). Every sentence gets a fresh delegate and tray (no answer from an earlier row).
    static func entryLiveTest() -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        AgentDialog.hidden = true
        NSApplication.shared.setActivationPolicy(.prohibited) // NSApp exists (its delegate is not a fixture: no live pool, tray or log)
        let ws = FakeAgentWorkspace()
        let suite = "merlin.agent.entry"
        let d = UserDefaults(suiteName: suite)!
        let libDir = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-entry-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: libDir, withIntermediateDirectories: true)
        var acted: [String] = [] // what the fake action runner was asked to do (nothing real happens)
        func reset() {
            d.removePersistentDomain(forName: suite)
            d.set(Data("[]".utf8), forKey: DockAppStore.defaultsKey)
        }
        reset()
        let timers = TimerStore(defaults: d, schedule: { _, _, _, _ in }, unschedule: { _ in })
        let runner = ActionRunner(dock: DockAppStore(defaults: d, workspace: ws), installed: { ws.apps },
                                  openApp: { acted.append("open:\($0)"); return true }, quitApp: { acted.append("quit:\($0)"); return true },
                                  confirm: { _ in false }, music: { acted.append("music:\($0)"); return true },
                                  currentTrack: { nil }, isStarred: { _ in false }, star: { _ in }, timers: timers, routines: { [] }, songs: { [] })
        let library = Library(directory: libDir)
        let commands = CommandRunner(library: library, openSheet: { _ in }, appendAnswer: { _ in .nothingToSave },
                                     showPanel: { _ in false }, actions: runner)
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
        let sysLog = W2Log()
        var current: AgentTools? // the newest run's tools (read for the row)
        var chatTexts: [String] = []
        let harness = TaskRunHarness(
            commands: commands,
            spokenSpend: SpokenSpend(defaults: d),
            makeTools: { r in
                let t = AgentTools(runner: r, confirmScript: { _, _ in false },
                                   runScript: { _, _ in AgentToolResult(text: "must not run", isError: true) }, trackTitle: { _ in nil },
                                   mail: mail, messages: messages, mac: mac, whatsapp: whatsapp)
                t.system = w2Backend(sysLog) // no volume, open, lock or Trash change; its dialog answers No
                t.confirmData = { _, _ in false } // No on every yes dialog
                t.confirmRemember = { _ in false }
                t.confirmRule = { _ in false }
                t.confirmChrome = { _ in false }
                current = t
                return t
            },
            rewire: { t in
                t.saveNote = { note, _ in "Saved to \(note)." } // never the real Library
                t.startAgent = { "An agent started: \($0)." } // never the real pool
                t.startAgentTo = { task, name in "\(name) started: \(task)." }
            },
            chat: { chatTexts.append($0) })
        CommandRunner.shared = commands

        let args = CommandLine.arguments
        let battery = ["find the cheapest train to Leeds on Friday", "find the cheapest train from London to Leeds on Friday",
                       "what's the weather tomorrow", "open Gmail and send a message to someone", "remind me about the thing later",
                       "play some music", "make a note about today's physics lesson", "compare the iPhone 17 and the Pixel 10",
                       "what should I eat tonight", "clean up my desktop", "summarise the page I'm on", "text my mum I'm late",
                       "how long until Christmas", "book me a table for two tonight",
                       "find three sources on price ceilings and save them to a note", "turn the volume down a bit",
                       "what's on my calendar tomorrow", "set a timer", "I'm bored", "can you check if my essay is good",
                       "book a table for two at Dishoom"]
        let asserts: [(String, TaskTray.Phase)] = [("find the cheapest train to Leeds on Friday", .asking),
                                                   ("look up the opening hours of the British Library", .done)]
        let given = args.firstIndex(of: "entry").map { Array(args[($0 + 1)...]).filter { !$0.hasPrefix("-") && $0 != "battery" } } ?? []
        let phrases: [(String, TaskTray.Phase?)] = args.contains("battery") ? battery.map { ($0, nil) }
            : !given.isEmpty ? given.map { ($0, nil) } : asserts.map { ($0.0, $0.1) }
        func spin(_ seconds: TimeInterval, until done: () -> Bool) {
            let end = Date().addingTimeInterval(seconds)
            while !done() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        }
        func words(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).prefix(15).joined(separator: " ") }
        var fails = 0
        var delegates: [AppDelegate] = [] // kept, so no run outlives its delegate
        print("== ENTRY (blank box: typedEntry -> typedHook -> runAgent -> beginRun)")
        print("n | sentence | route | model/effort | tools | end | tray | reply")
        for (n, (phrase, want)) in phrases.enumerated() {
            reset()
            acted = []; sysLog.calls = []; current = nil; chatTexts = []
            let tray = TaskTray(source: nil)
            TaskTray.fixture = tray
            let delegate = AppDelegate(harness: harness)
            delegates.append(delegate)
            delegate.installTaskHooks()
            let text = CommandCenter.cleaned(phrase)
            let route = AgentRequest.typedPath(phrase, context: commands.actionContext, sheets: library.sheets.map(\.name),
                                               hasTurns: false, blocked: false, local: false, agentNamed: false)
            let profile = AgentRequest.spokenProfile(text, context: commands.actionContext)
            var shown: [String] = []
            var noted: String?
            let handled = AskPanelController.typedEntry(phrase, runner: commands, hasTurns: false, blocked: false, local: false,
                                              at: NSRect(x: 400, y: 400, width: 1, height: 1), show: { shown.append($0) }, close: {},
                                              note: { t in noted = t; return "Note stand-in: \(VoiceNote.parse(t)?.title ?? "-")." })
            var routeName = route.rawValue, model = "-", end = "-", phase = "-", reply = ""
            if !handled {
                // The box asks as usual: a chat session (web on, the app's default; the hand-off rule on; a fixed prompt,
                // never the real Library's sectors). A refused token gets the app's re-ask (`ChatHandoff.reAskPrefix`).
                routeName = "chat"
                model = "sonnet (chat, web)"
                let session = ClaudeSession(model: .sonnet, webSearch: true,
                                            system: Prompts.system(webSearch: true, handoff: true), handoff: true)
                var buffer = "", answer: String?, searched = false
                session.onEvent = { e in
                    switch e {
                    case .delta(let t): buffer += t
                    case .activity: buffer = ""; searched = true
                    case .turnDone: answer = buffer
                    case .error(let m), .unavailable(let m): answer = "(chat failed: \(m))"
                    }
                }
                func ask(_ words: String) -> String {
                    buffer = ""; answer = nil
                    session.send(words, images: [])
                    spin(180) { answer != nil }
                    return (answer ?? "(timeout)").trimmingCharacters(in: .whitespacesAndNewlines)
                }
                var a = "(chat did not start)"
                if (try? session.start()) != nil { a = ask(phrase) }
                defer { session.stop() }
                if a == Prompts.handoffToken, AgentRequest.chatHandoffActs(phrase, context: commands.actionContext),
                   let hook = AgentLoop.chatHook {
                    routeName = "chat -> hand-off"
                    model = "sonnet wide"
                    var event: AgentLoop.ChatTaskEvent?
                    hook(text, phrase, nil, NSRect(x: 400, y: 400, width: 1, height: 1)) { e in
                        if case .step = e { return }
                        event = e
                    }
                    spin(360) { event != nil }
                    switch event {
                    case .result(let l, let err)?: end = err ? "failed" : "done"; reply = l
                    case .question?: end = "to chat"; reply = chatTexts.first ?? ""
                    default: end = "timeout"
                    }
                    phase = "- (hand-off: no circle)"
                } else if a == Prompts.handoffToken {
                    end = "token refused, re-asked" // the app's reAsk: the owner sees this second answer
                    reply = ask(ChatHandoff.reAskPrefix + phrase)
                } else {
                    end = "chat answer"
                    reply = a
                }
                if searched { model += " +WebSearch" }
            } else if route == .agent || !tray.items.isEmpty {
                model = "\(profile.model) \(profile.effort ?? "-")"
                spin(1) { !tray.items.isEmpty }
                spin(360) { tray.items.first.map { !$0.isActive } ?? true }
                if let item = tray.items.first {
                    phase = "\(item.phase)"
                    end = item.isActive ? "timeout" : "\(item.phase)"
                    reply = item.job.result ?? item.job.step
                } else if !chatTexts.isEmpty {
                    end = "to chat"; reply = chatTexts[0]
                } else {
                    end = "no circle"
                }
            } else if route == .note {
                spin(2) { noted != nil }
                end = "note stand-in"; reply = noted.map { "Note stand-in: \(VoiceNote.parse($0)?.title ?? "-")" } ?? ""
            } else {
                end = "rule"; reply = shown.joined(separator: " / ")
            }
            let t = current
            let names = (t?.marks.web == true ? ["WebSearch"] : []) + (t?.toolNames ?? [])
            let fake = (acted + sysLog.calls).joined(separator: ",")
            var mark = "row "
            if let want {
                let ok = phase == "\(want)"
                if !ok { fails += 1 }
                mark = ok ? "ok  " : "FAIL"
            }
            print("\(mark) \(n + 1) | \(phrase) | \(routeName) | \(model) | \(names.isEmpty ? "-" : names.joined(separator: ","))\(fake.isEmpty ? "" : " [stand-in: \(fake)]") | \(end) | \(phase) | \(words(reply))")
        }
        TaskTray.fixture = nil
        d.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: libDir)
        let asserted = phrases.contains { $0.1 != nil }
        print(asserted ? (fails == 0 ? "ENTRYTEST PASS" : "ENTRYTEST FAIL (\(fails))") : "ENTRYTEST DONE (\(phrases.count) rows)")
        exit(fails == 0 ? 0 : 1)
    }
}
