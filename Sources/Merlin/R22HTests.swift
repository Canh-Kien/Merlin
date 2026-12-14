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
    /// fixture tray; a separate defaults suite for the run's own state. Not a stand-in: `AppDelegate(harness:)` builds the
    /// real `AgentDock`, and that goes AgentDock -> `EdgePanelController.shared` -> `DockAppStore.shared`, which READS the
    /// standard defaults (it writes nothing there). A sentence the box sends to a chat: one chat-prompt call (no tools);
    /// its reply goes through the app's token check (`HandoffGate`) and the app's one hand-off decision
    /// (`ChatHandoff.decide`, with `sessionOK` and `mayAct` for a blank chat), then the real `chatHook`. With no words: the
    /// assert rows (train -> asking, British Library -> done, a hand-off -> a circle). Every sentence gets a fresh
    /// delegate and tray (no answer from an earlier row).
    static func entryLiveTest() -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        AgentDialog.hidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        // NSApp exists with no delegate: `TaskTray.live()` and `TaskFocusLog.live()` (they need an AppDelegate as NSApp's
        // delegate) can never pass their guard from a fixture delegate, so no live pool, tray or log.
        precondition(NSApp.delegate == nil, "the entry harness needs NSApp with no delegate")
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
        // R22-S (S5): a row may carry a typed answer ("order => answer", or the third field): typed in the same blank box
        // while the circle asks, through the same delegate and tray; the answer must join that circle (no second circle).
        // R22-S (S1b): a "hand-off: " row skips the box and the chat and calls the real `chatHook` with the owner's words
        // (as `handOff` does after its checks): the run must get a circle in the tray.
        let handoffMark = "hand-off: "
        let asserts: [(String, TaskTray.Phase, String?)] = [("find the cheapest train to Leeds on Friday", .asking, "from London, Friday at 3 pm"),
                                                            ("look up the opening hours of the British Library", .done, nil),
                                                            (handoffMark + "find the cheapest train to Leeds on Friday", .asking, "from London, Friday at 3 pm")]
        // R22-S: `entry r22s`: the order's entry list. A "spoken: " row goes to the real `typedHook` (the spoken run's
        // profile), as a box order does; the Zzyzx row must end failed (its shortcut does not exist).
        let spokenMark = "spoken: ", noJoinMark = "no-join: ", endMark = "end: "
        let r22sList: [(String, TaskTray.Phase?, String?)] = [
            (spokenMark + "compare Monzo and Starling for a student", nil, nil),
            ("Find the cheapest train to Leeds on Friday.", .asking, "end: cancel"),
            ("Run my shortcut called Zzyzx-not-real.", .failed, nil),
            ("book me a table", .asking, "no-join: what's the weather in Paris => no-join: tidy my downloads => Friday at 3 pm => end: cancel"),
            ("can you check if my essay is good", nil, "the history essay in my Documents folder")]
        let given = args.firstIndex(of: "entry").map { Array(args[($0 + 1)...]).filter { !$0.hasPrefix("-") && $0 != "battery" && $0 != "r22s" } } ?? []
        func split(_ s: String) -> (String, String?) {
            guard let r = s.range(of: " => ") else { return (s, nil) }
            return (String(s[..<r.lowerBound]), String(s[r.upperBound...]))
        }
        let phrases: [(String, TaskTray.Phase?, String?)] = args.contains("battery") ? battery.map { ($0, nil, nil) }
            : args.contains("r22s") ? r22sList
            : !given.isEmpty ? given.map { let (p, a) = split($0); return (p, nil, a) } : asserts.map { ($0.0, $0.1, $0.2) }
        func spin(_ seconds: TimeInterval, until done: () -> Bool) {
            let end = Date().addingTimeInterval(seconds)
            while !done() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        }
        func words(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).prefix(15).joined(separator: " ") }
        var fails = 0
        var delegates: [AppDelegate] = [] // kept, so no run outlives its delegate
        print("== ENTRY (blank box: typedEntry -> typedHook -> runAgent -> beginRun)")
        print("n | sentence | route | model/effort | tools | end | tray | reply")
        for (n, (phrase, want, typedAnswer)) in phrases.enumerated() {
            reset()
            acted = []; sysLog.calls = []; current = nil; chatTexts = []
            let tray = TaskTray(source: nil)
            TaskTray.fixture = tray
            let delegate = AppDelegate(harness: harness)
            delegates.append(delegate)
            delegate.installTaskHooks()
            let viaHook = phrase.hasPrefix(spokenMark)
            let said = viaHook ? String(phrase.dropFirst(spokenMark.count)) : phrase
            let text = CommandCenter.cleaned(said)
            let route = AgentRequest.typedPath(said, context: commands.actionContext, sheets: library.sheets.map(\.name),
                                               hasTurns: false, blocked: false, local: false, agentNamed: false)
            let profile = AgentRequest.spokenProfile(text, context: commands.actionContext)
            var shown: [String] = []
            var noted: String?
            // R22-S (S1b): the chat hand-off run, through the real `chatHook`: its end, its circle's phase, its line.
            func handOffRun(_ words: String) -> (end: String, phase: String, reply: String) {
                guard let hook = AgentLoop.chatHook else { return ("no chatHook", "-", "") }
                var event: AgentLoop.ChatTaskEvent?
                hook(CommandCenter.cleaned(words), words, nil, NSRect(x: 400, y: 400, width: 1, height: 1)) { e in
                    if case .step = e { return }
                    event = e
                }
                spin(1) { !tray.items.isEmpty }
                spin(360) { event != nil }
                spin(2) { tray.items.first.map { !$0.isActive } ?? true }
                let circle = tray.items.first.map { "\($0.phase)" } ?? "no circle"
                switch event {
                case .result(let l, let err)?: return (err ? "failed" : "done", circle, l)
                case .question?: return ("to chat", circle, chatTexts.first ?? "")
                default: return ("timeout", circle, "")
                }
            }
            let direct = phrase.hasPrefix(handoffMark)
            if viaHook { AgentLoop.typedHook?(text, NSPoint(x: 400, y: 400), nil) }
            let handled = direct || viaHook || AskPanelController.typedEntry(phrase, runner: commands, hasTurns: false, blocked: false, local: false,
                                              at: NSRect(x: 400, y: 400, width: 1, height: 1), show: { shown.append($0) }, close: {},
                                              note: { t in noted = t; return "Note stand-in: \(VoiceNote.parse(t)?.title ?? "-")." })
            var routeName = route.rawValue, model = "-", end = "-", phase = "-", reply = ""
            if direct {
                routeName = "chatHook (direct)"
                model = "\(AgentLoop.Profile.wide.model) wide"
                let r = handOffRun(String(phrase.dropFirst(handoffMark.count)))
                end = "chat: " + r.end; phase = r.phase; reply = r.reply
            } else if !handled {
                // The box asks as usual: a chat session (web on, the app's default; the hand-off rule on; a fixed prompt,
                // never the real Library's sectors). A refused token gets the app's re-ask (`ChatHandoff.reAskPrefix`).
                routeName = "chat"
                model = "sonnet (chat, web)"
                let session = ClaudeSession(model: .sonnet, webSearch: true,
                                            system: Prompts.system(webSearch: true, handoff: true), handoff: true)
                // The app's token check (`HandoffGate`): armed for the owner's message, off for the re-ask.
                var buffer = "", answer: String?, searched = false, gate = HandoffGate(), handed = false
                session.onEvent = { e in
                    switch e {
                    case .delta(let t): buffer += t; _ = gate.feed(t)
                    case .activity: buffer = ""; searched = true; _ = gate.activity()
                    case .turnDone: handed = gate.result(ok: true) == .handoff; answer = buffer
                    case .error(let m), .unavailable(let m): _ = gate.result(ok: false); answer = "(chat failed: \(m))"
                    }
                }
                func ask(_ words: String, armed: Bool) -> String {
                    buffer = ""; answer = nil; handed = false
                    gate = armed ? HandoffGate.armed() : HandoffGate()
                    session.send(words, images: [])
                    spin(180) { answer != nil }
                    return (answer ?? "(timeout)").trimmingCharacters(in: .whitespacesAndNewlines)
                }
                var a = "(chat did not start)"
                if (try? session.start()) != nil { a = ask(phrase, armed: true) }
                defer { session.stop() }
                // A blank chat's first message, typed by the owner, with nothing added: the app's own checks.
                let mayAct = ChatHandoff.sessionOK(blank: true, regionImage: false, video: false, document: false, local: false,
                                                   runner: true, hook: AgentLoop.chatHook != nil)
                    && ChatHandoff.mayAct(userAuthored: true, attachments: 0, prompt: phrase)
                let decision = handed ? ChatHandoff.decide(words: phrase, mayAct: mayAct, context: commands.actionContext,
                                                           hook: AgentLoop.chatHook != nil, earlier: 0) : nil // a blank chat's first message
                if decision == .run {
                    routeName = "chat -> hand-off"
                    model = "sonnet wide"
                    let r = handOffRun(phrase)
                    end = r.end; reply = r.reply
                    phase = r.phase // R22-S (S1b): a hand-off has its circle (it had none)
                } else if decision == .notOwnWords {
                    end = "not own words"; reply = ChatHandoff.notOwnWordsLine
                } else if decision == .reAsk {
                    end = "token refused, re-asked" // the app's reAsk: the owner sees this second answer
                    reply = ask(ChatHandoff.reAskPrefix + phrase, armed: false)
                } else {
                    end = "chat answer"
                    reply = a
                }
                if searched { model += " +WebSearch" }
            } else if viaHook || route == .agent || !tray.items.isEmpty {
                if viaHook { routeName = "typedHook (spoken profile; the box sends it to a chat)" }
                model = "\(profile.model) \(profile.effort ?? "-")\(profile.merlinTools ? "" : " talk-only")"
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
            // R22-S (S5): the typed answer, while the circle asks: the same blank box, delegate and tray.
            // R22-S (third addition): answers chain with " => ". A "no-join: " answer must NOT join: the circle still asks
            // and the box's own route takes it (the chat, or a new circle that the harness stops at once); an "end: "
            // answer must end the wait.
            let firstID = tray.items.first?.id
            for (k, typed) in (typedAnswer.map { $0.components(separatedBy: " => ") } ?? []).enumerated() {
                guard let item = tray.items.first(where: { $0.id == firstID }), item.phase == .asking else { break }
                let noJoin = typed.hasPrefix(noJoinMark), ends = typed.hasPrefix(endMark)
                let said = noJoin ? String(typed.dropFirst(noJoinMark.count)) : ends ? String(typed.dropFirst(endMark.count)) : typed
                let before = current.map(ObjectIdentifier.init), count = tray.items.count, waitingNow = tray.answerIDs.count
                let joinedBox = AskPanelController.typedEntry(said, runner: commands, hasTurns: false, blocked: false, local: false,
                                                              at: NSRect(x: 400, y: 400, width: 1, height: 1), show: { shown.append($0) },
                                                              close: {}, note: { _ in nil })
                let step = "\(n + 1)\(Character(UnicodeScalar(97 + k)!))"
                if noJoin || ends {
                    spin(3) { tray.items.count > count || tray.items.first(where: { $0.id == firstID })?.phase != .asking }
                    let fresh = tray.items.filter { $0.id != firstID && $0.isActive }
                    fresh.forEach { tray.stop($0.id) }
                    spin(20) { !tray.items.contains { $0.id != firstID && $0.isActive } }
                    let old = tray.items.first(where: { $0.id == firstID })
                    let aRoute = AgentRequest.typedPath(said, context: commands.actionContext, hasTurns: false, blocked: false,
                                                        local: false, agentNamed: false)
                    let ok = noJoin ? old?.phase == .asking && (joinedBox ? tray.items.count == count + 1 : tray.items.count == count && aRoute == .chat)
                        : old.map { !$0.isActive && $0.phase != .asking } ?? false
                    let what = noJoin ? (joinedBox ? "NOT joined: a new circle (\(aRoute.rawValue) route), stopped" : "NOT joined: the box gave it to the \(aRoute.rawValue) route")
                        : "the wait ended" + (ok ? "" : " NOT (box \(joinedBox ? "took it" : "passed it on"), \(waitingNow) circles wait)")
                    if want != nil { if !ok { fails += 1 } }
                    print("\(want == nil ? "row " : ok ? "ok  " : "FAIL") \(step) | answer: \(said) | \(what) | - | - | - | \(old.map { "\($0.phase)" } ?? "no circle") | \(words(shown.last ?? ""))")
                    continue
                }
                spin(2) { current.map(ObjectIdentifier.init) != before }
                // The joined run's end (seen active, then not), so a next step comes within the answer window.
                var sawActive = false
                spin(360) {
                    let it = tray.items.first(where: { $0.id == firstID })
                    if it?.isActive == true { sawActive = true }
                    return it == nil || (sawActive && it?.isActive == false) || current.map(ObjectIdentifier.init) == before
                }
                let again = tray.items.first(where: { $0.id == firstID })
                let joined = joinedBox && tray.items.count == count && again != nil && current.map(ObjectIdentifier.init) != before
                let aPhase = again.map { "\($0.phase)" } ?? "-"
                let aEnd = again.map { $0.isActive ? "timeout" : "\($0.phase)" } ?? "no circle"
                let aNames = (current?.marks.web == true ? ["WebSearch"] : []) + (current?.toolNames ?? [])
                var aMark = "row "
                if want != nil {
                    let ok = joined && aEnd != "timeout"
                    if !ok { fails += 1 }
                    aMark = ok ? "ok  " : "FAIL"
                }
                print("\(aMark) \(step) | answer: \(said) | \(joined ? "joined the same circle" : "NOT joined") | \(model) | \(aNames.isEmpty ? "-" : aNames.joined(separator: ",")) | \(aEnd) | \(aPhase) | \(words(again?.job.result ?? again?.job.step ?? ""))")
            }
        }
        TaskTray.fixture = nil
        d.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: libDir)
        let asserted = phrases.contains { $0.1 != nil }
        print(asserted ? (fails == 0 ? "ENTRYTEST PASS" : "ENTRYTEST FAIL (\(fails))") : "ENTRYTEST DONE (\(phrases.count) rows)")
        exit(fails == 0 ? 0 : 1)
    }
}
