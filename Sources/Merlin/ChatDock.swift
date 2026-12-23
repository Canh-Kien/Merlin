import AppKit
import SwiftUI

// The chat dock: a slim card on the right screen edge. At rest only a thin handle shows. The mouse rests there for a moment and
// the card slides in: the chats that are open or put away, then the saved ones, and the Library. `AgentDock` owns the chats.

// MARK: - The rules (pure: no window, no clock)

/// When the dock shows and hides. The caller passes the time and where the mouse is.
struct DockReveal {
    /// The mouse rests in the zone this long before the dock shows.
    static let dwell: TimeInterval = 0.3
    /// The mouse is away this long before the dock hides, so a small slip does not close it.
    static let grace: TimeInterval = 0.35
    /// Moving further than this along the edge is passing by, not resting: the wait starts again.
    static let drift: CGFloat = 24

    enum Change: Equatable { case none, show, hide }

    private(set) var visible = false
    /// Shown by the shortcut or the menu: it stays until the mouse has been in it.
    private(set) var held = false
    private var restingSince: (time: TimeInterval, y: CGFloat)?
    private var awaySince: TimeInterval?
    /// The mouse must leave the zone before it can open the dock again.
    private var mustLeave = false
    private var inZone = false

    /// The mouse still matters: the dock shows, the mouse is in the zone, or it must be seen to leave the zone.
    var isWatching: Bool { visible || inZone || mustLeave }

    /// `blocked`: a mouse button is down or a snip is being taken, so the zone does not open the dock.
    mutating func update(inZone: Bool, overDock: Bool, y: CGFloat = 0, blocked: Bool = false, now: TimeInterval) -> Change {
        self.inZone = inZone
        guard visible else {
            awaySince = nil
            guard inZone else {
                restingSince = nil
                mustLeave = false
                return .none
            }
            if blocked { mustLeave = true } // a drag that ends here is not a wish to see the dock
            guard !mustLeave else {
                restingSince = nil
                return .none
            }
            guard let since = restingSince, abs(y - since.y) <= Self.drift else {
                restingSince = (now, y)
                return .none
            }
            return now - since.time >= Self.dwell ? show(held: false) : .none
        }
        if overDock || inZone {
            held = false
            awaySince = nil
            return .none
        }
        guard !held else { return .none }
        let since = awaySince ?? now
        awaySince = since
        return now - since >= Self.grace ? hide() : .none
    }

    mutating func show(held: Bool) -> Change {
        restingSince = nil
        awaySince = nil
        self.held = held
        guard !visible else { return .none }
        visible = true
        return .show
    }

    /// Hidden while the mouse is in the zone: it stays hidden until the mouse has left.
    mutating func hide() -> Change {
        restingSince = nil
        awaySince = nil
        held = false
        guard visible else { return .none }
        visible = false
        mustLeave = true
        return .hide
    }
}

/// A spring with no bounce that keeps its speed when its target changes, so turning back half-way does not jump.
struct DockSpring: Equatable {
    var value: CGFloat
    var velocity: CGFloat = 0

    /// `duration` as in SwiftUI's `.spring(duration:bounce: 0)`.
    mutating func step(_ dt: TimeInterval, to target: CGFloat, duration: TimeInterval) {
        let w = 2 * .pi / duration, d = value - target
        let c = velocity + w * d, e = exp(-w * dt)
        value = target + (d + c * dt) * e
        velocity = (c - w * (d + c * dt)) * e
    }

    func isSettled(at target: CGFloat, within limit: CGFloat) -> Bool {
        abs(value - target) < limit && abs(velocity) < limit * 20
    }
}

/// Which put-away chats have an answer nobody has opened yet.
struct NewAnswers {
    private(set) var ids: Set<ObjectIdentifier> = []
    private var phases: [ObjectIdentifier: AgentPhase] = [:]

    mutating func update(_ chats: [(id: ObjectIdentifier, phase: AgentPhase, isOpen: Bool)]) {
        for chat in chats {
            let finished = chat.phase == .done && phases[chat.id] != .done
            if chat.isOpen || chat.phase != .done { ids.remove(chat.id) } else if finished { ids.insert(chat.id) }
            phases[chat.id] = chat.phase
        }
        let here = Set(chats.map(\.id))
        ids.formIntersection(here)
        phases = phases.filter { here.contains($0.key) }
    }
}

