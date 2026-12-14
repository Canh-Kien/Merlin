import AppKit

/// Round 22, order R22-S ("smarter"): prompts that name the items and check before done (S2), a truthful end (S3),
/// page reading for the spoken run (S4), an answer that joins the waiting run (S5) and a circle for every acting run
/// (S1b). Local checks only: no model, no send, no real store.
extension FeatureTests {
    @MainActor
    static func r22sChecks(_ check: (String, Bool) -> Void) {
        let ctx = ActionContext(apps: FakeAgentWorkspace().apps, songs: [], routines: [])

        // MARK: S2 (prompts: p1, p2+p9c, p5a+p8a)
        let base = AgentLoop.systemPrompt(), spoken = AgentLoop.systemPrompt(spoken: true) + AgentLoop.spokenPart
        check("r22s S2 p1: the reply rule names the concrete items and the default used, in 1-2 short sentences",
              base.contains("reply in 1-2 short plain sentences that name the concrete items") && base.contains("such as 09:00")
              && !base.contains("ONE short plain sentence") && AgentLoop.spokenPart.contains("reply in 1-2 short sentences that"))
        check("r22s S2 p1: before done, each tool result is checked (an error, a declined dialog or a skipped step is not done)",
              base.contains("Before you say done, check each tool result: a tool error, a declined dialog or a skipped step is not done.")
              && AgentLoop.spokenPart.contains("a tool error, a declined dialog or a skipped step is not done"))
        check("r22s S2 p1: the talk cap of 3 sentences stays", spoken.contains("in at most 3 short sentences")
              && AgentLoop.spokenAnswerPrompt().contains("in at most 3 short sentences"))
        let wp = AgentLoop.workerPrompt()
        check("r22s S2 p2: the worker has a METHOD (plan, WebFetch the source for a price, time or number, check each part)",
              wp.contains("METHOD: first a short plan")
              && wp.contains("For any price, time or number, read the source page with WebFetch")
              && wp.contains("check each part of the TASK") && !wp.contains("Work economically"))
        check("r22s S2 p9c: the worker's final reply: answer, up to 3 item lines, Assumed, Not confirmed, Needs your answer, Pages used",
              wp.contains("up to 3 lines of the form \"name, price or time, URL\"") && wp.contains("\"Assumed:\"")
              && wp.contains("\"Not confirmed:\"") && wp.contains("\"Needs your answer:\"") && wp.contains("Pages used:"))
        check("r22s S2 p2: the worker runs at effort medium (its arguments carry --effort medium)",
              AgentLoop.Profile.worker.effort == "medium"
              && { let a = AgentLoop.arguments(request: "t", port: 1, token: "k", model: "sonnet", profile: .worker)
                   return a.firstIndex(of: "--effort").map { a[$0 + 1] } == "medium" }())
        let sap = AgentLoop.spokenAnswerPrompt()
        check("r22s S2 p5a: the talk-only prompt has the lookup rule and the 3-search limit, no WebFetch and no start_agent",
              sap.contains("is a lookup, not chat: use WebSearch first (at most three searches)") && sap.contains("(source: <site name>)")
              && !sap.contains("WebFetch") && !sap.contains("start_agent"))
        let monzo = "compare Monzo and Starling for a student"
        check("r22s S2 p8a: 'compare Monzo and Starling for a student' runs on Sonnet at effort low, talk only",
              AgentRequest.spokenModel(monzo, context: ctx) == .sonnet && AgentRequest.spokenEffort(monzo, context: ctx) == "low"
              && AgentRequest.spokenTalkOnly(monzo, context: ctx))
        let haiku = ["how many moons does jupiter have", "what is the capital of peru", "who wrote hamlet"]
            .filter { AgentRequest.spokenModel($0, context: ctx) != .haiku }
        check("r22s S2 p8a: a quick fact question of at most 8 words keeps Haiku: \(haiku)", haiku.isEmpty)
        let sonnet = ["what is the best bank account for a student", "which is cheaper the bus or the train to leeds",
                      "should I buy the iphone or the pixel", "what is the capital city of the country that hosted the 2016 olympics",
                      "I'm bored", "tell me something about elasticity"]
            .filter { AgentRequest.spokenModel($0, context: ctx) != .sonnet }
        check("r22s S2 p8a: a weighing word, more than 8 words or other talk runs on Sonnet: \(sonnet)", sonnet.isEmpty)
        check("r22s S2: talk-only stays WebSearch only with no Merlin tool",
              { let p = AgentRequest.spokenProfile(monzo, context: ctx); return !p.merlinTools && p.webTools == ["WebSearch"] }())

        // MARK: S3 (a truthful end, p7)
        var rd = AgentLoop.Reader()
        rd.read(#"{"type":"result","subtype":"error_max_turns","is_error":true,"result":"secret cli text"}"#)
        check("r22s S3: the Reader keeps is_error and the subtype", rd.isError && rd.subtype == "error_max_turns")
        check("r22s S3: error_max_turns, error_during_execution, budget and is_error map to one fixed line with an action",
              AgentLoop.cliFault(subtype: "error_max_turns", isError: true) == AgentLoop.faultTurns
              && AgentLoop.cliFault(subtype: "error_during_execution", isError: true) == AgentLoop.faultRun
              && AgentLoop.cliFault(subtype: "error_max_budget_usd", isError: true) == AgentLoop.faultBudget
              && AgentLoop.cliFault(subtype: "success", isError: true) == AgentLoop.faultError
              && AgentLoop.cliFault(subtype: "success", isError: false) == nil && AgentLoop.cliFault(subtype: nil, isError: false) == nil
              && [AgentLoop.faultTurns, AgentLoop.faultRun, AgentLoop.faultBudget, AgentLoop.faultError].allSatisfy { !$0.contains("secret") })
        let line = "I ran the shortcut for you."
        func kind(_ l: String = line, steps: Int, ok: Int, web: Bool = false, declined: Bool = false, stopped: Bool = false,
                  armed: Bool = false) -> TaskEnd.Kind {
            TaskEnd.kind(.done(l), stopped: stopped, declined: declined, armed: armed, steps: steps, okCalls: ok, web: web)
        }
        check("r22s S3: tools tried and none worked (no web, no ASK:, not stopped) is failed, not stopped",
              kind(steps: 1, ok: 0) == .failed && kind(steps: 3, ok: 0) == .failed)
        check("r22s S3: a declined dialog stays declined; a stop stays stopped; an ASK: end stays stopped; an armed question asks",
              kind(steps: 1, ok: 0, declined: true) == .declined && kind(steps: 1, ok: 0, stopped: true) == .stopped
              && kind("ASK: Which shortcut?", steps: 1, ok: 0) == .stopped && kind(steps: 1, ok: 0, armed: true) == .asking)
        check("r22s S3: a no-tool answer, a web answer and a run with one working tool stay done",
              kind(steps: 0, ok: 0) == .done && kind(steps: 1, ok: 0, web: true) == .done && kind(steps: 2, ok: 1) == .done
              && TaskEnd.kind(.done(line), stopped: false, declined: false, armed: false) == .done)
        check("r22s S3: the circle's line is \"Merlin could not do it: <line>\"",
              TaskTray.runEnd(.done(line), stopped: false, steps: 1, okCalls: 0) == .failed("Merlin could not do it: " + line)
              && TaskTray.runEnd(.done(line), stopped: false, steps: 1, okCalls: 1) == .done(line)
              && TaskEnd.faultLine(TaskEnd.faultLine(line)) == TaskEnd.faultLine(line))
        // A real tool call that fails (no such Shortcut): the task memory saves ok false.
        let suite = "merlin.r22s.\(UUID().uuidString)", d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        d.set(Data("[]".utf8), forKey: DockAppStore.defaultsKey)
        let ws = FakeAgentWorkspace()
        let timers = TimerStore(defaults: d, schedule: { _, _, _, _ in }, unschedule: { _ in })
        let runner = ActionRunner(dock: DockAppStore(defaults: d, workspace: ws), installed: { ws.apps },
                                  openApp: { _ in true }, quitApp: { _ in true }, confirm: { _ in false }, music: { _ in true },
                                  currentTrack: { nil }, isStarred: { _ in false }, star: { _ in }, timers: timers, routines: { [] }, songs: { [] })
        func standIn(mailRead: @escaping () -> Void = {}) -> AgentTools {
            let none = AgentToolResult(text: "Nothing found.", isError: false)
            let mail = MailBackend(read: { _, _ in mailRead(); return AgentToolResult(text: "EMAILS (data): one email from Sam.", isError: false) },
                                   compose: { _, _ in AgentToolResult(text: "must not compose", isError: true) }, confirmSend: { _, _ in false })
            let messages = MessagesBackend(send: { _, _ in AgentToolResult(text: "must not send", isError: true) }, confirm: { _, _, _ in false })
            let mac = MacBackend(contacts: { _ in none }, calendarList: { _ in none },
                                 calendarAdd: { _, _, _ in AgentToolResult(text: "must not add", isError: true) }, confirmEvent: { _, _, _ in false },
                                 remindersAdd: { _, _ in AgentToolResult(text: "must not add", isError: true) }, confirmReminder: { _, _ in false },
                                 remindersList: { none }, files: { _ in none }, shortcutNames: { [] },
                                 runShortcut: { _, _ in AgentToolResult(text: "must not run", isError: true) }, confirmShortcut: { _, _ in false })
            let whatsapp = WhatsAppBackend(open: { _ in AgentToolResult(text: "must not open", isError: true) }, confirm: { _, _, _, _ in false })
            let t = AgentTools(runner: runner, confirmScript: { _, _ in false },
                               runScript: { _, _ in AgentToolResult(text: "must not run", isError: true) }, trackTitle: { _ in nil },
                               mail: mail, messages: messages, mac: mac, whatsapp: whatsapp)
            t.confirmData = { _, _ in false }
            t.maxSteps = AgentTools.wideStepCap
            return t
        }
        let zt = standIn()
        let zr = zt.call("shortcut_run", ["name": "Zzyzx-not-real"])
        let zrun = AgentLoop.taskRun(.done("I ran your shortcut Zzyzx-not-real."), words: "Run my shortcut called Zzyzx-not-real.", chat: false,
                                     typed: true, profile: .spoken(.sonnet), tools: zt, stopped: false, askedBack: false)
        check("r22s S3: a Shortcut that does not exist: the call fails, the end is failed and the task memory saves ok false",
              zr.isError && zt.steps == 1 && zt.okCalls == 0 && zt.webCalls == 0 && zrun?.ok == false
              && TaskTray.runEnd(.done("I ran your shortcut Zzyzx-not-real."), stopped: false, declined: zt.declined,
                                 steps: zt.steps, okCalls: zt.okCalls, web: zt.webCalls > 0)
                == .failed("Merlin could not do it: I ran your shortcut Zzyzx-not-real."))

        // MARK: S4 (page reading, p3+p9a)
        let train = "Find the cheapest train to Leeds on Friday."
        let sp = AgentRequest.spokenProfile(CommandCenter.cleaned(train), context: ctx)
        check("r22s S4: a spoken run with Merlin's tools has WebSearch and WebFetch; talk only and Local keep WebSearch only",
              sp.merlinTools && sp.webTools == ["WebSearch", "WebFetch"]
              && AgentLoop.Profile.spoken(.haiku, tools: false).webTools == ["WebSearch"]
              && AgentLoop.Profile.local(sp).webTools == ["WebSearch"] && AgentLoop.Profile.local(.worker).webTools == ["WebSearch", "WebFetch"]
              && !TaskMemory.webUngated(sp) && TaskMemory.webUngated(.spoken(.haiku, tools: false)))
        let sa = AgentLoop.arguments(request: train, port: 1, token: "t", model: "sonnet", profile: sp)
        let settings = sa.firstIndex(of: "--settings").map { sa[$0 + 1] } ?? ""
        check("r22s S4: the spoken run's arguments carry WebFetch and the gate hook whose matcher holds WebFetch",
              sa.firstIndex(of: "--tools").map { sa[$0 + 1] } == "WebSearch,WebFetch" && sa.contains("WebFetch")
              && settings.contains("WebFetch|WebSearch") && settings.contains("X-Merlin-Gate: 1"))
        let sprompt = AgentLoop.spokenPart
        check("r22s S4: the prompt: search, then read the best 1-2 pages; an unreadable page -> start_agent with the owner's words, never in Local mode; one paragraph",
              sprompt.contains("read the best 1-2 result pages with it (at most three fetches)")
              && sprompt.contains("call start_agent with the user's own words of the REQUEST")
              && sprompt.contains("with no WebFetch (Local mode) never start_agent") && sprompt.contains("in ONE paragraph"))
        // The gate after a private read (webGate is unchanged): the spoken profile's WebFetch asks with the full address.
        var asked: [String] = []
        let gt = standIn()
        gt.confirmData = { title, body in asked.append(title + "\n" + body); return false }
        let read = gt.call("mail_read", ["count": 1])
        let url = "https://www.example.com/leeds?from=mail"
        let noFetch = gt.webGate("WebFetch", ["url": url])
        check("r22s S4: after mail_read, the spoken run's WebFetch shows the owner the full address and a No blocks the call",
              !read.isError && asked.count == 1 && asked[0].contains(url) && !noFetch.allow && gt.webCalls == 0)
        let yt = standIn()
        var yesAsked = 0
        yt.confirmData = { _, _ in yesAsked += 1; return true }
        _ = yt.call("mail_read", ["count": 1])
        let yesFetch = yt.webGate("WebFetch", ["url": url])
        check("r22s S4: a Yes lets that one call through (and it still asked)", yesFetch.allow && yesAsked == 1 && yt.webCalls == 1)
        let ct = standIn()
        ct.maxWebCalls = AgentTools.webCallCap
        let allowed = (0..<10).filter { ct.webGate("WebSearch", ["query": "leeds train \($0)"]).allow }.count
        let wt = standIn() // a worker: no cap
        let wAllowed = (0..<10).filter { wt.webGate("WebSearch", ["query": "leeds train \($0)"]).allow }.count
        check("r22s S4: at most 8 web calls a run (code, not only the prompt); a worker has no such cap",
              AgentTools.webCallCap == 8 && allowed == 8 && ct.webCalls == 8 && wAllowed == 10)

        // S5 (p6): an answer joins the waiting run.
        let order = "book me a table"
        let circle = AgentRequest.Pending(text: order, at: Date(), question: "Which restaurant, for how many people, and what time?",
                                          words: order, trayID: UUID(), typed: true)
        var noCircle = circle; noCircle.trayID = nil
        let answer = "Friday at 3 pm"
        var jTask = "", jWords = ""
        if case .join(_, let t, let w)? = AgentRequest.typedAnswer(answer, pending: nil, waiting: [circle], context: ctx) { jTask = t; jWords = w }
        check("r22s S5: while a circle waits, a full answer (\"Friday at 3 pm\") joins its task; the own words hold no question",
              !CalendarIntent.isRequest(answer) && jTask.contains(order) && jTask.contains(answer) && jWords.contains(answer)
              && !jWords.contains("Which restaurant"))
        check("r22s S5: with no circle waiting, the old gates stay (a question word or a non-fragment does not join)",
              AgentRequest.typedAnswer("what time is it in Tokyo", pending: noCircle, waiting: [], context: ctx) == nil
              && AgentRequest.followUpTask(pending: order, asked: Date(), answer: "what about Friday at 3 pm", context: ctx) == nil
              && AgentRequest.followUpTask(pending: order, asked: Date(), answer: "what about Friday at 3 pm", context: ctx, waiting: true) == nil)
        check("r22s S5: while a circle waits, the end words, a named agent and an open chat still exit",
              AgentRequest.typedAnswer("cancel", pending: nil, waiting: [circle], context: ctx) == .endWait(circle)
              && AgentRequest.typedAnswer(answer, pending: nil, waiting: [circle], context: ctx, namesAgent: true) == nil
              && AgentRequest.followUpTask(pending: order, asked: Date(), answer: answer, context: ctx, chatOpen: true, waiting: true) == nil)
        check("r22s S5: while a circle waits, a request of its own still goes alone (\"text Sam I'm late\")",
              AgentRequest.followUpTask(pending: order, asked: Date(), answer: "text Sam I'm late", context: ctx, waiting: true) == nil)
        check("r22s S5: while a circle waits, an exact route still goes alone (\"open Safari\")",
              AgentRequest.followUpTask(pending: order, asked: Date(), answer: "open Safari", context: ctx, waiting: true) == nil)
        // No fragment gate while a circle waits; the third addition keeps the order-verb and question-word exits.
        check("r22s S5: while a circle waits, \"take a screenshot\" goes alone (an order verb first); with no circle it still goes alone",
              AgentRequest.followUpTask(pending: order, asked: Date(), answer: "take a screenshot", context: ctx, waiting: true) == nil
              && AgentRequest.followUpTask(pending: order, asked: Date(), answer: "take a screenshot", context: ctx) == nil)
        let weather = "what's the weather in Paris", tidy = "tidy my downloads"
        check("r22s add3: while a circle waits, \"what's the weather in Paris\" does not join and the box gives it to the chat route",
              AgentRequest.typedAnswer(weather, pending: nil, waiting: [circle], context: ctx) == nil
              && AgentRequest.followUpTask(pending: order, asked: Date(), answer: weather, context: ctx, waiting: true) == nil
              && AgentRequest.typedPath(weather, context: ctx, hasTurns: false, blocked: false, local: false, agentNamed: false) == .chat)
        check("r22s add3: while a circle waits, \"tidy my downloads\" (and with a polite opener) does not join and takes its normal route",
              AgentRequest.typedAnswer(tidy, pending: nil, waiting: [circle], context: ctx) == nil
              && AgentRequest.typedAnswer("please " + tidy, pending: nil, waiting: [circle], context: ctx) == nil
              && AgentRequest.followUpTask(pending: order, asked: Date(), answer: "could you " + tidy, context: ctx, waiting: true) == nil
              && AgentRequest.typedPath(tidy, context: ctx, hasTurns: false, blocked: false, local: false, agentNamed: false) == .agent)
        let joins = ["Friday at 3 pm", "the second one", "microeconomics", "Sam", "yes"].filter {
            if case .join? = AgentRequest.typedAnswer($0, pending: nil, waiting: [circle], context: ctx) { return true }
            return false }
        check("r22s add3: while a circle waits, other answers still join (\"Friday at 3 pm\", \"the second one\", \"microeconomics\"); \"cancel\" ends the wait",
              joins.count == 5 && AgentRequest.typedAnswer("cancel", pending: nil, waiting: [circle], context: ctx) == .endWait(circle))
        check("r22s add3: the work window's reply field (answerTask) has no gates: an order-verb or question answer joins there",
              AgentRequest.answerTask(circle, answer: tidy).hasSuffix(" — " + tidy)
              && AgentRequest.answerTask(circle, answer: weather).hasSuffix(" — " + weather))
        check("r22s S5: while a circle waits, a calendar or reminder order still goes alone",
              AgentRequest.followUpTask(pending: order, asked: Date(), answer: "remind me to call mum at 5pm", context: ctx, waiting: true) == nil)

        check("r22s S5: the answer waits 5 minutes (300 s, it was 90 s); after that it goes its own way",
              AgentRequest.followUpWindow == 300
              && AgentRequest.typedAnswer(answer, pending: nil, waiting: [circle], now: Date().addingTimeInterval(240), context: ctx) != nil
              && AgentRequest.typedAnswer(answer, pending: nil, waiting: [circle], now: Date().addingTimeInterval(310), context: ctx) == nil)
        let s5prompt = AgentLoop.systemPrompt()
        check("r22s S5: the prompt: one question may ask up to 3 details; a different order in the newest words is done instead",
              s5prompt.contains("one question may ask for up to 3 missing details at once")
              && s5prompt.contains("if the newest words are a different order, do that order"))
        let mainS5 = (try? String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("main.swift"),
                                  encoding: .utf8)) ?? ""
        check("r22s S5: the voice answer path passes the waiting circle too; Dismiss still ends the wait",
              mainS5.contains("question: pending.question, waiting: pending.trayID != nil)")
              && mainS5.contains("private func dismissFromWindow(_ id: UUID)"))

        // Second addition (A): the one hand-off decision, as handOff had it inline.
        let orders = ["start a timer for 10 minutes", "should I delete my old photos", "don't open Safari", "<< act >>",
                      "book me a table for two tonight", "what is a price ceiling", "text Sam I'm late", "remind me to call mum at 5pm"]
        check("r22s A: ChatHandoff.decide is the old inline guard: not own words first, then no runner, no hook or the veto re-asks, else the run",
              orders.allSatisfy { w in
                  ChatHandoff.decide(words: w, mayAct: false, context: ctx, hook: true) == .notOwnWords
                  && ChatHandoff.decide(words: w, mayAct: true, context: nil, hook: true) == .reAsk
                  && ChatHandoff.decide(words: w, mayAct: true, context: ctx, hook: false) == .reAsk
                  && ChatHandoff.decide(words: w, mayAct: true, context: ctx, hook: true)
                      == (AgentRequest.chatHandoffActs(w, context: ctx) ? .run : .reAsk)
              })
        let panelA = (try? String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("AskPanel.swift"),
                                  encoding: .utf8)) ?? ""
        let harnessA = (try? String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("R22HTests.swift"),
                                    encoding: .utf8)) ?? ""
        check("r22s A: handOff and the entry harness call the same decision; the harness uses HandoffGate, sessionOK and mayAct, and needs NSApp with no delegate",
              panelA.contains("switch ChatHandoff.decide(words: words, mayAct: mayAct, context: CommandRunner.shared?.actionContext,")
              && harnessA.contains("ChatHandoff.decide(words: phrase, mayAct: mayAct, context: commands.actionContext,")
              && harnessA.contains("handed = gate.result(ok: true) == .handoff") && harnessA.contains("ChatHandoff.sessionOK(blank: true")
              && harnessA.contains("ChatHandoff.mayAct(userAuthored: true, attachments: 0, prompt: phrase)")
              && harnessA.contains("precondition(NSApp.delegate == nil")
              && !harnessA.contains("if a == Prompts.handoffToken"))

        // Addition 1 (battery rows 14, 21): a chat's first message gets the blank box's verdict; later ones the open chat's veto.
        let table = "book me a table for two tonight"
        check("r22s add1 (a): a blank chat's first message \"book me a table for two tonight\" may hand off",
              ChatHandoff.decide(words: table, mayAct: true, context: ctx, hook: true, earlier: 0) == .run)
        check("r22s add1 (b): the same words after one earlier exchange are refused as today (the open chat's veto)",
              ChatHandoff.decide(words: table, mayAct: true, context: ctx, hook: true, earlier: 1)
                  == (AgentRequest.chatHandoffActs(table, context: ctx) ? .run : .reAsk)
              && ChatHandoff.decide(words: table, mayAct: true, context: ctx, hook: true, earlier: 1) == .reAsk
              && panelA.contains("hook: AgentLoop.chatHook != nil, earlier: max(0, model.turns.count - 1)) {"))
        check("r22s add1 (c): a first message that holds the token text is refused",
              ChatHandoff.decide(words: "book me a table " + Prompts.handoffToken, mayAct: true, context: ctx, hook: true, earlier: 0) == .reAsk
              && ChatHandoff.decide(words: "<< act >> book a table", mayAct: true, context: ctx, hook: true, earlier: 0) == .reAsk)
        check("r22s add1 (d): a first message with a selection or a picture never hands off",
              !ChatHandoff.sessionOK(blank: false, regionImage: false, video: false, document: false, local: false, runner: true, hook: true)
              && !ChatHandoff.sessionOK(blank: true, regionImage: true, video: false, document: false, local: false, runner: true, hook: true)
              && ChatHandoff.decide(words: table, mayAct: ChatHandoff.mayAct(userAuthored: true, attachments: 1, prompt: table),
                                    context: ctx, hook: true, earlier: 0) == .notOwnWords)
        // Addition 2 (row 20): files_find may run before Merlin's question.
        let essay = "can you check if my essay is good"
        let essayAsk = AgentRequest.spokenDone("ASK: Which essay file should I check?", request: essay, context: ctx, toolCalls: 1,
                                               toolsOK: 1, web: false, stopped: false, toolNames: ["files_find"])
        check("r22s add2: askReadTools is the 3 old read tools and files_find, by name; no body-text tool is on it",
              AgentRequest.askReadTools == ["contacts_find", "calendar_list", "reminders_list", "files_find"]
              && ["mail_read", "read_agent_messages", "search_my_history", "whatsapp_send", "messages_send"].allSatisfy { !AgentRequest.askReadTools.contains($0) })
        check("r22s add2: \"can you check if my essay is good\": a files_find then a question waits for the answer; after mail_read it does not",
              essayAsk.awaitAnswer && essayAsk.line == "Which essay file should I check?"
              && !AgentRequest.spokenDone("ASK: Which essay file should I check?", request: essay, context: ctx, toolCalls: 2, toolsOK: 2,
                                          web: false, stopped: false, toolNames: ["files_find", "mail_read"]).awaitAnswer)
        // The panel's count (`max(0, model.turns.count - 1)`, pinned above) on a real model: 0 at the first message, 1 after one exchange.
        let first = AskModel(selection: Selection(text: "", appName: "Notes", context: ContextBox(resolved: nil), pid: 0, mouse: .zero), footnote: "")
        first.onUserAsk = { _ in }
        first.ask(display: table, prompt: table, userAuthored: true)
        let later = AskModel(selection: Selection(text: "", appName: "Notes", context: ContextBox(resolved: nil), pid: 0, mouse: .zero), footnote: "")
        later.onUserAsk = { _ in }
        later.commandTurn(id: nil, question: "what is a price ceiling", line: "A legal top price.")
        later.ask(display: table, prompt: table, userAuthored: true)
        check("r22s add1: on a real chat model the earlier count is 0 at the first message and 1 after one exchange",
              first.turns.count == 1 && max(0, first.turns.count - 1) == 0 && later.turns.count == 2 && max(0, later.turns.count - 1) == 1)
        check("r22s add1: talk and a notAnOrder start stay in a blank chat's first message too",
              ChatHandoff.decide(words: "what is a price ceiling", mayAct: true, context: ctx, hook: true, earlier: 0) == .reAsk
              && ChatHandoff.decide(words: "don't open Safari", mayAct: true, context: ctx, hook: true, earlier: 0) == .reAsk)
    }
}



