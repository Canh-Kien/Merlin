import AppKit

/// A stand-in for a chat, to check what a row's × and star call.
private final class FakeRowTarget: SidebarRowTarget {
    var closedFromUser = 0, stars = 0
    func closeFromUser() { closedFromUser += 1 }
    func toggleStar() { stars += 1 }
}

extension FeatureTests {
    /// The chat sidebar's model: its rows, the wiring from a row to the chat list, the 10-chat limit and its place.
    /// No window is made (`onScreen: false`).
    static func sidebarChecks(_ check: (String, Bool) -> Void) {
        let token = NSObject()
        let id = ObjectIdentifier(token)
        func row(_ phase: AgentPhase, activity: String? = nil, sector: String? = nil, isOpen: Bool = false) -> AgentSidebar.Row {
            AgentDock.row(id: id, title: "Supply shift effects", phase: phase, activity: activity, sector: sector,
                          isOpen: isOpen, starred: false, canStar: true)
        }
        check("sidebar rows: a new chat waits for its question", row(.idle).subtitle == "Waiting for your question")
        check("sidebar rows: a working chat says what it does, or that it works",
              row(.working).subtitle == "Working on it…" && row(.working, activity: "Searching the web").subtitle == "Searching the web")
        check("sidebar rows: done says \"click to read\" only when the chat is put away",
              row(.done).subtitle == "Done · click to read" && row(.done, isOpen: true).subtitle == "Done")
        check("sidebar rows: a failed chat says so", row(.failed).subtitle == "Something went wrong")
        check("sidebar rows: the sector trails the status, except on a done row",
              row(.idle, sector: "Economics").subtitle == "Waiting for your question · Economics"
              && row(.done, sector: "Economics").subtitle == "Done · click to read")

        check("chats: the tenth fits and an eleventh is refused",
              AgentDock.hasRoom(total: 9, openEmpty: 0, limit: 10) && !AgentDock.hasRoom(total: 10, openEmpty: 0, limit: 10))
        check("chats: an open empty chat makes way at the limit", AgentDock.hasRoom(total: 10, openEmpty: 1, limit: 10))

        // The rows' wiring: sidebar → dock → chat.
        let wasOpen = Settings.shared.sidebarOpen
        defer { Settings.shared.sidebarOpen = wasOpen }
        let sidebar = AgentSidebar(open: true, onScreen: false)
        let dock = AgentDock(sidebar: sidebar)
        var routed: [(AgentDock.RowAction, ObjectIdentifier)] = []
        dock.debugRouted = { routed.append(($0, $1)) }
        sidebar.sync([row(.done)])
        check("sidebar: a chat has its row, and the unit run puts nothing on screen", sidebar.debugTitles == ["Supply shift effects"] && !sidebar.debugIsVisible)
        sidebar.debugClickDelete(0)
        check("sidebar rows: the × on a row reaches the dock as a delete for that chat",
              routed.count == 1 && routed.first?.0 == .delete && routed.first?.1 == id)
        sidebar.debugClickStar(0)
        check("sidebar rows: the star reaches the dock as a star", routed.count == 2 && routed.last?.0 == .star)
        sidebar.debugClickRow(0)
        check("sidebar rows: a row click reaches the dock to open that chat", routed.count == 3 && routed.last?.0 == .select && routed.last?.1 == id)
        let fake = FakeRowTarget()
        AgentDock.route(.delete, to: fake)
        check("sidebar rows: the dock's delete is closeFromUser (so \"Delete chat when I close it\" applies)", fake.closedFromUser == 1 && fake.stars == 0)
        AgentDock.route(.star, to: fake)
        check("sidebar rows: the dock's star toggles the star and closes nothing", fake.stars == 1 && fake.closedFromUser == 1)
        // One row per state, open and folded, so every state's circle and dot is built.
        let tokens = (0..<4).map { _ in NSObject() }
        let states: [AgentPhase] = [.idle, .working, .done, .failed]
        sidebar.sync(zip(tokens, states).map { t, phase in
            AgentDock.row(id: ObjectIdentifier(t), title: "\(phase)", phase: phase, activity: nil, sector: nil, isOpen: false, starred: false, canStar: true)
        })
        check("sidebar: working, done and error chats each have a row", sidebar.debugTitles == states.map { "\($0)" })
        sidebar.sync([])
        check("sidebar: a closed chat leaves no row", sidebar.debugTitles.isEmpty)
        withExtendedLifetime(tokens) {}
        dock.toggleSidebar()
        check("sidebar: fold is remembered", !sidebar.isOpen && !Settings.shared.sidebarOpen && !dock.sidebarIsOpen)
        dock.toggleSidebar()
        check("sidebar: unfold is remembered", sidebar.isOpen && Settings.shared.sidebarOpen)
        withExtendedLifetime(token) {}

        // Its place: the top-right corner of the screen, open or folded.
        for (name, screen) in [("laptop", NSRect(x: 0, y: 0, width: 1440, height: 875)), ("second screen", NSRect(x: 1440, y: 0, width: 1920, height: 1055))] {
            let open = AgentSidebar.frame(size: NSSize(width: AgentSidebar.width, height: 588), screen: screen)
            let folded = AgentSidebar.frame(size: NSSize(width: AgentSidebar.stripWidth, height: 226), screen: screen)
            check("sidebar (\(name)): ten rows fit at the top-right corner",
                  screen.contains(open) && screen.maxX - open.maxX == AgentSidebar.margin && screen.maxY - open.maxY == AgentSidebar.margin)
            check("sidebar (\(name)): folding keeps the top-right corner", folded.maxX == open.maxX && folded.maxY == open.maxY)
        }
    }
}
