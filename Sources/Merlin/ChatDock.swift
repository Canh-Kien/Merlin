import AppKit
import SwiftUI

// The chat dock: a slim strip that grows out of the right screen edge. At rest only a thin handle shows. The mouse rests there
// for a moment and the strip slides in: a box with one word for each chat, first the ones that are open or put away, then the
// saved ones. Beside it is the logo, which opens the Library. `AgentDock` owns the chats.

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

/// Sizes and places, in screen points (y up), unless a comment says otherwise.
enum DockLayout {
    static let width: CGFloat = 66
    /// How much further the strip reaches at the screen edge than at its left side, at the top and at the bottom.
    static let slope: CGFloat = 26
    /// The dark rim to the left of the boxes, and (measured upright) above the first and below the last one.
    static let rim: CGFloat = 4
    static let endRim: CGFloat = 7
    static let boxHeight: CGFloat = 42.5
    static let boxGap: CGFloat = 4
    static let corner: CGFloat = 3
    /// The strip with no chats: only a small piece of the edge, for the logo to belong to.
    static let bare = CGSize(width: 10, height: 64)
    static let logo: CGFloat = 40
    static let logoGap: CGFloat = 15
    /// The place in a box a chat shrinks into and grows out of.
    static let mark: CGFloat = 22
    /// The card with the full title.
    static let cardGap: CGFloat = 11
    static let cardText: CGFloat = 230
    static let cardPad = CGSize(width: 15, height: 9)
    static let cardLines = 8 // a chat without a name shows the highlighted words, which can be a whole page
    /// The dock is at most this much of the visible screen; more boxes scroll.
    static let maxShare: CGFloat = 0.6
    static let zone = CGSize(width: 6, height: 160)
    static let handle = CGSize(width: 4, height: 56)

    static var pitch: CGFloat { boxHeight + boxGap }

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

    // The boxes lie in one column, y down from the strip's top. The first and the last one also fill the slopes: they are taller,
    // and the strip's sloped mask cuts them. So the ends stay in place while the boxes scroll under them.

    /// The column's height, with the rims: the strip's height when every box fits.
    static func contentHeight(_ count: Int) -> CGFloat {
        count == 0 ? bare.height : 2 * (endRim + slope) + CGFloat(count) * pitch - boxGap
    }

    static func height(_ count: Int, room: CGFloat) -> CGFloat {
        let most = (room * maxShare).rounded(.down)
        guard contentHeight(count) > most else { return contentHeight(count) }
        let whole = ((most - 2 * (endRim + slope) + boxGap) / pitch).rounded(.down)
        return contentHeight(max(Int(whole), 1)) // whole boxes only, so the strip looks finished before you scroll
    }

    /// Top and height of box `index` in the column.
    static func box(_ index: Int, of count: Int) -> (top: CGFloat, height: CGFloat) {
        let first = index == 0, last = index == count - 1
        return (endRim + (first ? 0 : slope) + CGFloat(index) * pitch, boxHeight + (first ? slope : 0) + (last ? slope : 0))
    }

    /// The middle of the straight part of box `index` (where its word is), with the column scrolled by `offset`.
    static func middle(_ index: Int, offset: CGFloat = 0) -> CGFloat {
        endRim + slope + CGFloat(index) * pitch + boxHeight / 2 - offset
    }

    /// The box at a point of the strip (y down from its top left), or nil between boxes, on the rim and outside the slopes.
    static func box(at p: CGPoint, count: Int, offset: CGFloat, height: CGFloat) -> Int? {
        let cut = endRim + slope * (1 - p.x / width)
        guard count > 0, p.x >= rim, p.x <= width + 1, p.y >= cut, p.y <= height - cut else { return nil }
        let y = p.y + offset
        let index = min(max(Int(((y - endRim - slope) / pitch).rounded(.down)), 0), count - 1)
        let b = box(index, of: count)
        return y >= b.top && y <= b.top + b.height ? index : nil
    }