/// Sizes and places, in screen points (y up).
enum DockLayout {
    static let width: CGFloat = 236
    /// From the card to the screen edge.
    static let gap: CGFloat = 8
    static let pad: CGFloat = 6
    static let rowHeight: CGFloat = 44
    static let dividerHeight: CGFloat = 13
    static let footerHeight: CGFloat = 44
    static let mark: CGFloat = 22
    /// Inside a row, before the mark or the title.
    static let rowInset: CGFloat = 10
    /// The dock is at most this much of the visible screen; more rows scroll.
    static let maxShare: CGFloat = 0.6
    static let zone = CGSize(width: 6, height: 160)
    static let handle = CGSize(width: 4, height: 56)
    /// How far the card slides on its way in.
    static let slide: CGFloat = 36

    /// The edge the dock hangs on: its x, the middle of the screen's height, and the height the dock may use.
    struct Edge: Equatable {
        var x: CGFloat, midY: CGFloat, room: CGFloat

        init(frame: NSRect, visible: NSRect) {
            // With the macOS Dock on the right, the edge is the Dock's side. (A hidden one takes only a few points: ignore it.)
            x = frame.maxX - visible.maxX < 10 ? frame.maxX : visible.maxX
            midY = frame.midY
            room = visible.height
        }
    }

    static func listHeight(live: Int, saved: Int) -> CGFloat {
        let rows = max(live + saved, 1) // "No chats yet" is one line
        return CGFloat(rows) * rowHeight + (live > 0 && saved > 0 ? dividerHeight : 0)
    }

    static func height(live: Int, saved: Int, room: CGFloat) -> CGFloat {
        min(pad + listHeight(live: live, saved: saved) + footerHeight, (room * maxShare).rounded(.down))
    }

    static func panel(height: CGFloat, on edge: Edge) -> NSRect {
        NSRect(x: edge.x - gap - width, y: edge.midY - height / 2, width: width, height: height)
    }

    static func zone(on edge: Edge) -> NSRect {
        NSRect(x: edge.x - zone.width, y: edge.midY - zone.height / 2, width: zone.width, height: zone.height)
    }

    static func handle(on edge: Edge) -> NSRect {
        NSRect(x: edge.x - handle.width - 1, y: edge.midY - handle.height / 2, width: handle.width, height: handle.height)
    }

    /// Where the mouse may be without closing the dock: the card, a small border, and the gap to the edge.
    static func hover(panel: NSRect, on edge: Edge) -> NSRect {
        let r = panel.insetBy(dx: -8, dy: -8)
        return NSRect(x: r.minX, y: r.minY, width: edge.x + 1 - r.minX, height: r.height)
    }

    /// The mark of live row `index` with the list scrolled by `offset`. Nil when the row is scrolled out of sight.
    static func markFrame(row index: Int, offset: CGFloat, panel: NSRect) -> NSRect? {
        let middle = pad + (CGFloat(index) + 0.5) * rowHeight - offset
        guard middle >= pad, middle <= panel.height - footerHeight else { return nil }
        return NSRect(x: panel.minX + pad + rowInset, y: panel.maxY - middle - mark / 2, width: mark, height: mark)
    }
}

// MARK: - Rows

/// A chat that is open or put away.
struct DockChat: Identifiable, Equatable {
    let id: ObjectIdentifier
    var title: String
    var state: BeingsState
    /// Only when it says something: what Claude is doing, a new answer, or a failure.
    var status: String?
    var isOpen: Bool
    /// An answer nobody has opened yet.
    var isNew: Bool

    init(id: ObjectIdentifier, title: String, phase: AgentPhase, activity: String?, isOpen: Bool, isNew: Bool) {
        self.id = id
        self.title = title
        self.isOpen = isOpen
        self.isNew = isNew && phase == .done && !isOpen
        state = BeingsState(working: phase == .working, failed: phase == .failed, activity: activity)
        switch phase {
        case .idle: status = nil
        case .working: status = activity?.isEmpty == false ? activity : nil
        case .done: status = self.isNew ? "New answer" : nil
        case .failed: status = "Something went wrong"
        }
    }

