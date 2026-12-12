import AppKit

/// Round 20, Group B: the carry-over rows (an unarmed question end, the Dismiss button), the focus log and the front
/// rule. Fakes only: no model, no send, no real store, no real open.
extension FeatureTests {
    @MainActor
    static func r20bChecks(_ check: (String, Bool) -> Void) {
        let ws = FakeAgentWorkspace()
        let suite = "merlin.r20b.test"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        d.set(Data("[]".utf8), forKey: DockAppStore.defaultsKey)
        let timers = TimerStore(defaults: d, schedule: { _, _, _, _ in }, unschedule: { _ in })
        let runner = ActionRunner(dock: DockAppStore(defaults: d, workspace: ws), installed: { ws.apps }, openApp: { _ in true },
                                  quitApp: { _ in true }, confirm: { _ in false }, music: { _ in true }, currentTrack: { nil },
                                  isStarred: { _ in false }, star: { _ in }, timers: timers, routines: { [] }, songs: { [] })
        func tools(_ request: String) -> AgentTools {
            let t = AgentTools(runner: runner, confirmScript: { _, _ in false },
                               runScript: { _, _ in AgentToolResult(text: "must not run", isError: true) }, trackTitle: { _ in nil })
            t.request = request
            return t
        }
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        func source(_ name: String) -> String { (try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)) ?? "" }
        let main = source("main.swift")

        // Carry-over (a): a question end with no ASK: mark and no armed answer path is stopped, never done, and not ok.
        let q = "Which folder should I tidy?"
        let wide = TaskTray.runEnd(.done(q), stopped: false, shown: q, unclear: true, askedBack: true)
        let bare = TaskTray.runEnd(.question, stopped: false, shown: "What should the note say?", askedBack: true)
        let run = AgentLoop.taskRun(.done(q), words: "tidy a folder", chat: false, typed: true, profile: .quick, tools: tools("tidy a folder"),
                                    stopped: false, askedBack: true)
        check("r20b carry-over: an unarmed plain question end (wide, bare order) is stopped with the note and not ok",
              wide == .stopped(TaskEnd.askNote(q, unclear: true)) && bare == .stopped(TaskEnd.askNote("What should the note say?"))
              && run?.ok == false && run?.askedBack == true
              && TaskTray.runEnd(.done(q), stopped: false, armed: true, shown: q, askedBack: true) == .asking(q, [])
              && TaskTray.runEnd(.done("Done: the folder is tidy."), stopped: false) == .done("Done: the folder is tidy.")
              && TaskTray.runEnd(.question, stopped: false) == .done("Continued as a question to you."))
        check("r20b carry-over: the app passes askedBack to the circle at every round, the bare order's question too",
              main.contains("unclear: round >= AgentRequest.maxAskRounds, askedBack: askedBack)")
              && main.contains("if round < AgentRequest.maxAskRounds, self.askedFollowUp(text, spoken: followUp, wide: true")
              && main.contains("askedBack = true // R20 B (carry-over): a bare order's question"))

        // Carry-over (b): the question card's Dismiss ends the wait the same way as a typed "cancel".
        do {
            let tray = TaskTray(source: nil)
            let id = tray.beginRun(task: "text tom", stop: {})
            tray.endRun(id, .asking("Which Tom?", ["Tom Baker", "Tom Reed"]))
            var replies: [String] = [], dismissed: [UUID] = []
            tray.onReply = { _, w, _ in replies.append(w) }
            tray.onDismiss = { i in dismissed.append(i); tray.endAsking(i, TaskTray.endedQuestionLine) }
            tray.dismissQuestion(id)
            let item = tray.items.first { $0.id == id }
            let bare = TaskTray(source: nil) // no app wiring: the card still ends the wait
            let id2 = bare.beginRun(task: "email tom", stop: {})
            bare.endRun(id2, .asking("Which Tom?", []))
            bare.dismissQuestion(id2)
            let window = source("TaskWorkWindow.swift")
            check("r20b carry-over: Dismiss ends the wait (no reply words, stopped, not needs-you), the window has the button",
                  dismissed == [id] && replies.isEmpty && item?.needsAnswer == false && item?.phase == .stopped
                  && item?.job.step == TaskTray.endedQuestionLine && tray.answerIDs.isEmpty
                  && bare.answerIDs.isEmpty && bare.items.first { $0.id == id2 }?.phase == .stopped
                  && window.contains("Button { tray.dismissQuestion(item.id) }") && window.contains("Text(\"Dismiss\")")
                  && main.contains("TaskTray.live()?.onDismiss = {") && main.contains("private func dismissFromWindow(_ id: UUID) {"))
        }

