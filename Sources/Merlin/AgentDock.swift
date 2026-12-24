import AppKit

/// What the × on a dock row does to its chat. `AskPanelController` is the real one; the tests use a stand-in, so the × is
/// checked to reach `closeFromUser` (which honours "Delete chat when I close it"), never a plain `close`.
protocol DockRowTarget: AnyObject {
    func closeFromUser()
}

extension AskPanelController: DockRowTarget {}

/// Tracks every live chat: which ones are open, and the dock on the screen edge where they rest (`ChatDock`).
///
/// Chats stay where you put them. Any number can be open at once (each is its own window), clicking elsewhere doesn't tuck
/// them away, and nothing closes a chat but you: the × closes it, the minimize button (or Esc) puts it away in the dock.
/// (With "Chats stay open" off in the menu, it works the old
/// way: one chat at a time, put away when you click off it.)
final class AgentDock {
    private final class Entry {
        let agent: AskPanelController
        let opened = Date()
        init(_ agent: AskPanelController) { self.agent = agent }
        var id: ObjectIdentifier { ObjectIdentifier(agent) }
    }

    private var entries: [Entry] = []
    /// The chats on screen, least recently used first; the last one is the one you used most recently.
    private var openIDs: [ObjectIdentifier] = []
    private let dock: ChatDock
    private var newAnswers = NewAnswers()
    /// Chats hidden while a snip is being taken.
    private var hiddenForSnip: [AskPanelController] = []

    private var stayOpen: Bool { Settings.shared.chatsStayOpen }
    private var openAgents: [AskPanelController] { openIDs.compactMap { id in entries.first { $0.id == id }?.agent } }
    /// The chat you used last.
    private var front: AskPanelController? { openAgents.last }

    var count: Int { entries.count }
    /// `dock`: tests pass one that never makes a window.
    init(dock: ChatDock = ChatDock()) {
        self.dock = dock
        dock.model.onSelect = { [weak self] id in self?.debugRouted?(.select, id); self?.select(id) }
        dock.model.onClose = { [weak self] id in self?.route(.close, id) }
        dock.model.onOpenSaved = { id in LibraryWindow.shared.show(item: ItemRef(kind: .chat, id: id)) }
        dock.model.onLibrary = { LibraryWindow.shared.show() }
        dock.savedChats = { [weak self] in self?.savedChats() ?? [] }
    }

    /// The app: the dock waits on the screen edge from now on, also with no chats.
    func start() { dock.start() }

    enum RowAction { case close, select }

    /// For the unit run: sees every click and × that reaches this from the dock.
    var debugRouted: ((RowAction, ObjectIdentifier) -> Void)?

    private func route(_ action: RowAction, _ id: ObjectIdentifier) {
        debugRouted?(action, id)
        guard let agent = entries.first(where: { $0.id == id })?.agent else { return }
        Self.route(action, to: agent)
    }

    /// The row's × is `closeFromUser`: with "Delete chat when I close it" on, the chat goes to the Bin.
    static func route(_ action: RowAction, to target: DockRowTarget) {
        switch action {
        case .close: target.closeFromUser()
        case .select: break // opening is this class's own job
        }
    }

    private func markOpen(_ agent: AskPanelController) {
        let id = ObjectIdentifier(agent)
        openIDs.removeAll { $0 == id }
        openIDs.append(id)
    }

    private func markClosed(_ agent: AskPanelController) {
        let id = ObjectIdentifier(agent)
        openIDs.removeAll { $0 == id }
    }

    /// Clears the way for a snip so the picture is of your screen, not of Merlin: open chats hide for a moment (and come
    /// back in `finishSnip`). With chats set to the old way, the open one is put away.
    func prepareForSnip() {
        dock.setHiddenForCapture(true)
        if stayOpen {
            hiddenForSnip = openAgents
            hiddenForSnip.forEach { $0.setHiddenForCapture(true) }
        } else {
            front?.dismissGesture()
        }
    }

    /// The snip is over (taken or cancelled): the chats that hid for it come back.
    func finishSnip() {
        dock.setHiddenForCapture(false)
        hiddenForSnip.forEach { $0.setHiddenForCapture(false) }
        hiddenForSnip = []
    }

    /// Opens a chat for a Tab+\ snip.
    func openSnip(jpeg: Data, mouse: NSPoint, app: NSRunningApplication?) {
        let selection = Selection(text: "", appName: app?.localizedName ?? "your screen",
                                  context: ContextBox(resolved: nil),
                                  pid: app?.processIdentifier ?? 0, mouse: mouse, regionImage: jpeg)
        open(selection, iconFrame: NSRect(x: mouse.x + 6, y: mouse.y - 32, width: 26, height: 26))
    }

