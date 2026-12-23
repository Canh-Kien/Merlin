import AppKit

/// A stand-in for a chat, to check what a row's × calls.
private final class FakeRowTarget: DockRowTarget {
    var closedFromUser = 0
    func closeFromUser() { closedFromUser += 1 }
}

extension FeatureTests {
    /// The chat dock: when it shows, what is in it, its place, and the wiring from a row to its chat. No window is made.
    static func dockChecks(_ check: (String, Bool) -> Void) {
        revealChecks(check)
        rowChecks(check)
        placeChecks(check)
        wiringChecks(check)
    }

    private static func revealChecks(_ check: (String, Bool) -> Void) {
        /// Feeds the rule 30 times a second from `from` to `to` and returns what happened, with the time.
        func run(_ r: inout DockReveal, from: Double, to: Double, inZone: Bool, over: Bool = false, blocked: Bool = false,
                 y: (Double) -> CGFloat = { _ in 0 }) -> [(DockReveal.Change, Double)] {
            var watching = true // the mouse has just come in, or is being watched
            return stride(from: from, to: to, by: 1.0 / 30).compactMap { t in
                guard watching else { return nil }
                defer { watching = r.isWatching }
                let c = r.update(inZone: inZone, overDock: over, y: y(t), blocked: blocked, now: t)
                return c == .none ? nil : (c, t)
            }
        }
        var r = DockReveal()
        let first = run(&r, from: 0, to: 1, inZone: true)
        check("dock: the mouse resting on the edge opens it after about 0.3 s",
              first.count == 1 && first[0].0 == .show && first[0].1 >= 0.3 && first[0].1 < 0.36 && r.visible)
        check("dock: it stays while the mouse is over it", run(&r, from: 1, to: 9, inZone: false, over: true).isEmpty)
        check("dock: a short slip out does not close it",
              run(&r, from: 9, to: 9.3, inZone: false).isEmpty && run(&r, from: 9.3, to: 10, inZone: false, over: true).isEmpty)
        let away = run(&r, from: 10, to: 12, inZone: false)
        check("dock: it closes about 0.35 s after the mouse leaves",
              away.count == 1 && away[0].0 == .hide && away[0].1 - 10 >= 0.35 && away[0].1 - 10 < 0.41 && !r.visible)

        // The app only looks at the mouse while `isWatching`, so nothing may be left over from the last time when it stops.
        var t = 12.0
        while r.isWatching { _ = r.update(inZone: false, overDock: false, now: t); t += 1.0 / 30 }
        check("dock: the next rest on the edge opens it again", run(&r, from: 20, to: 21, inZone: true).map(\.0) == [.show])

        r = DockReveal()
        check("dock: passing over the edge does not open it",
              run(&r, from: 0, to: 0.27, inZone: true).isEmpty && run(&r, from: 0.27, to: 0.4, inZone: false).isEmpty
              && run(&r, from: 0.4, to: 0.67, inZone: true).isEmpty)
        r = DockReveal()
        check("dock: sliding along the edge does not open it, stopping there does",
              run(&r, from: 0, to: 0.8, inZone: true, y: { CGFloat($0) * 160 }).isEmpty
              && run(&r, from: 0.8, to: 1.3, inZone: true, y: { _ in 128 }).map(\.0) == [.show])
        r = DockReveal()
        check("dock: a drag that ends on the edge does not open it, until the mouse leaves and comes back",
              run(&r, from: 0, to: 1, inZone: true, blocked: true).isEmpty && run(&r, from: 1, to: 3, inZone: true).isEmpty && r.isWatching
              && run(&r, from: 3, to: 3.1, inZone: false).isEmpty && run(&r, from: 3.1, to: 4, inZone: true).map(\.0) == [.show])

        r = DockReveal()
        check("dock: the shortcut opens it at once and it waits for the mouse",
              r.show(held: true) == .show && run(&r, from: 0, to: 60, inZone: false).isEmpty && r.held)
        check("dock: …then it closes when the mouse has been in it and left",
              run(&r, from: 60, to: 61, inZone: false, over: true).isEmpty && !r.held && run(&r, from: 61, to: 62, inZone: false).map(\.0) == [.hide])
        r = DockReveal()
        _ = r.show(held: true)
        check("dock: the shortcut again hides it, also with the mouse on the edge",
              r.hide() == .hide && run(&r, from: 0, to: 2, inZone: true).isEmpty && !r.visible)

        // The motion: turning back half-way keeps the place and the speed, and nothing bounces.
        var s = DockSpring(value: 0)
        for _ in 0..<12 { s.step(1.0 / 120, to: 1, duration: 0.25) }
        let half = s
        s.step(1.0 / 120, to: 0, duration: 0.17)
        check("dock: turning back half-way does not jump",
              half.value > 0.3 && half.value < 0.95 && half.velocity > 0 && abs(s.value - half.value) < 0.05)
        var least: CGFloat = 1
        for _ in 0..<60 { s.step(1.0 / 120, to: 0, duration: 0.17); least = min(least, s.value) }
        check("dock: it comes to rest without a bounce", s.isSettled(at: 0, within: 0.004) && least > -0.01)
        var enter = DockSpring(value: 0), most: CGFloat = 0
        for _ in 0..<36 { enter.step(1.0 / 120, to: 1, duration: 0.25); most = max(most, enter.value) }
        check("dock: it is in place in about 0.3 s", enter.value > 0.99 && most <= 1.0001)
    }