    static func panel(height: CGFloat, on edge: Edge) -> NSRect {
        NSRect(x: edge.x - width, y: edge.midY - height / 2, width: width, height: height)
    }

    /// How much of the strip's window is drawn.
    static func stripWidth(_ count: Int) -> CGFloat { count == 0 ? bare.width : width }

    /// The logo button: beside the strip, at the middle of its height.
    static func logoFrame(stripWidth: CGFloat = width, on edge: Edge) -> NSRect {
        NSRect(x: edge.x - stripWidth - logoGap - logo, y: edge.midY - logo / 2, width: logo, height: logo)
    }

    /// The card for a box whose middle is `y`: to the left of the strip, and to the left of the logo where it would touch it.
    static func card(_ size: CGSize, atY y: CGFloat, panel: NSRect, on edge: Edge) -> NSRect {
        let inside = min(max(y, panel.minY + slope), panel.maxY - slope) // a box that is half scrolled away
        let logo = logoFrame(on: edge)
        var card = NSRect(x: panel.minX - cardGap - size.width, y: (inside - size.height / 2).rounded(), width: size.width, height: size.height)
        if card.minY < logo.maxY + 6, card.maxY > logo.minY - 6 { card.origin.x = logo.minX - cardGap - size.width }
        return card
    }

    static func zone(on edge: Edge) -> NSRect {
        NSRect(x: edge.x - zone.width, y: edge.midY - zone.height / 2, width: zone.width, height: zone.height)
    }

    static func handle(on edge: Edge) -> NSRect {
        NSRect(x: edge.x - handle.width - 1, y: edge.midY - handle.height / 2, width: handle.width, height: handle.height)
    }

    /// Whether the mouse may be here without closing the dock: on the strip or the logo, a little beside them, or between them.
    static func isOver(_ p: NSPoint, panel: NSRect, on edge: Edge) -> Bool {
        let strip = NSRect(x: panel.minX - 8, y: panel.minY - 8, width: edge.x + 1 - panel.minX + 8, height: panel.height + 16)
        let logo = logoFrame(on: edge)
        return strip.contains(p) || NSRect(x: logo.minX - 8, y: logo.minY - 8, width: edge.x - logo.minX + 8, height: logo.height + 16).contains(p)
    }