    /// Option+Shift+Tab. With the mouse over an open chat: that chat takes the keyboard (or, if you're already typing in
    /// it, is put away). Anywhere else: a new chat opens at the mouse, next to the ones already open.
    func chatShortcut(newChat: () -> Selection?) {
        if stayOpen {
            let mouse = NSEvent.mouseLocation
            if let under = openAgents.last(where: { $0.frame.contains(mouse) }) {
                if under.isFocused { under.dismissGesture() } else { markOpen(under); syncDock(); under.focus() }
                return
            }
        } else if let current = front {
            if current.isFocused { current.dismissGesture() } else { current.focus() }
            return
        }
        guard let selection = newChat() else { return }
        let m = selection.mouse
        open(selection, iconFrame: NSRect(x: m.x + 6, y: m.y - 32, width: 26, height: 26))
    }

    /// Tap Shift twice: a screenshot of the screen goes into the open chat as context for the next question.
    func attachScreenshotToOpenChat() {
        guard let current = openAgents.last(where: \.isFocused) ?? front else {
            Toast.show("Open a chat first, then tap Shift twice to add a screenshot.", near: NSRect(x: NSEvent.mouseLocation.x, y: NSEvent.mouseLocation.y, width: 1, height: 1))
            return
        }
        current.attachScreenshot()
    }

    /// A chat about some saved text that starts by asking `prompt` (the History window's question box).
    func openChat(about text: String, asking prompt: String) {
        let m = NSEvent.mouseLocation
        let selection = Selection(text: text, appName: AppName.shown, context: ContextBox(resolved: nil), pid: 0, mouse: m)
        open(selection, iconFrame: NSRect(x: m.x, y: m.y - 26, width: 26, height: 26)).ask(prompt, display: prompt)
    }

    /// A chat about a screenshot from the dashboard (the picture is sent with the first question).
    func openChat(aboutImage jpeg: Data, appName: String) {
        openSnip(jpeg: jpeg, mouse: NSEvent.mouseLocation, app: nil, appName: appName)
    }

    private func openSnip(jpeg: Data, mouse: NSPoint, app: NSRunningApplication?, appName: String) {
        let selection = Selection(text: "", appName: appName, context: ContextBox(resolved: nil),
                                  pid: app?.processIdentifier ?? 0, mouse: mouse, regionImage: jpeg)
        open(selection, iconFrame: NSRect(x: mouse.x + 6, y: mouse.y - 32, width: 26, height: 26))
    }

    @discardableResult
    func open(_ selection: Selection, iconFrame: NSRect) -> AskPanelController {
        openAgents.filter(\.isEmptyChat).forEach { $0.close() } // nothing to keep: it makes way for the new one
        // Old way: only one chat is open at a time; the one on screen is put away.
        if !stayOpen { front?.dismissGesture() }
        let agent = AskPanelController(selection: selection, iconFrame: iconFrame)
        wire(agent, iconFrame: iconFrame)
        agent.cascade = cascadeOffset(for: agent)
        entries.append(Entry(agent))
        markOpen(agent)
        syncDock()
        agent.show()
        return agent
    }

    /// Words in a chat's own answer were highlighted; that chat goes away; is a box about its words open?
    var onHighlight: ((_ chat: AskPanelController, _ part: String, _ start: NSPoint, _ end: NSPoint) -> Void)?
    var onPutAway: ((AskPanelController) -> Void)?
    var isAskedAbout: ((AskPanelController) -> Bool)?

    private func wire(_ agent: AskPanelController, iconFrame: NSRect) {
        agent.onMinimizeRequest = { [weak self, weak agent] in
            if let agent { self?.minimize(agent) }
        }
        agent.onUpdate = { [weak self] in self?.syncDock() }
        agent.onHighlight = { [weak self, weak agent] part, start, end in
            if let agent { self?.onHighlight?(agent, part, start, end) }
        }
        agent.onPutAway = { [weak self, weak agent] in
            if let agent { self?.onPutAway?(agent) }
        }
        agent.isAskedAbout = { [weak self, weak agent] in agent.map { self?.isAskedAbout?($0) == true } ?? false }
        agent.onClosed = { [weak self, weak agent] in
            if let agent { self?.remove(agent) }
        }
        agent.onFocused = { [weak self, weak agent] in
            guard let self, let agent, self.openIDs.contains(ObjectIdentifier(agent)) else { return }
            self.markOpen(agent) // the chat you click or type in becomes the one you "used last"
        }
    }

    /// How far to nudge a chat so it doesn't sit on another open chat's corner: down and to the right, a step at a time (like
    /// windows cascade). Near a screen edge, where that would pile them up, it tries the other diagonals.
    private func cascadeOffset(for agent: AskPanelController) -> NSPoint {
        let others = openAgents.filter { $0 !== agent }
        func taken(_ offset: NSPoint) -> Bool {
            let spot = agent.candidateTopLeft(cascade: offset)
            return others.contains { abs($0.frame.minX - spot.x) < 24 && abs($0.frame.maxY - spot.y) < 24 }
        }
        if !taken(.zero) { return .zero }
        let directions: [(CGFloat, CGFloat)] = [(1, -1), (-1, -1), (1, 1), (-1, 1)]
        for k in 1...10 {
            for (dx, dy) in directions {
                let offset = NSPoint(x: dx * Self.cascadeStep * CGFloat(k), y: dy * Self.cascadeStep * CGFloat(k))
                if !taken(offset) { return offset }
            }
        }
        return .zero
    }
    static let cascadeStep: CGFloat = 32