        // B3: the focus log writes one line per front change, none without one, and stays under its cap.
        do {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-r20b-focus-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: tmp) }
            var front: String? = "Notes"
            let log = TaskFocusLog(url: tmp.appendingPathComponent("task-focus.log"), front: { front })
            let start = log.mark("start"), same = log.mark("contacts_find")
            front = "Calculator"
            let moved = log.mark("app_open")
            front = nil
            let unknown = log.mark("mail_draft")
            front = "Calculator"
            let again = log.mark("end")
            let text = (try? String(contentsOf: log.url, encoding: .utf8)) ?? ""
            let fields = text.split(separator: "\n").first?.split(separator: "\t").map(String.init) ?? []
            front = "A"
            for i in 0..<1600 { front = i % 2 == 0 ? "Notes" : "Calculator"; log.mark("app_open") }
            let size = ((try? FileManager.default.attributesOfItem(atPath: log.url.path))?[.size] as? Int) ?? 0
            check("r20b B3: the focus log writes one line for a front change (time, tool, before, after), none without one, capped",
                  start == nil && same == nil && moved != nil && unknown == nil && again == nil
                  && text.split(separator: "\n").count == 1 && fields.count == 4 && Array(fields.dropFirst()) == ["app_open", "Notes", "Calculator"]
                  && size > 0 && size <= TaskFocusLog.maxBytes && TaskFocusLog.live() == nil)
            let toolsSrc = source("AgentTools.swift")
            check("r20b B3: the app's task runs read the front at the start, after each tool and at the end",
                  toolsSrc.contains("focusLog?.mark(name) // R20 B3")
                  && main.contains("if trayID != nil, let log = TaskFocusLog.live() { tools.focusLog = log; log.mark(\"start\") }")
                  && main.contains("tools.focusLog?.mark(\"end\") // R20 B3"))
        }

        // B5: the front rule with a fake desk. Each repaired tool opens behind without case (1), and to the front with it.
        do {
            var opens: [String] = []
            let desk = ActionRunner(dock: DockAppStore(defaults: d, workspace: ws), installed: { ws.apps },
                                    openApp: { id in opens.append("front:\(id)"); return true },
                                    quitApp: { _ in true }, confirm: { _ in false }, music: { _ in true }, currentTrack: { nil },
                                    isStarred: { _ in false }, star: { _ in }, timers: timers, routines: { [] }, songs: { [] })
            desk.openAppBehind = { id in opens.append("behind:\(id)"); return true }
            let log = W2Log()
            var held: [TaskHeldOpen] = []
            var drafts = 0
            let mail = MailBackend(read: { _, _ in AgentToolResult(text: "No mail.", isError: false) },
                                   compose: { _, send in if !send { drafts += 1 }; return AgentToolResult(text: send ? "must not send" : "Draft made.", isError: send) },
                                   confirmSend: { _, _ in false })
            func deskTools(_ words: String?, origin: AgentOrigin = .user, joined: Bool = false) -> AgentTools {
                let t = AgentTools(runner: desk, confirmScript: { _, _ in false },
                                   runScript: { _, _ in AgentToolResult(text: "must not run", isError: true) }, trackTitle: { _ in nil }, mail: mail)
                t.system = w2Backend(log)
                var behind = t.system
                behind.openURLBehind = { u in log.calls.append("behind:\(u.absoluteString)"); return AgentToolResult(text: "Opened.", isError: false) }
                t.system = behind
                if origin != .user { t.applyOrigin(origin) }
                if joined { t.userWords = words } else { t.request = words ?? "" }
                t.onHeldOpen = { held.append($0) }
                return t
            }
            func app(_ words: String?, _ name: String = "Safari", origin: AgentOrigin = .user, joined: Bool = false) -> (String, String) {
                opens = []
                let r = deskTools(words, origin: origin, joined: joined).call("app_open", ["app": name])
                return (opens.joined(separator: ","), r.text)
            }
            let named = app("open Safari, please") // R20-C 9: the whole order is the open
            let notNamed = app("open my notes and tidy them", "Safari")
            let negated = app("don't open Safari, just check the weather")
            let noWords = app(nil, joined: true)
            let joinedNamed = app("please bring up Safari", joined: true)
            let scheduled = app("open Safari", origin: .schedule(UUID()))
            let handoff: (String, String) = {
                opens = []
                let t = deskTools("open Safari and read the page") // a start_agent hand-off: the request is model text
                t.handoff = true
                _ = t.call("app_open", ["app": "Safari"])
                return (opens.joined(separator: ","), "")
            }()
            let bareVerb = app("open it")
            check("r20b B5: app_open comes to the front only when the owner's words name the app after an open verb",
                  named.0 == "front:com.apple.Safari" && !named.1.contains("behind")
                  && notNamed.0 == "behind:com.apple.Safari" && notNamed.1.contains("It opened behind the user's work.")
                  && negated.0 == "behind:com.apple.Safari" && noWords.0 == "behind:com.apple.Safari"
                  && joinedNamed.0 == "front:com.apple.Safari" && scheduled.0 == "behind:com.apple.Safari"
                  && !handoff.0.contains("front:")
                  && bareVerb.0 == "behind:com.apple.Safari")
            opens = []
            _ = desk.run(LibraryAssistant.Action(type: "app_open", title: "Safari"))
            check("r20b B5: the fast path (\"open Safari\" typed to Merlin) still brings the app to the front",
                  opens == ["front:com.apple.Safari"] && source("Actions.swift").contains("let open = activates ? openApp : (openAppBehind ?? openApp)"))

            log.calls = []; held = []
            _ = deskTools("go to youtube").call("open_url", ["url": "https://www.youtube.com/results"])
            _ = deskTools("find me a cake recipe").call("open_url", ["url": "https://example.com/cake"])
            _ = deskTools("never open example.com, find a cake recipe").call("open_url", ["url": "https://example.com/cake"])
            check("r20b B5: open_url goes behind (and is held for the window) unless the words name the site",
                  log.calls == ["open:https://www.youtube.com/results", "behind:https://example.com/cake", "behind:https://example.com/cake"]
                  && held == [.page(URL(string: "https://example.com/cake")!), .page(URL(string: "https://example.com/cake")!)]
                  && source("SystemTools.swift").contains("NSWorkspace.shared.open(url, configuration: config"))

            log.calls = []; held = []
            let shown = deskTools("show my downloads folder").call("open_folder", ["folder": "downloads"])
            let path = deskTools("how big is my downloads folder").call("open_folder", ["folder": "downloads"])
            check("r20b B5: open_folder shows Finder only when the words ask; else it returns the path and holds the folder",
                  log.calls == ["reveal:/Users/w2test/Downloads"] && !shown.isError
                  && path.text.contains("It is at /Users/w2test/Downloads.") && !path.isError
                  && held.count == 1 && { if case .folder(let u) = held[0] { return u.standardizedFileURL.path == "/Users/w2test/Downloads" }; return false }())

            held = []; drafts = 0
            let draft = deskTools("draft an email to probe@example.com about lunch")
                .call("mail_draft", ["to": "probe@example.com", "subject": "Lunch", "body": "Lunch at one?"])
            let mailSrc = source("MailTools.swift")
            check("r20b B5: mail_draft makes the draft with Mail behind and holds Open draft for the window",
                  !draft.isError && drafts == 1 && held == [.draft]
                  && !mailSrc.contains("tell application \"Mail\" to activate") && !mailSrc.contains("\n    activate\n"))

            check("r20b B5: a script that drives the screen gets the extra dialog line, one row per trigger word",
                  AgentTools.usesScreen("tell application \"Notes\" to activate")
                  && AgentTools.usesScreen("tell application \"System Events\" to get name of processes")
                  && AgentTools.usesScreen("keystroke \"v\" using command down")
                  && AgentTools.usesScreen("click button 1 of window 1")
                  && AgentTools.usesScreen("do shell script \"open ~/Desktop\"")
                  && !AgentTools.usesScreen("do shell script \"open -g ~/Desktop\"")
                  && !AgentTools.usesScreen("return (current date) as string")
                  && AgentTools.screenLine == "This step uses your screen."
                  && source("AgentTools.swift").contains("let screen = usesScreen(source) ? \"\\n\" + screenLine : \"\""))
            check("r20b B5: the WhatsApp dialog says WhatsApp comes to the front; the worker never moves the user's tab",
                  source("MessagesWhatsApp.swift").contains("WhatsApp comes to the front.")
                  && source("AgentLoop.swift").contains("never navigate or switch the user's current tab"))
            do {
                let tray = TaskTray(source: nil)
                let id = tray.beginRun(task: "find a train", stop: {})
                let page = URL(string: "https://example.com/a")!
                [TaskHeldOpen.draft, .draft, .page(page), .folder(URL(fileURLWithPath: "/tmp/x")), .page(URL(string: "https://example.com/b")!)]
                    .forEach { tray.runHeld(id, $0) }
                let w = source("TaskWorkWindow.swift")
                check("r20b B5: the held opens are kept once each (three at most) and only the window's buttons open them",
                      tray.held[id] == [.draft, .page(page), .folder(URL(fileURLWithPath: "/tmp/x"))]
                      && w.contains("action(Self.label(open)) { Self.perform(open) }") && w.components(separatedBy: "Self.perform(").count - 1 == 1
                      && TaskWorkView.label(.draft) == "Open draft" && TaskWorkView.label(.page(page)) == "Open page"
                      && TaskWorkView.label(.folder(page)) == "Show folder"
                      && w.contains(".transition(Motion.reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))"))
            }
            check("r20b B5: the rule's word cases (clauses, negation, host names)",
                  FrontRule.allows(words: "open the file then open Finder", names: ["Finder"])
                  && !FrontRule.allows(words: "open the doc but do not open Finder", names: ["Finder"])
                  && !FrontRule.allows(words: "I never launch Spotify", names: ["Spotify"])
                  && FrontRule.allows(words: "Open Notion.", names: ["Notion"])
                  && !FrontRule.allows(words: "open", names: ["Notion"]) && !FrontRule.allows(words: nil, names: ["Notion"])
                  && !FrontRule.allows(words: "open Notionary", names: ["Notion"])
                  && FrontRule.names(host: "www.youtube.com") == ["youtube.com", "youtube"]
                  && FrontRule.names(host: "x.io") == ["x.io"])
        }
    }
}