    /// For VoiceOver, which cannot see the mark.
    var spoken: String {
        [title, status ?? (state.isWorking ? "Working" : nil), isOpen ? "Open" : nil].compactMap { $0 }.joined(separator: ", ")
    }
}

/// A chat in the Library.
struct DockSaved: Identifiable, Equatable {
    let id: UUID
    var title: String
    var date: Date

    /// The saved chats that are not already in the dock as a live one. (An answered live chat is saved too: the same turns,
    /// saved after the chat was opened.)
    static func rows(_ records: [ChatRecord], live: [(opened: Date, turns: [ChatRecord.Turn])]) -> [DockSaved] {
        let first = live.map(\.opened).min()?.addingTimeInterval(-1)
        return records.compactMap { record in
            if let first, record.created >= first, !record.turns.isEmpty,
               live.contains(where: { record.created >= $0.opened.addingTimeInterval(-1) && $0.turns.starts(with: record.turns) }) {
                return nil
            }
            return DockSaved(id: record.id, title: record.title, date: record.updated)
        }
    }

    /// "20:21" today, "Yesterday", "Mon" this week, then "12 Oct", and "Oct 2025" for another year.
    static func shortDate(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if days <= 0 { return date.formatted(.dateTime.hour().minute()) }
        if days == 1 { return "Yesterday" }
        if days < 7 { return date.formatted(.dateTime.weekday(.abbreviated)) }
        if calendar.isDate(date, equalTo: now, toGranularity: .year) { return date.formatted(.dateTime.day().month(.abbreviated)) }
        return date.formatted(.dateTime.month(.abbreviated).year())
    }
}

final class ChatDockModel: ObservableObject {
    /// Newest first, both.
    @Published var live: [DockChat] = []
    @Published var saved: [DockSaved] = []
    /// Goes up each time the dock opens: the list starts at the top again.
    @Published var openings = 0
    /// How far the list is scrolled.
    var offset: CGFloat = 0

    var onSelect: (ObjectIdentifier) -> Void = { _ in }
    var onClose: (ObjectIdentifier) -> Void = { _ in }
    var onOpenSaved: (UUID) -> Void = { _ in }
    var onLibrary: () -> Void = {}
}

// MARK: - Views

struct ChatDockView: View {
    @ObservedObject var model: ChatDockModel
    /// For pictures: the row the mouse is on.
    var hovered: ObjectIdentifier?

    @State private var position = ScrollPosition(edge: .top)
    @State private var above = false
    @State private var below = false

    var body: some View {
        VStack(spacing: 0) {
            if model.live.isEmpty && model.saved.isEmpty {
                Text("No chats yet")
                    .font(.geist(13)).foregroundStyle(Theme.inkTertiary.color)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.top, DockLayout.pad)
            } else {
                list
            }
            LibraryButton(action: model.onLibrary)
                .padding(.horizontal, DockLayout.pad)
                .frame(height: DockLayout.footerHeight)
        }
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.card.color))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.cardBorder.color, lineWidth: 1))
        .environment(\.colorScheme, .dark) // the card is dark in light mode too
    }

    private var list: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(model.live) { chat in
                    ChatRow(chat: chat, forcedHover: hovered == chat.id,
                            onSelect: { model.onSelect(chat.id) }, onClose: { model.onClose(chat.id) })
                        .transition(.opacity)
                }
                if !model.live.isEmpty && !model.saved.isEmpty {
                    Rectangle().fill(Theme.hairline.color).frame(height: 1)
                        .padding(.horizontal, DockLayout.rowInset)
                        .frame(height: DockLayout.dividerHeight)
                }
                ForEach(model.saved) { chat in
                    SavedRow(chat: chat) { model.onOpenSaved(chat.id) }
                }
            }
            .padding(.horizontal, DockLayout.pad)
            .padding(.top, DockLayout.pad)
        }
        .scrollIndicators(.never)
        .scrollPosition($position)
        .onScrollGeometryChange(for: [CGFloat].self) { g in
            [g.contentOffset.y, g.contentSize.height - g.containerSize.height - g.contentOffset.y]
        } action: { _, edges in
            model.offset = edges[0]
            above = edges[0] > 1
            below = edges[1] > 1
        }
        .onChange(of: model.openings) { position.scrollTo(edge: .top) }
        // More rows above or below: they fade out there.
        .mask(VStack(spacing: 0) {
            LinearGradient(colors: [.black.opacity(above ? 0 : 1), .black], startPoint: .top, endPoint: .bottom).frame(height: 22)
            Color.black
            LinearGradient(colors: [.black, .black.opacity(below ? 0 : 1)], startPoint: .top, endPoint: .bottom).frame(height: 22)
        })
    }
}