    /// Where a chat lands in its box, with the column scrolled by `offset`. Nil when the box is scrolled out of sight.
    static func markFrame(row index: Int, offset: CGFloat, panel: NSRect) -> NSRect? {
        let middle = middle(index, offset: offset)
        guard middle >= endRim, middle <= panel.height - endRim else { return nil }
        return NSRect(x: panel.minX + rim + (width - rim - mark) / 2, y: panel.maxY - middle - mark / 2, width: mark, height: mark)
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

/// One box: a live chat or a saved one.
struct DockItem: Identifiable, Equatable {
    enum ID: Hashable { case live(ObjectIdentifier), saved(UUID) }
    enum Sign { case none, working, new, failed }

    let id: ID
    var title: String
    var sign = Sign.none
    /// The card's second line.
    var note: String?
    var isOpen = false
    /// For VoiceOver.
    var spoken: String

    init(_ chat: DockChat) {
        id = .live(chat.id)
        title = chat.title
        isOpen = chat.isOpen
        sign = chat.state == .failed ? .failed : chat.state.isWorking ? .working : chat.isNew ? .new : .none
        note = chat.status ?? (sign == .working ? "Working" : nil)
        spoken = chat.spoken
    }

    init(_ chat: DockSaved) {
        id = .saved(chat.id)
        title = chat.title
        note = DockSaved.shortDate(chat.date)
        spoken = [chat.title, "Saved", note].compactMap { $0 }.joined(separator: ", ")
    }

    var isLive: Bool { if case .live = id { true } else { false } }
}

final class ChatDockModel: ObservableObject {
    /// Newest first, both.
    @Published var live: [DockChat] = []
    @Published var saved: [DockSaved] = []
    /// Goes up each time the dock opens: the boxes start at the top again.
    @Published var openings = 0
    /// The box the mouse is on. (Set only when it changes.)
    @Published var hovered: DockItem.ID?
    /// How far the boxes are scrolled.
    var offset: CGFloat = 0

    var count: Int { live.count + saved.count }
    func item(_ index: Int) -> DockItem? {
        if live.indices.contains(index) { return DockItem(live[index]) }
        return saved.indices.contains(index - live.count) ? DockItem(saved[index - live.count]) : nil
    }

    var onSelect: (ObjectIdentifier) -> Void = { _ in }
    var onClose: (ObjectIdentifier) -> Void = { _ in }
    var onOpenSaved: (UUID) -> Void = { _ in }
    var onLibrary: () -> Void = {}

    func open(_ item: DockItem) {
        switch item.id {
        case .live(let id): onSelect(id)
        case .saved(let id): onOpenSaved(id)
        }
    }

    func close(_ item: DockItem) {
        if case .live(let id) = item.id { onClose(id) }
    }
}

// MARK: - Views

/// The strip's colours, from the drawing. It is dark in light mode too, and solid, so it looks like a part of the screen's edge.
private enum DockColor {
    static let ground = Theme.beingGround.color
    static let box = Color(red: 0.200, green: 0.188, blue: 0.176)
    static let open = Color(red: 0.275, green: 0.259, blue: 0.243)
    static let hover = Color(red: 0.353, green: 0.333, blue: 0.314)
    static let line = Color.white.opacity(0.14)
}

/// The strip's outline, or with `inset` the part of it that the boxes fill. Its right side is the screen edge.
struct DockStripShape: Shape {
    var inset = false

    func path(in r: CGRect) -> Path {
        let slope = min(DockLayout.slope, r.height * 0.25) * min(r.width / DockLayout.width, 1)
        let left = r.minX + (inset ? DockLayout.rim : 0), end = inset ? DockLayout.endRim : 0
        let cut = end + slope * (r.maxX - left) / r.width
        var p = Path()
        p.move(to: CGPoint(x: r.maxX, y: r.minY + end))
        p.addArc(tangent1End: CGPoint(x: left, y: r.minY + cut), tangent2End: CGPoint(x: left, y: r.midY), radius: DockLayout.corner)
        p.addArc(tangent1End: CGPoint(x: left, y: r.maxY - cut), tangent2End: CGPoint(x: r.maxX, y: r.maxY - end), radius: DockLayout.corner)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - end))
        return p // left open, so its outline draws no line on the screen edge
    }
}

struct ChatDockView: View {
    @ObservedObject var model: ChatDockModel
    @State private var position = ScrollPosition(edge: .top)

    var body: some View {
        let count = model.count
        ZStack(alignment: .trailing) {
            DockStripShape().fill(DockColor.ground)
                .overlay(DockStripShape().stroke(DockColor.line, lineWidth: 0.5))
                .frame(width: DockLayout.stripWidth(count))
            if count > 0 { boxes(count).transition(.opacity) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Chats")
        .environment(\.colorScheme, .dark)
    }

    private func boxes(_ count: Int) -> some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: DockLayout.boxGap) {
                ForEach(Array(model.live.enumerated()), id: \.element.id) { i, chat in box(DockItem(chat), i, count) }
                ForEach(Array(model.saved.enumerated()), id: \.element.id) { i, chat in box(DockItem(chat), model.live.count + i, count) }
            }
            .padding(.vertical, DockLayout.endRim)
            .padding(.leading, DockLayout.rim)
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in model.offset = y }
        .onChange(of: model.openings) { position.scrollTo(edge: .top) }
        .clipShape(DockStripShape(inset: true))
        .contentShape(DockStripShape(inset: true))
    }

    private func box(_ item: DockItem, _ index: Int, _ count: Int) -> some View {
        ChatBox(item: item, isFirst: index == 0, isLast: index == count - 1, hover: model.hovered == item.id, openings: model.openings,
                onOpen: { model.open(item) }, onClose: { model.close(item) })
            .transition(.opacity)
    }
}