    private static func rowChecks(_ check: (String, Bool) -> Void) {
        let token = NSObject(), other = NSObject()
        let id = ObjectIdentifier(token), id2 = ObjectIdentifier(other)
        func row(_ phase: AgentPhase, activity: String? = nil, isOpen: Bool = false, isNew: Bool = false) -> DockChat {
            DockChat(id: id, title: "Supply", phase: phase, activity: activity, isOpen: isOpen, isNew: isNew)
        }
        check("dock rows: nothing to say, no status",
              row(.idle).status == nil && row(.done).status == nil && row(.working).status == nil && row(.working, activity: "").status == nil)
        check("dock rows: a working chat says what it does", row(.working, activity: "Searching the web").status == "Searching the web"
              && row(.working, activity: "Searching the web").state == .searching && row(.working).state == .thinking)
        check("dock rows: a new answer and a failure say so",
              row(.done, isNew: true).status == "New answer" && row(.failed).status == "Something went wrong" && row(.failed).state == .failed)
        check("dock rows: an open chat's answer is not new", !row(.done, isOpen: true, isNew: true).isNew)

        check("dock: the chat you opened last is on top", AgentDock.newestFirst(["first", "second", "third"]) == ["third", "second", "first"])

        var news = NewAnswers()
        news.update([(id, .working, false), (id2, .working, true)])
        check("new answer: none while they work", news.ids.isEmpty)
        news.update([(id, .done, false), (id2, .done, true)])
        check("new answer: only for the chat that was put away when it finished", news.ids == [id])
        news.update([(id, .done, false), (id2, .done, false)])
        check("new answer: a chat you read and then put away is not new", news.ids == [id])
        news.update([(id, .done, true), (id2, .done, false)])
        news.update([(id, .done, false), (id2, .done, false)])
        check("new answer: opening the chat reads it", news.ids.isEmpty)
        news.update([(id, .working, false), (id2, .done, false)])
        news.update([(id, .done, false), (id2, .done, false)])
        check("new answer: the next answer is new again", news.ids == [id])
        news.update([(id2, .done, false)])
        check("new answer: a closed chat takes it along", news.ids.isEmpty)
        check("handle: none without a live chat, none while the dock shows, yellow for a new answer",
              ChatDock.handle(live: [], dockShows: false) == .hidden && ChatDock.handle(live: [row(.done, isNew: true)], dockShows: true) == .hidden
              && ChatDock.handle(live: [row(.done)], dockShows: false) == .plain
              && ChatDock.handle(live: [row(.idle), row(.done, isNew: true)], dockShows: false) == .newAnswer)

        // The saved chats: the Library's order, without the ones that are live.
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func record(_ title: String, _ minutes: Double, _ turns: [String]) -> ChatRecord {
            ChatRecord(created: start.addingTimeInterval(minutes * 60), updated: start.addingTimeInterval(minutes * 60), title: title, sector: "Math",
                       app: "Safari", quote: "", turns: turns.map { .init(question: $0, answer: "A") })
        }
        let records = [record("live", 9, ["why?"]), record("later, closed", 8, ["how?"]), record("same words, before", 1, ["why?"])]
        let asked: [ChatRecord.Turn] = [.init(question: "why?", answer: "A"), .init(question: "and then?", answer: "A")]
        check("dock: every saved chat, in the Library's order", DockSaved.rows(records, live: []).map(\.title) == records.map(\.title))
        check("dock: a live chat is not listed again as a saved one",
              DockSaved.rows(records, live: [(start.addingTimeInterval(300), asked)]).map(\.title) == ["later, closed", "same words, before"])

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 15))!
        func ago(_ days: Int) -> String { DockSaved.shortDate(cal.date(byAdding: .day, value: -days, to: now)!, now: now, calendar: cal) }
        check("dock dates: a time today, then Yesterday, a weekday, a day, and a month with its year",
              ago(0) == now.formatted(.dateTime.hour().minute()) && ago(1) == "Yesterday" && ago(3).count < 5 && ago(60).contains("25") && ago(400).contains("2025"))
        withExtendedLifetime((token, other)) {}
    }

    private static func placeChecks(_ check: (String, Bool) -> Void) {
        typealias L = DockLayout
        check("dock: its height fits its rows", L.height(live: 2, saved: 0, room: 900) == L.pad + 2 * L.rowHeight + L.footerHeight
              && L.height(live: 2, saved: 3, room: 900) == L.pad + 5 * L.rowHeight + L.dividerHeight + L.footerHeight)
        check("dock: an empty one has one line", L.height(live: 0, saved: 0, room: 900) == L.pad + L.rowHeight + L.footerHeight)
        check("dock: it stops at 60% of the screen, with any number of chats", L.height(live: 40, saved: 5000, room: 900) == 540)
        for (name, screen) in [("laptop", NSRect(x: 0, y: 0, width: 1440, height: 900)), ("second screen", NSRect(x: 1440, y: -200, width: 1920, height: 1080))] {
            let edge = L.Edge(frame: screen, visible: NSRect(x: screen.minX, y: screen.minY, width: screen.width, height: screen.height - 25))
            let panel = L.panel(height: 400, on: edge), zone = L.zone(on: edge), handle = L.handle(on: edge)
            check("dock (\(name)): in the middle of the right edge, 8 pt from it",
                  screen.contains(panel) && screen.maxX - panel.maxX == 8 && panel.midY == screen.midY)
            check("dock (\(name)): the strip that notices the mouse is 6 × 160 on the edge, with the handle in it",
                  zone.size == CGSize(width: 6, height: 160) && zone.maxX == screen.maxX && zone.midY == screen.midY && zone.contains(handle))
            let hover = L.hover(panel: panel, on: edge)
            check("dock (\(name)): the gap to the edge belongs to it", hover.contains(NSPoint(x: screen.maxX - 0.5, y: panel.midY)) && hover.contains(panel))
        }
        let full = NSRect(x: 0, y: 0, width: 1440, height: 900)
        check("dock: beside a macOS Dock on the right, on the edge when that one is hidden",
              L.Edge(frame: full, visible: NSRect(x: 0, y: 0, width: 1370, height: 875)).x == 1370
              && L.Edge(frame: full, visible: NSRect(x: 0, y: 0, width: 1436, height: 875)).x == 1440)
        let panel = NSRect(x: 1196, y: 200, width: L.width, height: 300)
        check("dock: a chat flies to its row's mark", L.markFrame(row: 0, offset: 0, panel: panel).map { $0.midY == 500 - L.pad - 22 && $0.width == L.mark } == true)
        check("dock: …which moves with the list, and is nowhere when scrolled away",
              L.markFrame(row: 1, offset: 44, panel: panel) == L.markFrame(row: 0, offset: 0, panel: panel)
              && L.markFrame(row: 0, offset: 44, panel: panel) == nil && L.markFrame(row: 6, offset: 0, panel: panel) == nil)
    }

    private static func wiringChecks(_ check: (String, Bool) -> Void) {
        let dock = ChatDock(onScreen: false)
        let agents = AgentDock(dock: dock)
        var routed: [(AgentDock.RowAction, ObjectIdentifier)] = []
        agents.debugRouted = { routed.append(($0, $1)) }
        let tokens = (0..<4).map { _ in NSObject() }
        let states: [AgentPhase] = [.idle, .working, .done, .failed]
        dock.sync(zip(tokens, states).map { DockChat(id: ObjectIdentifier($0), title: "\($1)", phase: $1, activity: nil, isOpen: false, isNew: false) })
        check("dock: every chat has its row, and the unit run puts nothing on screen", dock.debugTitles == states.map { "\($0)" } && !dock.debugIsOnScreen)
        let id = ObjectIdentifier(tokens[2])
        dock.debugClickClose(2)
        check("dock rows: the × on a row reaches its chat as a close", routed.count == 1 && routed.first?.0 == .close && routed.first?.1 == id)
        dock.debugClickRow(2)
        check("dock rows: a click on a row reaches its chat to open it", routed.count == 2 && routed.last?.0 == .select && routed.last?.1 == id)
        let fake = FakeRowTarget()
        AgentDock.route(.close, to: fake)
        check("dock rows: the × is closeFromUser (so \"Delete chat when I close it\" applies)", fake.closedFromUser == 1)
        AgentDock.route(.select, to: fake)
        check("dock rows: a click closes nothing", fake.closedFromUser == 1)
        dock.sync([])
        check("dock: a closed chat leaves no row", dock.debugTitles.isEmpty)
        agents.toggleDock()
        check("dock: the shortcut shows it", agents.dockIsVisible && !dock.debugIsOnScreen)
        agents.toggleDock()
        check("dock: …and hides it", !agents.dockIsVisible)
        withExtendedLifetime(tokens) {}
    }
}