private struct RowFill: View {
    var selected = false
    var hover = false
    var body: some View {
        RoundedRectangle(cornerRadius: Theme.Radius.card - DockLayout.pad, style: .continuous)
            .fill(selected ? Theme.cardSelected.color : hover ? Theme.cardHover.color : .clear)
            .padding(.vertical, 1)
    }
}

private struct ChatRow: View {
    let chat: DockChat
    var forcedHover = false
    let onSelect: () -> Void
    let onClose: () -> Void
    @State private var hovering = false

    private var hover: Bool { hovering || forcedHover }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 10) {
                BeingsMark(state: chat.state, size: DockLayout.mark)
                VStack(alignment: .leading, spacing: 1) {
                    Text(chat.title).font(.geist(13, .medium)).foregroundStyle(Theme.ink.color)
                    if let status = chat.status {
                        Text(status).font(.geist(11)).foregroundStyle(statusColor)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .mask(HStack(spacing: 0) { // the words fade out under the ×, so they do not move on hover
                Color.black
                LinearGradient(colors: [.black, .black.opacity(hover ? 0 : 1)], startPoint: .leading, endPoint: .trailing).frame(width: 20)
                Color.black.opacity(hover ? 0 : 1).frame(width: 18)
            })
            .padding(.horizontal, DockLayout.rowInset)
            .frame(height: DockLayout.rowHeight)
            .background(RowFill(selected: chat.isOpen, hover: hover))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(chat.spoken)
        .accessibilityAction(named: "Close chat", onClose)
        .overlay(alignment: .trailing) { CloseButton(action: onClose).opacity(hover ? 1 : 0).allowsHitTesting(hover) }
        .dockHover { h in withAnimation(Motion.animation(Motion.small)) { hovering = h } }
        .animation(Motion.still ? nil : Motion.animation(Motion.small), value: chat)
    }

    private var statusColor: Color {
        if chat.isNew { return Theme.beingYou.color }
        return chat.state == .failed ? Theme.beingFailed.color : Theme.inkSecondary.color
    }
}

private struct CloseButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                .foregroundStyle(hovering ? Theme.ink.color : Theme.inkSecondary.color)
                .frame(width: 22, height: 22)
                .background(Circle().fill(hovering ? Theme.cardSelected.color : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle(scale: 0.92))
        .padding(.trailing, 8)
        .dockHover { hovering = $0 }
        .accessibilityHidden(true) // the row has "Close chat" as an action
    }
}

private struct SavedRow: View {
    let chat: DockSaved
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(chat.title).font(.geist(13)).foregroundStyle(hovering ? Theme.ink.color : Theme.inkSecondary.color)
                Spacer(minLength: 0)
                Text(DockSaved.shortDate(chat.date)).font(.geist(11)).foregroundStyle(Theme.inkTertiary.color).layoutPriority(1)
            }
            .lineLimit(1)
            .padding(.horizontal, DockLayout.rowInset)
            .frame(height: DockLayout.rowHeight)
            .background(RowFill(hover: hovering))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .dockHover { h in withAnimation(Motion.animation(Motion.small)) { hovering = h } }
    }
}

private struct LibraryButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text("Library")
                .font(.geist(12, .medium))
                .foregroundStyle(hovering ? Theme.ink.color : Theme.inkSecondary.color)
                .frame(maxWidth: .infinity).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(hovering ? Theme.cardSelected.color : Theme.cardFill.color))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .dockHover { h in withAnimation(Motion.animation(Motion.small)) { hovering = h } }
    }
}

/// Hover that also works in a window that never has the keyboard, in an app that is usually not active (SwiftUI's own does not).
private struct DockHoverArea: NSViewRepresentable {
    let onChange: (Bool) -> Void
    func makeNSView(context: Context) -> DockHoverView { DockHoverView() }
    func updateNSView(_ view: DockHoverView, context: Context) { view.onChange = onChange }
}

