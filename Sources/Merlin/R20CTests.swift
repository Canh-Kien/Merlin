import AppKit

/// Round 20, order R20-C: the small repairs after Group B (routine steps and the front rule, the screen line per open,
/// one focus-log writer, the held opens of a gone task, three runs at once, the whole-order rule, spoken app names).
/// Fakes only: no model, no send, no real store, no real open.
extension FeatureTests {
    @MainActor
    static func r20cChecks(_ check: (String, Bool) -> Void) {
        let ws = FakeAgentWorkspace(extra: [DockApp(bundleID: "com.google.Chrome", name: "Google Chrome")])
        let suite = "merlin.r20c.test"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        d.set(Data("[]".utf8), forKey: DockAppStore.defaultsKey)
        let timers = TimerStore(defaults: d, schedule: { _, _, _, _ in }, unschedule: { _ in })
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        func source(_ name: String) -> String { (try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)) ?? "" }
        var opens: [String] = []
        let routines = [Routine(name: "Morning", steps: ["open Safari", "open Notion"])]
        let desk = ActionRunner(dock: DockAppStore(defaults: d, workspace: ws), installed: { ws.apps },
                                openApp: { id in opens.append("front:\(id)"); return true },
                                quitApp: { _ in true }, confirm: { _ in false }, music: { _ in true }, currentTrack: { nil },
                                isStarred: { _ in false }, star: { _ in }, timers: timers, routines: { routines }, songs: { [] })
        desk.openAppBehind = { id in opens.append("behind:\(id)"); return true }
        func deskTools(_ words: String?) -> AgentTools {
            let t = AgentTools(runner: desk, confirmScript: { _, _ in false },
                               runScript: { _, _ in AgentToolResult(text: "must not run", isError: true) }, trackTitle: { _ in nil })
            t.userWords = words
            return t
        }
        func routine(_ words: String?) -> String {
            opens = []
            _ = deskTools(words).call("routine_run", ["name": "Morning"])
            return opens.joined(separator: ",")
        }

        // Item 1: an agent's routine_run follows the front rule per step; the fast path still activates.
        let unnamed = routine("run my morning routine")
        let none = routine(nil)
        opens = []
        _ = desk.run(LibraryAssistant.Action(type: "routine_run", title: "Morning"))
        let fast = opens.joined(separator: ",")
        check("r20c 1: an agent's routine_run opens each app behind when the words do not name it; the fast path activates",
              unnamed == "behind:com.apple.Safari,behind:notion.id" && none == "behind:com.apple.Safari,behind:notion.id"
              && fast == "front:com.apple.Safari,front:notion.id")

        // Item 2: each open call is tested alone for -g.
        check("r20c 2: \"open -g /a.txt; open -a Mail\" still shows the screen line; opens that all stay behind do not",
              AgentTools.usesScreen("do shell script \"open -g /a.txt; open -a Mail\"")
              && AgentTools.usesScreen("do shell script \"open -g /a.txt && open /b.txt\"")
              && !AgentTools.usesScreen("do shell script \"open -g /a.txt; open -g -a Mail\"")
              && !AgentTools.usesScreen("do shell script \"open -g ~/Desktop\""))