private struct ChatBox: View {
    let item: DockItem
    let isFirst: Bool
    let isLast: Bool
    let hover: Bool
    let openings: Int
    let onOpen: () -> Void
    let onClose: () -> Void

    var body: some View {
        Button(action: onOpen) {
            Text(DockWord.pick(item.title))
                .font(.geist(12, .medium))
                .foregroundStyle(item.isLive || hover ? Theme.ink.color : Theme.inkSecondary.color) // the saved ones are quieter
                .lineLimit(1).minimumScaleFactor(DockWord.smallest)
                .padding(.horizontal, 4)
                .offset(y: isFirst == isLast ? 0 : isFirst ? -3 : 3) // the middle, by eye, of a box with one slope
                .frame(maxWidth: .infinity).frame(height: DockLayout.boxHeight)
                .overlay(alignment: .topTrailing) {
                    DockDot(sign: item.sign, openings: openings).padding(.trailing, 5).padding(.top, isFirst ? -2 : 6)
                }
                .padding(.top, isFirst ? DockLayout.slope : 0)
                .padding(.bottom, isLast ? DockLayout.slope : 0)
                .background(RoundedRectangle(cornerRadius: DockLayout.corner)
                    .fill(hover ? DockColor.hover : item.isOpen ? DockColor.open : DockColor.box))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .animation(Motion.still ? nil : .easeOut(duration: 0.12), value: hover)
        .contextMenu {
            Button(item.isLive ? (item.isOpen ? "Put away" : "Open") : "Open in Library", action: onOpen)
            if item.isLive { Button("Close chat", action: onClose) }
        }
        .accessibilityLabel(item.spoken)
        .accessibilityActions { if item.isLive { Button("Close chat", action: onClose) } }
    }
}

/// Yellow: a new answer. Red: something went wrong. Dim, and softly pulsing: Claude is at work.
private struct DockDot: View {
    let sign: DockItem.Sign
    let openings: Int

    var body: some View {
        switch sign {
        case .none: EmptyView()
        case .new: Circle().fill(Theme.beingYou.color).frame(width: 7, height: 7)
        case .failed: Circle().fill(Theme.beingFailed.color).frame(width: 7, height: 7)
        case .working: PulsingDot(openings: openings).frame(width: 7, height: 7)
        }
    }
}

/// A layer that pulses by itself, so nothing in the app runs for it. Still under Reduce Motion.
private struct PulsingDot: NSViewRepresentable {
    /// Changes when the dock opens: the pulse starts again if macOS has dropped it.
    let openings: Int
    func makeNSView(context: Context) -> Dot { Dot() }
    func updateNSView(_ view: Dot, context: Context) { view.pulse() }

    final class Dot: NSView {
        private let dot = CALayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            dot.backgroundColor = Theme.ink.dark.cgColor
            dot.opacity = 0.55
            layer?.addSublayer(dot)
        }
        required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func layout() {
            super.layout()
            dot.frame = bounds
            dot.cornerRadius = bounds.width / 2
        }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); pulse() }

        func pulse() {
            guard !Motion.still, !Motion.reduceMotion else { return dot.removeAllAnimations() }
            guard window != nil, dot.animation(forKey: "pulse") == nil else { return }
            let a = CABasicAnimation(keyPath: "opacity")
            (a.fromValue, a.toValue) = (0.7, 0.25)
            a.duration = 1.1
            a.autoreverses = true
            a.repeatCount = .infinity
            a.isRemovedOnCompletion = false
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            dot.add(a, forKey: "pulse")
        }
    }
}

/// The full title of the box under the mouse.
struct DockCard: View {
    let item: DockItem

    private static let titleFont = NSFont.merlin(13, .medium), noteFont = NSFont.merlin(12)
    private static func lineHeight(_ font: NSFont) -> CGFloat { ceil(font.ascender - font.descender + font.leading) }