private final class DockHoverView: NSView {
    var onChange: ((Bool) -> Void)?
    private var inside = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func mouseEntered(with event: NSEvent) { set(true) }
    override func mouseExited(with event: NSEvent) { set(false) }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { set(false) } } // no exit arrives

    private func set(_ on: Bool) {
        guard on != inside else { return }
        inside = on
        onChange?(on)
    }
}

private extension View {
    /// (Left out of the headless pictures.)
    func dockHover(_ action: @escaping (Bool) -> Void) -> some View {
        background { if !Motion.still { DockHoverArea(onChange: action) } }
    }
}

/// The dock never has the keyboard, so the first click must reach the button under it.
private final class DockHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - The edge

/// The strip that notices the mouse, with the handle drawn in it.
final class DockEdgeView: FirstMouseView {
    enum Handle: Equatable { case hidden, plain, newAnswer }

    var onEnter: () -> Void = {}
    var onClick: () -> Void = {}
    private let bar = CALayer()
    private(set) var handle = Handle.hidden

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.01).cgColor // not quite clear, so the mouse is noticed here
        bar.frame = NSRect(x: frame.width - DockLayout.handle.width - 1, y: (frame.height - DockLayout.handle.height) / 2,
                           width: DockLayout.handle.width, height: DockLayout.handle.height)
        bar.cornerRadius = DockLayout.handle.width / 2
        bar.borderWidth = 0.5
        bar.borderColor = NSColor.black.withAlphaComponent(0.22).cgColor // so it also shows on a white page
        bar.opacity = 0
        layer?.addSublayer(bar)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
        setAccessibilityRole(.button)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Its colour and opacity fade (a layer does that by itself).
    func show(_ handle: Handle) {
        self.handle = handle
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.2)
        if Motion.still { CATransaction.setDisableActions(true) }
        bar.opacity = handle == .hidden ? 0 : 1
        if handle != .hidden {
            bar.backgroundColor = (handle == .newAnswer ? Theme.beingYou.dark : Theme.ink.dark.withAlphaComponent(0.28)).cgColor
        }
        CATransaction.commit()
        setAccessibilityElement(handle != .hidden)
        setAccessibilityLabel(handle == .newAnswer ? "Show chats, new answer" : "Show chats")
    }

    override func mouseEntered(with event: NSEvent) { onEnter() }
    override func mouseDown(with event: NSEvent) { onClick() }
    override func accessibilityPerformPress() -> Bool { onClick(); return true }
}

// MARK: - The controller

/// The dock's two windows and its timing. No window, timer or observer exists until `start` or the first `toggle`.
final class ChatDock {
    /// The saved chats, read each time the dock opens (and while it shows).
    var savedChats: () -> [DockSaved] = { [] }

    let model = ChatDockModel()
    /// False in the unit run: the rows are kept and clickable, and no window is ever made.
    private let onScreen: Bool
    private(set) var reveal = DockReveal()
    private var edge = DockLayout.Edge(frame: NSRect(x: 0, y: 0, width: 1440, height: 900), visible: NSRect(x: 0, y: 0, width: 1440, height: 875))
    private var observers: [Any] = []
    private var poll: Timer?
    private var hiddenForCapture = false

    init(onScreen: Bool = !CommandLine.arguments.contains("--unittest")) {
        self.onScreen = onScreen
    }