        // Item 3: two writers at once on the one log: every line kept, in order, each with its own tool.
        do {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-r20c-focus-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: tmp) }
            let lock = NSLock()
            var reads = 0
            let log = TaskFocusLog(url: tmp.appendingPathComponent("task-focus.log"), front: {
                lock.lock(); defer { lock.unlock() }
                reads += 1
                return "App\(reads)" // the front changes on every read
            })
            let each = 150
            DispatchQueue.concurrentPerform(iterations: 2 * each) { i in log.mark(i % 2 == 0 ? "a_tool" : "b_tool") }
            let lines = ((try? String(contentsOf: log.url, encoding: .utf8)) ?? "").split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }
            let chained = zip(lines, lines.dropFirst()).allSatisfy { $0[3] == $1[2] }
            let a = lines.filter { $0.count == 4 && $0[1] == "a_tool" }.count, b = lines.filter { $0.count == 4 && $0[1] == "b_tool" }.count
            check("r20c 3: two writers at once on the one focus log: every line kept, in order, four fields, each tool's own",
                  lines.count == 2 * each - 1 && lines.allSatisfy { $0.count == 4 } && chained && a + b == 2 * each - 1
                  && min(a, b) >= each - 1 && lines.first?[2] == "App1" && lines.last?[3] == "App\(2 * each)"
                  && source("main.swift").contains("if trayID != nil, let log = TaskFocusLog.live() { tools.focusLog = log; log.mark(\"start\") }")
                  && source("TaskFocus.swift").contains("return shared"))
        }

        // Item 9: the open must be the whole order (every clause with content is a plain open).
        do {
            let gmail = FrontRule.names(host: "gmail.com"), google = FrontRule.names(host: "mail.google.com")
            let rows: [(String, [String], Bool)] = [
                ("open Safari", ["Safari"], true),
                ("can you open Safari for me, please", ["Safari"], true),
                ("open Safari and go to youtube", ["Safari"], false), // R20-D: youtube is not a target of app_open Safari
                ("open Safari and go to youtube", FrontRule.names(host: "www.youtube.com"), true),
                ("open Gmail and send a message to Sam", gmail, false),
                ("open Gmail and send a message to Sam", google, false),
                ("open my notes folder and count the files", ["notes"], false),
                ("don't open Safari", ["Safari"], false),
                ("open Gmail. Send Sam a message.", gmail, false),
                ("open Gmail to send Sam a message", gmail, false),
                ("open Safari and show me flights to Rome", ["Safari"], false),
                ("open Safari and look up the weather", ["Safari"], false),
                ("go to youtube and find a song", FrontRule.names(host: "www.youtube.com"), false),
                ("Find the file then open Finder", ["Finder"], false),
                ("please, thanks", ["Safari"], false),
            ]
            let wrong = rows.filter { FrontRule.allows(words: $0.0, names: $0.1) != $0.2 }.map(\.0)
            check("r20c 9: the front is allowed only when the open is the whole order \(wrong)", wrong.isEmpty)
            func app(_ words: String) -> String {
                opens = []
                _ = deskTools(words).call("app_open", ["app": "Safari"])
                return opens.joined(separator: ",")
            }
            check("r20c 9: app_open with the desk: a plain open comes to the front, an open with other work stays behind",
                  app("can you open Safari for me, please") == "front:com.apple.Safari"
                  && app("open Safari and look up the weather") == "behind:com.apple.Safari"
                  && app("don't open Safari") == "behind:com.apple.Safari")
            check("r20c 9: a routine step comes to the front only for the app a whole-order open names",
                  routine("open Safari") == "front:com.apple.Safari,behind:notion.id"
                  && routine("open Safari and run my morning routine") == "behind:com.apple.Safari,behind:notion.id")
        }

        // Item 7: a spoken app name that differs from the real name.
        do {
            func app(_ words: String) -> String {
                opens = []
                _ = deskTools(words).call("app_open", ["app": "chrome"])
                return opens.joined(separator: ",")
            }
            let google = FrontRule.names(host: "mail.google.com")
            check("r20c 7: \"open chrome\" brings Google Chrome to the front; \"don't open chrome\" does not; Gmail names mail.google.com",
                  app("open chrome") == "front:com.google.Chrome" && app("don't open chrome") == "behind:com.google.Chrome"
                  && app("open chrome and find a song") == "behind:com.google.Chrome"
                  && FrontRule.allows(words: "open Gmail", names: google) && FrontRule.allows(words: "open Gmail", names: FrontRule.names(host: "gmail.com"))
                  && !FrontRule.allows(words: "open Gmail and send a message to Sam", names: google)
                  && FrontRule.names(host: "www.youtube.com") == ["youtube.com", "youtube"])
        }

        // Item 8: the Needs you pill's mark is a clear amber question mark. R22-L: the 14 pt task token (asking B: an amber
        // gap ring and a pen-drawn "?") replaces the amber circle with a stock "?" symbol.
        check("r20c 8: the Needs you pill shows a clear amber question mark (R22-L: the asking task token)",
              source("TaskWorkWindow.swift").contains("TaskStatePill(phase: item.phase, arc: item.phase == .running ? arc : nil)")
              && TaskTokenDrawing.of(.asking).glyph == .question && TaskTokenDrawing.of(.asking).role == .ask)

        // Item 5: three tasks at once, 50 times, through the pool with a fake runner and a test task store (temp folder,
        // never the real store). Each run reads its words off main (TaskFacts), the pool records on main, and some runs
        // are stopped from main while their script runs (the stop flag is under a lock now).
        do {
            let ps = "merlin.r20c.pool.\(UUID().uuidString)"
            let pd = UserDefaults(suiteName: ps)!
            defer { pd.removePersistentDomain(forName: ps) }
            pd.set(Data("[]".utf8), forKey: DockAppStore.defaultsKey)
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-r20c-pool-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let memory = TaskMemory(folder: root.appendingPathComponent("tasks", isDirectory: true), settings: Settings(defaults: pd))
            let empty = AgentToolResult(text: "", isError: false)
            let mac = MacBackend(contacts: { _ in empty }, calendarList: { _ in empty },
                                 calendarAdd: { _, _, _ in AgentToolResult(text: "No.", isError: true) }, confirmEvent: { _, _, _ in false },
                                 remindersAdd: { _, _ in AgentToolResult(text: "No.", isError: true) }, confirmReminder: { _, _ in false },
                                 remindersList: { empty }, files: { _ in empty }, shortcutNames: { [] },
                                 runShortcut: { _, _ in empty }, confirmShortcut: { _, _ in false })
            let msgs = MessagesBackend(send: { _, _ in AgentToolResult(text: "Not sent (a test).", isError: true) }, confirm: { _, _, _ in false })
            let pool = AgentPool(makeTools: { _ in fakeWiringTools(pd, mac: mac, messages: msgs) }, saveNote: { _, _ in "Saved in the note x" },
                                 report: { _ in }, spend: AgentSpend(defaults: pd), store: pd)
            pool.taskMemory = memory
            pool.makeRunner = { _ in
                FakeAgentRunner(script: { _, t in
                    _ = TaskFacts.learn(ownWords: t.userWords ?? t.request) // off main, three at once
                    for _ in 0..<20 where !t.cancelled { Thread.sleep(forTimeInterval: 0.001) }
                    _ = t.toolNames
                    return "Done: the plan is ready."
                })
            }
            func pump(_ done: () -> Bool, _ limit: TimeInterval = 10) {
                let end = Date().addingTimeInterval(limit)
                while !done() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
            }
            let bots = AgentBots(pool: pool, folder: root.appendingPathComponent("bots", isDirectory: true))
            let three = (0..<3).compactMap { bots.create(name: "Pool \($0)", role: "plans", model: "haiku") }
            var mostAtOnce = 0, rounds = 0
            for round in 0..<50 where three.count == 3 {
                for (i, b) in three.enumerated() { bots.send("plan my revision week \(round) part \(i)", to: b.id) }
                mostAtOnce = max(mostAtOnce, pool.jobs.filter { $0.state == .working }.count)
                if round % 5 == 0, let first = pool.jobs.first?.id { pool.stop(first) }
                pump({ pool.jobs.isEmpty })
                if pool.jobs.isEmpty { rounds += 1 }
            }
            let pastOK = pool.pastBlock("plan my revision week 3 part 1", origin: .user)?.hasPrefix(TaskMemory.blockTitle) == true
            check("r20c 5: three tasks at once, 50 times (fake runner, test store): no crash, every job ends, every run recorded",
                  three.count == 3 && rounds == 50 && mostAtOnce == 3 && memory.entries.count == 150 && pastOK
                  && memory.file.path.hasPrefix(root.path))
        }

        // Item 4: the held opens of a task go when the task leaves the tray.
        do {
            let tray = TaskTray(source: nil)
            let gone = tray.beginRun(task: "find a train", stop: {}), stays = tray.beginRun(task: "find a bus", stop: {})
            tray.runHeld(gone, .draft)
            tray.runHeld(stays, .page(URL(string: "https://example.com/a")!))
            tray.endRun(gone, .done("Found it."))
            let before = tray.held[gone] == [.draft]
            tray.seen(gone)
            check("r20c 4: a task that leaves the tray takes its held opens along; another task keeps its own",
                  before && tray.held[gone] == nil && tray.items.allSatisfy { $0.id != gone }
                  && tray.held[stays] == [.page(URL(string: "https://example.com/a")!)])
        }
    }
}