    /// Measured here, because its window needs a size before the card is drawn.
    static func size(_ item: DockItem) -> CGSize {
        func measure(_ text: String, _ font: NSFont) -> CGSize {
            (String(text.prefix(400)) as NSString).boundingRect(with: CGSize(width: DockLayout.cardText, height: 1000),
                                       options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font]).size
        }
        let title = measure(item.title, titleFont), note = item.note.map { measure($0, noteFont) }
        let width = max(title.width, min(note?.width ?? 0, DockLayout.cardText))
        let height = min(title.height, lineHeight(titleFont) * CGFloat(DockLayout.cardLines)) + (note == nil ? 0 : 2 + lineHeight(noteFont))
        return CGSize(width: ceil(width) + 2 + DockLayout.cardPad.width * 2, height: ceil(height) + DockLayout.cardPad.height * 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.title).font(.geist(13, .medium)).foregroundStyle(Theme.ink.color).lineLimit(DockLayout.cardLines)
            if let note = item.note {
                Text(note).font(.geist(12)).lineLimit(1)
                    .foregroundStyle(item.sign == .new ? Theme.beingYou.color : item.sign == .failed ? Theme.beingFailed.color : Theme.inkSecondary.color)
            }
        }
        .padding(.horizontal, DockLayout.cardPad.width)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DockColor.ground))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.24), lineWidth: 0.5))
        .environment(\.colorScheme, .dark)
    }
}

/// The logo beside the strip. A click opens the Library.
struct DockLogoButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            LogoATile(size: DockLayout.logo)
                .overlay(RoundedRectangle(cornerRadius: DockLayout.logo * 0.225, style: .continuous)
                    .strokeBorder(Color.white.opacity(hovering ? 0.4 : 0.14), lineWidth: hovering ? 1 : 0.5))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.94))
        .dockHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .accessibilityLabel("Open the Library")
        .environment(\.colorScheme, .dark)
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