    /// Puts the strip on the screen edge, and follows changes of the screens and of the Library.
    func start() {
        guard onScreen, observers.isEmpty else { return }
        place()
        observers = [
            NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                self?.place()
            },
            NotificationCenter.default.addObserver(forName: Library.changed, object: nil, queue: .main) { [weak self] _ in
                self?.refresh()
            },
        ]
        // Built now, unseen, so the first opening does not wait for it.
        DispatchQueue.main.async { [weak self] in self?.panel.contentView?.layoutSubtreeIfNeeded() }
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        poll?.invalidate()
        motion?.invalidate()
    }

    /// The built-in laptop display if there is one, otherwise the main display.
    static var dockScreen: NSScreen? {
        NSScreen.screens.first { $0.isBuiltIn } ?? NSScreen.screens.first
    }

    private func place() {
        if let screen = Self.dockScreen { edge = DockLayout.Edge(frame: screen.frame, visible: screen.visibleFrame) }
        strip.setFrame(DockLayout.zone(on: edge), display: true)
        syncStrip()
        if reveal.visible { height.value = targetHeight; seenHeight = targetHeight; applyMotion() }
    }

    // MARK: Rows

    /// The live chats, newest first.
    func sync(_ live: [DockChat]) {
        guard live != model.live else { return }
        withAnimation(reveal.visible && !Motion.still ? Motion.animation(Motion.functional) : nil) { model.live = live }
        guard onScreen else { return }
        start()
        syncStrip()
        refresh()
    }

    private func refresh() {
        guard onScreen, reveal.visible else { return }
        let saved = savedChats()
        if saved != model.saved { model.saved = saved }
        seenHeight = max(seenHeight, targetHeight)
        move()
    }

    // MARK: Showing and hiding

    var isVisible: Bool { reveal.visible }

    /// The shortcut and the menu. Shown this way, it stays until the mouse has been in it and left.
    func toggle() {
        if reveal.visible { apply(reveal.hide()) } else { open(held: true) }
        watch()
    }

    private func open(held: Bool) {
        guard !hiddenForCapture else { return }
        apply(reveal.show(held: held))
        watch()
    }

    /// A snip is being taken: the dock and its handle leave the picture at once, and the handle comes back after.
    func setHiddenForCapture(_ hidden: Bool) {
        guard hidden != hiddenForCapture else { return }
        hiddenForCapture = hidden
        guard onScreen else { return }
        if hidden {
            _ = reveal.hide()
            slide = DockSpring(value: 0)
            settle()
            strip.orderOut(nil)
        } else if !observers.isEmpty {
            syncStrip()
        }
    }

    /// Follows the mouse while the dock shows or the mouse is on the edge. At rest nothing runs.
    private func watch() {
        guard onScreen, poll == nil else { return }
        tick()
        guard reveal.isWatching else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        poll = timer
    }

    private func tick() {
        let p = NSEvent.mouseLocation
        let over = DockLayout.hover(panel: DockLayout.panel(height: max(seenHeight, targetHeight), on: edge), on: edge).contains(p)
        // (A point on the last pixel of the screen counts as in the zone.)
        let inZone = !hiddenForCapture && DockLayout.zone(on: edge).insetBy(dx: -0.5, dy: 0).contains(p)
        apply(reveal.update(inZone: inZone, overDock: over, y: p.y, blocked: NSEvent.pressedMouseButtons != 0 || Snipper.isActive,
                            now: ProcessInfo.processInfo.systemUptime))
        if !reveal.isWatching {
            poll?.invalidate()
            poll = nil
        }
    }

    private func apply(_ change: DockReveal.Change) {
        guard onScreen, change != .none else { return }
        if change == .show {
            start()
            model.saved = savedChats()
            seenHeight = targetHeight
            if !panel.isVisible {
                height = DockSpring(value: targetHeight)
                slide = DockSpring(value: 0)
                model.openings += 1
                applyMotion()
                panel.orderFrontRegardless()
            }
        }
        syncStrip()
        move()
    }

    // MARK: Motion

    /// 0: hidden, 1: in place. One value drives the slide and the fade.
    private var slide = DockSpring(value: 0)
    private var height = DockSpring(value: 0)
    private var motion: Timer?
    private var lastStep: TimeInterval = 0
    /// The tallest the dock has been since it opened. Closing a chat makes it shorter; the mouse stays "in" it.
    private var seenHeight: CGFloat = 0

    private var targetHeight: CGFloat { DockLayout.height(live: model.live.count, saved: model.saved.count, room: edge.room) }

    private func move() {
        guard panel.isVisible else { return }
        if Motion.still {
            slide = DockSpring(value: reveal.visible ? 1 : 0)
            height = DockSpring(value: targetHeight)
            return settle()
        }
        guard motion == nil else { return } // already moving: it goes to the new target from where it is
        lastStep = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in self?.stepMotion() }
        RunLoop.main.add(timer, forMode: .common)
        motion = timer
    }

    private func stepMotion() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(now - lastStep, 0.05)
        lastStep = now
        let target: CGFloat = reveal.visible ? 1 : 0
        slide.step(dt, to: target, duration: reveal.visible ? 0.25 : 0.17)
        height.step(dt, to: targetHeight, duration: 0.25)
        if slide.isSettled(at: target, within: 0.004), height.isSettled(at: targetHeight, within: 0.3) {
            slide = DockSpring(value: target)
            height = DockSpring(value: targetHeight)
            settle()
        } else {
            applyMotion()
        }
    }

    /// The motion is over.
    private func settle() {
        motion?.invalidate()
        motion = nil
        if reveal.visible { return applyMotion() }
        panel.orderOut(nil)
        model.saved = [] // read again when it opens
    }

    private func applyMotion() {
        let shown = min(max(slide.value, 0), 1)
        let away = Motion.reduceMotion ? 0 : (1 - shown) * DockLayout.slide
        panel.setFrame(DockLayout.panel(height: height.value, on: edge).offsetBy(dx: away, dy: 0), display: true)
        panel.alphaValue = shown
    }

    // MARK: Windows

    private lazy var panel: FloatingPanel = {
        let p = FloatingPanel(size: NSSize(width: DockLayout.width, height: 100), canKey: false)
        p.appearance = NSAppearance(named: .darkAqua) // the card is dark in light mode too
        p.hasShadow = false
        let model = model
        let backdrop = NSVisualEffectView.popoverBackdrop(radius: Theme.Radius.card)
        let host = DockHostingView(rootView: ThemedRoot { ChatDockView(model: model) })
        host.sizingOptions = []
        host.frame = backdrop.bounds
        host.autoresizingMask = [.width, .height]
        backdrop.addSubview(host)
        p.contentView = backdrop
        return p
    }()

    private lazy var strip: FloatingPanel = {
        let p = FloatingPanel(size: DockLayout.zone, canKey: false)
        p.hasShadow = false
        p.ignoresMouseEvents = false // set outright: it also counts where the strip is see-through
        let view = DockEdgeView(frame: NSRect(origin: .zero, size: DockLayout.zone))
        view.onEnter = { [weak self] in self?.watch() }
        view.onClick = { [weak self] in self?.open(held: false) }
        p.contentView = view
        return p
    }()

    private func syncStrip() {
        guard !hiddenForCapture else { return }
        (strip.contentView as? DockEdgeView)?.show(Self.handle(live: model.live, dockShows: reveal.visible))
        if !strip.isVisible { strip.orderFrontRegardless() }
    }

    /// The handle: there while a live chat exists, yellow while one has a new answer, and away while the dock itself shows.
    static func handle(live: [DockChat], dockShows: Bool) -> DockEdgeView.Handle {
        if live.isEmpty || dockShows { return .hidden }
        return live.contains(where: \.isNew) ? .newAnswer : .plain
    }

    // MARK: Where chats fly to and open

    /// What a chat shrinks into and grows out of: its row's mark while the dock shows it, else the handle's place on the edge.
    func landing(for id: ObjectIdentifier) -> NSRect {
        let panel = DockLayout.panel(height: targetHeight, on: edge)
        if reveal.visible, let index = model.live.firstIndex(where: { $0.id == id }),
           let mark = DockLayout.markFrame(row: index, offset: model.offset, panel: panel) {
            return mark
        }
        return DockLayout.handle(on: edge)
    }

    /// The place chats open to the left of: the dock at its tallest, so a chat opens at the same spot with one chat or many.
    var openingFrame: NSRect { DockLayout.panel(height: (edge.room * DockLayout.maxShare).rounded(.down), on: edge) }

    // MARK: Debug hooks (the unit run and --sidebartest)

    var debugPanelFrame: NSRect { onScreen ? panel.frame : .zero }
    var debugIsOnScreen: Bool { onScreen && panel.isVisible }
    var debugTitles: [String] { model.live.map(\.title) }
    func debugClickRow(_ index: Int) { if model.live.indices.contains(index) { model.onSelect(model.live[index].id) } }
    func debugClickClose(_ index: Int) { if model.live.indices.contains(index) { model.onClose(model.live[index].id) } }
}