    // MARK: - The dock

    /// The rows' order: `entries` grows at its end.
    static func newestFirst<T>(_ entries: [T]) -> [T] { entries.reversed() }

    private func syncDock() {
        newAnswers.update(entries.map { ($0.id, $0.agent.phase, openIDs.contains($0.id)) })
        dock.sync(Self.newestFirst(entries).map { entry in
            DockChat(id: entry.id, title: entry.agent.title, phase: entry.agent.phase, activity: entry.agent.activity,
                     isOpen: openIDs.contains(entry.id), isNew: newAnswers.ids.contains(entry.id))
        })
    }

    /// The Library's chats, newest first, without the ones that are live here.
    private func savedChats() -> [DockSaved] {
        DockSaved.rows(Library.shared.chats, live: entries.map { entry in
            (entry.opened, entry.agent.debugTurns.filter { $0.done && !$0.isError && !$0.answer.isEmpty }
                .map { ChatRecord.Turn(question: $0.question, answer: $0.answer) })
        })
    }

    /// Shows or hides the dock (the menu and Tab + ]).
    func toggleDock() { dock.toggle() }
    var dockIsVisible: Bool { dock.isVisible }

    /// A click on a row: opens that chat, or puts it away if it's already open.
    private func select(_ id: ObjectIdentifier) {
        guard let agent = entries.first(where: { $0.id == id })?.agent else { return }
        if openIDs.contains(id) { minimize(agent) } else { expand(agent) }
    }

    // MARK: - Minimize / expand

    private func minimize(_ agent: AskPanelController) {
        guard entries.contains(where: { $0.agent === agent }) else { return }
        markClosed(agent)
        syncDock()
        // The chat flies into its row's mark, or into the handle on the edge.
        agent.minimize(into: dock.landing(for: ObjectIdentifier(agent))) {}
    }

    private func expand(_ agent: AskPanelController) {
        if !stayOpen, let current = front, current !== agent { current.dismissGesture() }
        guard entries.contains(where: { $0.agent === agent }) else { return }
        let from = dock.landing(for: ObjectIdentifier(agent))
        agent.cascade = cascadeOffset(for: agent)
        markOpen(agent)
        syncDock()
        agent.expand(from: from, beside: dock.openingFrame)
    }

    private func remove(_ agent: AskPanelController) {
        guard let index = entries.firstIndex(where: { $0.agent === agent }) else { return }
        entries.remove(at: index)
        markClosed(agent)
        syncDock()
    }

    // MARK: - Debug hooks for --demo

    var debugAgents: [AskPanelController] { entries.map(\.agent) }
    /// The chats on screen now (not minimized), least recently used first.
    var debugOpenAgents: [AskPanelController] { openAgents }
    func debugMinimize(_ agent: AskPanelController) { minimize(agent) }
    func debugExpand(_ agent: AskPanelController) { expand(agent) }
    var debugDock: ChatDock { dock }
}

/// A short message near the cursor that fades on its own.
enum Toast {
    private static var panel: FloatingPanel?
    private static var field: NSTextField?
    private static var hideWork: DispatchWorkItem?

    static func show(_ text: String, near rect: NSRect, seconds: TimeInterval = 3.5) {
        let (panel, field) = make()
        field.stringValue = text
        let width: CGFloat = 280
        field.preferredMaxLayoutWidth = width - 24
        let height = field.intrinsicContentSize.height + 18
        let vf = (NSScreen.screens.first { NSMouseInRect(NSPoint(x: rect.midX, y: rect.midY), $0.frame, false) }
            ?? NSScreen.main)?.visibleFrame ?? .zero
        let x = min(max(rect.minX - 12, vf.minX + 8), vf.maxX - width - 8)
        let y = max(rect.minY - 6 - height, vf.minY + 8)
        panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        hideWork?.cancel()
        let work = DispatchWorkItem {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.3
                panel.animator().alphaValue = 0
            }, completionHandler: { panel.orderOut(nil) })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private static func make() -> (FloatingPanel, NSTextField) {
        if let panel, let field { return (panel, field) }
        let p = FloatingPanel(size: NSSize(width: 280, height: 50), canKey: false)
        p.ignoresMouseEvents = true
        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.maskImage = Theme.roundedMask(radius: 10)
        let f = NSTextField(wrappingLabelWithString: "")
        f.font = .merlin(12)
        f.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(f)
        NSLayoutConstraint.activate([
            f.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 12),
            f.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -12),
            f.centerYAnchor.constraint(equalTo: effect.centerYAnchor),
        ])
        p.contentView = effect
        panel = p
        field = f
        return (p, f)
    }
}