/// The dock's windows (the strip, the logo, the title card, and the handle at rest) and its timing. No window, timer or observer exists until `start` or the first `toggle`.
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
    private var menuIsOpen = false

    init(onScreen: Bool = !CommandLine.arguments.contains("--unittest")) {
        self.onScreen = onScreen
    }

    /// A click on the logo: the strip fades away where it is, and the Library opens.
    func openLibrary() {
        fadesInPlace = true
        apply(reveal.hide())
        model.onLibrary()
    }

    /// Puts the strip on the screen edge, and follows changes of the screens and of the Library.
    func start() {
        guard onScreen, observers.isEmpty else { return }
        place()
        observers = [
            // The mouse may leave the strip for a box's menu.
            NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
                self?.menuIsOpen = true
            },
            NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
                self?.menuIsOpen = false
            },
            NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                self?.place()
            },
            NotificationCenter.default.addObserver(forName: Library.changed, object: nil, queue: .main) { [weak self] _ in
                self?.refresh()
            },
        ]
        // Built now, unseen, so the first opening does not wait for it.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            for window in [panel, logo, card] { window.contentView?.layoutSubtreeIfNeeded() }
        }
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
        if reveal.visible { hover(nil); height.value = targetHeight; seenHeight = targetHeight; applyMotion() }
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
            fadesInPlace = false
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
        let over = menuIsOpen || DockLayout.isOver(p, panel: DockLayout.panel(height: max(seenHeight, targetHeight), on: edge), on: edge)
        // (A point on the last pixel of the screen counts as in the zone.)
        let inZone = !hiddenForCapture && DockLayout.zone(on: edge).insetBy(dx: -0.5, dy: 0).contains(p)
        apply(reveal.update(inZone: inZone, overDock: over, y: p.y, blocked: NSEvent.pressedMouseButtons != 0 || Snipper.isActive,
                            now: ProcessInfo.processInfo.systemUptime))
        // (In the small gap between two boxes the upper one stays lit, so the card does not blink on the way.)
        if !menuIsOpen { hover(box(at: p) ?? box(at: NSPoint(x: p.x, y: p.y + DockLayout.boxGap))) }
        if !reveal.isWatching {
            poll?.invalidate()
            poll = nil
        }
    }

    /// The box under a point of the screen. None while the strip is still on its way.
    private func box(at p: NSPoint) -> Int? {
        guard reveal.visible, slide.value > 0.9 else { return nil }
        let panel = DockLayout.panel(height: targetHeight, on: edge)
        return DockLayout.box(at: CGPoint(x: p.x - panel.minX, y: panel.maxY - p.y), count: model.count, offset: model.offset, height: panel.height)
    }

    /// Lights the box and shows its card. (Asked 30 times a second, so it does nothing when nothing has changed.)
    private func hover(_ index: Int?) {
        let item = index.flatMap(model.item)
        if model.hovered != item?.id { model.hovered = item?.id }
        guard let index, let item else {
            guard cardItem != nil else { return }
            cardItem = nil
            return fadeCard(to: 0)
        }
        let panel = DockLayout.panel(height: targetHeight, on: edge)
        let place = DockLayout.card(DockCard.size(item), atY: panel.maxY - DockLayout.middle(index, offset: model.offset), panel: panel, on: edge)
        if item != cardItem || card.frame != place {
            cardHost.rootView = DockCard(item: item)
            card.setFrame(place, display: true)
            card.orderFrontRegardless()
            if cardItem == nil { fadeCard(to: 1) }
            cardItem = item
        }
    }

    private func fadeCard(to alpha: CGFloat) {
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; card.animator().alphaValue = alpha }
    }

    private func apply(_ change: DockReveal.Change) {
        guard onScreen, change != .none else { return }
        if change == .hide { hover(nil) }
        if change == .show {
            fadesInPlace = false
            start()
            model.saved = savedChats()
            seenHeight = targetHeight
            if !panel.isVisible {
                height = DockSpring(value: targetHeight)
                (slide, fade) = (DockSpring(value: 0), DockSpring(value: 0))
                model.openings += 1
                applyMotion()
                panel.orderFrontRegardless() // in front of the handle's window, which takes the mouse on the last points of the edge
                logo.orderFrontRegardless()
            }
        }
        syncStrip()
        move()
    }

    // MARK: Motion

    /// 0: behind the edge, 1: in place.
    private var slide = DockSpring(value: 0)
    /// 0: clear, 1: solid. It goes with the slide, except after a click on the logo: then the strip fades where it is.
    private var fade = DockSpring(value: 0)
    private var fadesInPlace = false
    private var height = DockSpring(value: 0)
    private var motion: Timer?
    private var lastStep: TimeInterval = 0
    /// The tallest the dock has been since it opened. Closing a chat makes it shorter; the mouse stays "in" it.
    private var seenHeight: CGFloat = 0

    /// The springs' lengths. The strip is in place after about 0.2 s, and gone a little sooner.
    static let enter: TimeInterval = 0.2, exit: TimeInterval = 0.17

    private var targetHeight: CGFloat { DockLayout.height(model.count, room: edge.room) }

    private func move() {
        guard panel.isVisible else { return }
        if Motion.still {
            (slide, fade) = (DockSpring(value: reveal.visible ? 1 : 0), DockSpring(value: reveal.visible ? 1 : 0))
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
        let target: CGFloat = reveal.visible ? 1 : 0, place: CGFloat = fadesInPlace ? 1 : target
        let duration = reveal.visible ? Self.enter : Self.exit
        slide.step(dt, to: place, duration: duration)
        fade.step(dt, to: target, duration: duration)
        height.step(dt, to: targetHeight, duration: 0.25)
        if slide.isSettled(at: place, within: 0.004), fade.isSettled(at: target, within: 0.004), height.isSettled(at: targetHeight, within: 0.3) {
            (slide, fade) = (DockSpring(value: place), DockSpring(value: target))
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
        for window in [panel, logo, card] { window.orderOut(nil) }
        cardItem = nil
        card.alphaValue = 0
        (slide, fade) = (DockSpring(value: 0), DockSpring(value: 0))
        if model.hovered != nil { model.hovered = nil }
        model.saved = [] // read again when it opens
    }

    private func applyMotion() {
        let away = Motion.reduceMotion ? 0 : ((1 - min(max(slide.value, 0), 1)) * DockLayout.width).rounded()
        // The strip slides inside its window, which ends at the screen edge: nothing shows on a second screen beside it.
        panel.setFrame(DockLayout.panel(height: height.value, on: edge), display: true)
        stripHost.setFrameOrigin(NSPoint(x: away, y: 0))
        logo.setFrame(DockLayout.logoFrame(stripWidth: DockLayout.stripWidth(model.count), on: edge).offsetBy(dx: away, dy: 0), display: true)
        let shown = min(max(fade.value, 0), 1)
        panel.alphaValue = shown
        logo.alphaValue = shown
    }

    // MARK: Windows

    private lazy var stripHost: DockHostingView<ThemedRoot<ChatDockView>> = {
        let model = model
        return DockHostingView(rootView: ThemedRoot { ChatDockView(model: model) })
    }()

    /// The strip with the boxes. (The logo and the card have windows of their own, so the screen between them stays free to click.)
    private lazy var panel: FloatingPanel = Self.window(DockLayout.width, 100, stripHost)

    private lazy var logo: FloatingPanel = Self.window(DockLayout.logo, DockLayout.logo,
                                                       DockHostingView(rootView: DockLogoButton { [weak self] in self?.openLibrary() }))

    private lazy var cardHost = DockHostingView(rootView: DockCard(item: DockItem(DockSaved(id: UUID(), title: "", date: Date()))))
    private lazy var card: FloatingPanel = {
        let p = Self.window(100, 50, cardHost)
        p.ignoresMouseEvents = true
        p.alphaValue = 0
        cardHost.setAccessibilityHidden(true) // the box says it all
        return p
    }()
    /// What the card shows; nil while it is away.
    private var cardItem: DockItem?

    private static func window<V: View>(_ width: CGFloat, _ height: CGFloat, _ host: DockHostingView<V>) -> FloatingPanel {
        let p = FloatingPanel(size: NSSize(width: width, height: height), canKey: false)
        p.appearance = NSAppearance(named: .darkAqua) // the dock is dark in light mode too
        p.hasShadow = false
        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        host.sizingOptions = []
        host.frame = content.bounds
        host.autoresizingMask = [.width, .height]
        content.addSubview(host)
        p.contentView = content
        return p
    }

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

    /// What a chat shrinks into and grows out of: its box while the dock shows it, else the handle's place on the edge.
    func landing(for id: ObjectIdentifier) -> NSRect {
        let panel = DockLayout.panel(height: targetHeight, on: edge)
        if reveal.visible, let index = model.live.firstIndex(where: { $0.id == id }),
           let mark = DockLayout.markFrame(row: index, offset: model.offset, panel: panel) {
            return mark
        }
        return DockLayout.handle(on: edge)
    }

    /// The place chats open to the left of: the logo and the dock at its tallest, so a chat opens at the same spot with one chat
    /// or many.
    var openingFrame: NSRect {
        let tallest = DockLayout.panel(height: (edge.room * DockLayout.maxShare).rounded(.down), on: edge)
        return tallest.union(DockLayout.logoFrame(on: edge))
    }

    // MARK: Debug hooks (the unit run and --sidebartest)

    var debugPanelFrame: NSRect { onScreen ? panel.frame : .zero }
    var debugIsOnScreen: Bool { onScreen && panel.isVisible }
    var debugTitles: [String] { model.live.map(\.title) }
    func debugClickRow(_ index: Int) { if model.live.indices.contains(index) { model.onSelect(model.live[index].id) } }
    func debugClickClose(_ index: Int) { if model.live.indices.contains(index) { model.onClose(model.live[index].id) } }
}
