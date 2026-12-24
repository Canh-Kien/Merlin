import AppKit
import SwiftUI

/// Borderless panel that floats above everything and never activates Merlin.
class FloatingPanel: NSPanel {
    init(size: NSSize, canKey: Bool) {
        self.canKey = canKey
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = MerlinUITest.isOn() ? .normal : .statusBar // a UI-test copy: a normal window the computer-use tools list
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    private let canKey: Bool
    override var canBecomeKey: Bool { canKey }
    override var canBecomeMain: Bool { false }

    /// macOS nudges windows that poke above the menu bar back down. Turn that off for windows that are
    /// meant to overhang (the aura around a corner circle), or they slide off-center.
    var keepsBelowMenuBar = true
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        keepsBelowMenuBar ? super.constrainFrameRect(frameRect, to: screen) : frameRect
    }
}

/// The ask box that appears above a fresh selection. It takes the keyboard only when you click in it, so ⌘C and typing
/// still go to the app underneath.
final class AskBox {
    /// The question (empty: just open the chat) and where the chat should open. False: no chat could open, so the box stays.
    var onAsk: ((Selection, String, NSRect) -> Bool)?

    /// For words from an answer of ours: the question goes back to that chat, not to a new one.
    private var onPart: ((String) -> Bool)?
    /// The chat whose words the box is about now.
    private(set) weak var chat: AskPanelController?

    static let size = NSSize(width: 312, height: 40)
    /// The small logo in its place ("When I highlight text" in the settings). A click turns it into the box.
    /// The window is a little larger than the logo, for the small bounce when it comes and the growth under the pointer.
    static let logoSize = NSSize(width: 32, height: 32)
    static let logoInset: CGFloat = 3
    /// How long an untouched box stays.
    static let idleSeconds: TimeInterval = 5

    private lazy var panel: AskBoxPanel = {
        let p = AskBoxPanel(size: Self.size, canKey: true)
        p.appearance = NSAppearance(named: .darkAqua)
        p.onEscape = { [weak self] in self?.hide() }
        return p
    }()
    private(set) var model = AskBoxModel()
    private var selection: Selection?
    private var chatAnchor = NSRect.zero
    /// Where the logo stands, and where the box goes if it can't open there.
    private var spot: HighlightSpot?, usualOrigin = NSPoint.zero
    private var hideTimer: Timer?
    private var showGeneration = 0
    /// Clicks in Merlin's own windows, which the global monitors behind `dismiss` never see.
    private var ownClicks: Any?

    /// `start` and `end`: where the drag began and ended (the same point for a double-click).
    func show(_ selection: Selection, from start: NSPoint, to end: NSPoint, in chat: AskPanelController? = nil, onPart: ((String) -> Bool)? = nil) {
        let screen = NSScreen.screens.first { NSMouseInRect(end, $0.frame, false) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        prepare(selection, at: end, in: visible)
        (self.chat, self.onPart) = (chat, onPart)
        let small = Settings.shared.askStyle == .logo
        // The box stands over the words; the logo by the pointer, where you stopped.
        let place = HighlightSpot(selection.boxes, from: start, to: end, in: visible)
        (spot, usualOrigin) = (place, Self.origin(from: start, to: end, in: visible))
        let origin = small ? Self.logoOrigin(at: end, place, in: visible) : usualOrigin
        panel.contentView = small ? logo() : content()
        panel.setFrame(NSRect(origin: origin, size: small ? Self.logoSize : Self.size), display: true)
        watchOwnClicks()
        panel.alphaValue = 0
        panel.orderFrontRegardless() // never makeKey: the keyboard stays with the app you were reading
        panel.invalidateShadow()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1
        }
        if let view = panel.contentView {
            Motion.reset(view)
            if small { // springs in with a little bounce, as Merlin's button did
                Motion.popIn(view, from: 0.8, response: 0.32, damping: 0.7)
            } else { // without a bounce: it is large
                Motion.popIn(view, from: 0.97, response: 0.25, damping: 1)
            }
        }
        scheduleHide(after: Self.idleSeconds)
    }

    /// Takes the selection and starts an empty box, without putting anything on screen.
    func prepare(_ selection: Selection, at end: NSPoint, in visible: NSRect) {
        hideTimer?.invalidate()
        showGeneration += 1
        stopDictating()
        self.selection = selection
        (chat, onPart) = (nil, nil)
        model = AskBoxModel()
        chatAnchor = Self.anchor(at: end, in: visible)
    }

    var isHolding: Bool { selection != nil }
    var debugPanel: NSPanel { panel }
    var debugWords: String? { selection?.text }

    /// Where the chat opens: below the words. Kept on the words' own screen, because the chat picks its screen from this.
    static func anchor(at end: NSPoint, in visible: NSRect) -> NSRect {
        let side: CGFloat = 30, margin: CGFloat = 4
        return NSRect(x: min(max(end.x + 8, visible.minX + margin), visible.maxX - side - margin),
                      y: min(max(end.y - 38, visible.minY + margin), visible.maxY - side - margin),
                      width: side, height: side)
    }

    /// The logo: just under the pointer, to its right, clear of the line you stopped on. Where that would lie on highlighted
    /// words (a drag upwards), beside them.
    static func logoOrigin(at end: NSPoint, _ place: HighlightSpot, in visible: NSRect) -> NSPoint {
        let away = 8 - logoInset, margin: CGFloat = 4
        let origin = NSPoint(x: min(max(end.x + away, visible.minX + margin), visible.maxX - logoSize.width - margin),
                             y: min(max(end.y - away - logoSize.height, visible.minY + margin), visible.maxY - logoSize.height - margin))
        // A little lower when the line is tall, or the mouse stopped high on it.
        for down in stride(from: CGFloat(0), through: 20, by: 2) where origin.y - down >= visible.minY + margin {
            let lower = NSPoint(x: origin.x, y: origin.y - down)
            if !place.covers(NSRect(origin: lower, size: logoSize).insetBy(dx: logoInset, dy: logoInset)) { return lower }
        }
        return place.logo(logoSize)
    }

    /// Above the highlighted words, a line's room over the higher end of the drag; below them when the screen's top is in
    /// the way.
    static func origin(from start: NSPoint, to end: NSPoint, in visible: NSRect) -> NSPoint {
        let gap: CGFloat = 15, margin: CGFloat = 4
        var y = max(start.y, end.y) + gap
        if y + size.height > visible.maxY - margin { y = min(start.y, end.y) - gap - size.height }
        let x = min(start.x, end.x) - 12
        return NSPoint(x: min(max(x, visible.minX + margin), visible.maxX - size.width - margin),
                       y: max(y, visible.minY + margin))
    }

    /// A click elsewhere always closes it. A scroll or a key only closes a box you have not touched.
    static func closes(on signal: SelectionWatcher.Dismiss, draft: String, hasKeyboard: Bool) -> Bool {
        signal == .click || (draft.isEmpty && !hasKeyboard)
    }

    func dismiss(_ signal: SelectionWatcher.Dismiss) {
        guard isHolding, Self.closes(on: signal, draft: model.draft, hasKeyboard: panel.isKeyWindow || model.dictating) else { return }
        hide()
    }

    func submit() {
        guard let selection else { return }
        // The last words settle first (a moment), and then it goes.
        if model.dictating, MainActor.assumeIsolated({ Dictation.shared.finish(for: model) { [weak self] in self?.submit() } }) { return }
        let question = model.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (onPart.map { $0(question) } ?? onAsk?(selection, question, chatAnchor)) == true else { return }
        putAway()
    }

    func hide() {
        hideTimer?.invalidate()
        guard panel.isVisible, !panel.isKeyWindow else { return putAway() } // a box with the keyboard gives it back at once
        selection = nil
        (chat, onPart) = (nil, nil)
        stopDictating()
        stopWatchingOwnClicks()
        let gen = showGeneration
        if let view = panel.contentView, panel.frame.size == Self.logoSize { Motion.shrinkOut(view, to: 0.6, duration: 0.15) }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            ctx.timingFunction = Motion.easeIn
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, gen == self.showGeneration else { return }
            self.panel.orderOut(nil)
        })
    }

    private func putAway() {
        hideTimer?.invalidate()
        showGeneration += 1
        selection = nil
        (chat, onPart) = (nil, nil)
        stopDictating()
        stopWatchingOwnClicks()
        panel.orderOut(nil)
    }

    /// The microphone goes on, or off again. The words go into the box.
    func dictate() {
        guard isHolding else { return }
        MainActor.assumeIsolated {
            if Dictation.isSecondClick { return }
            if !model.dictating { FilmPlayer.pauseAny() } // a video's voice would end up in your question
            Dictation.shared.toggle(for: model) { [weak self] in Toast.show($0.message, near: self?.panel.frame ?? .zero) }
        }
    }

    private func stopDictating() {
        if model.dictating { MainActor.assumeIsolated { Dictation.shared.cancel(for: model) } }
    }

    private func watchOwnClicks() {
        stopWatchingOwnClicks()
        ownClicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            if let self, event.window !== self.panel { self.dismiss(.click) }
            return event
        }
    }

    private func stopWatchingOwnClicks() {
        if let ownClicks { NSEvent.removeMonitor(ownClicks) }
        ownClicks = nil
    }

    private func scheduleHide(after seconds: TimeInterval) {
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            guard let self else { return }
            if self.panel.isKeyWindow || self.model.dictating || !self.model.draft.isEmpty || NSMouseInRect(NSEvent.mouseLocation, self.panel.frame, false) {
                self.scheduleHide(after: 1) // in use: keep it
            } else {
                self.hide()
            }
        }
    }

    /// The logo was clicked: the box takes its place, with the keyboard. It opens away from the words, or over them as usual.
    private func openUp() {
        guard isHolding else { return }
        model.startsFocused = true
        panel.contentView = content()
        panel.setFrame(NSRect(origin: spot?.box(Self.size, over: panel.frame) ?? usualOrigin, size: Self.size), display: true)
        panel.invalidateShadow()
        panel.makeKey()
        if let view = panel.contentView {
            Motion.reset(view)
            Motion.popIn(view, from: 0.97, response: 0.25, damping: 1)
        }
        scheduleHide(after: Self.idleSeconds)
    }

    private func content() -> NSView {
        let model = model
        return host(AskBoxView(model: model, dictate: { [weak self] in self?.dictate() }, submit: { [weak self] in self?.submit() }), Self.size, radius: Self.size.height / 2)
    }

    private func logo() -> NSView {
        let view = FirstMouseHostingView(rootView: ThemedRoot { AskLogoView { [weak self] in self?.openUp() } })
        view.sizingOptions = []
        view.frame = NSRect(origin: .zero, size: Self.logoSize)
        return view
    }

    private func host(_ view: some View, _ size: NSSize, radius: CGFloat) -> NSView {
        let frame = NSRect(origin: .zero, size: size)
        let backdrop = NSVisualEffectView.popoverBackdrop(radius: radius)
        backdrop.frame = frame
        let host = FirstMouseHostingView(rootView: ThemedRoot { view })
        host.sizingOptions = []
        host.frame = frame
        backdrop.addSubview(host)
        return backdrop
    }
}

final class AskBoxModel: ObservableObject, DictationOwner {
    @Published var draft = ""
    @Published var dictating = false
    /// It opened from the logo, with a click: you want to type.
    var startsFocused = false
}

/// Logo A as a small button.
struct AskLogoView: View {
    static let side = AskBox.logoSize.width - 2 * AskBox.logoInset
    static let corner = side * LogoA.corner / LogoA.grid
    let open: () -> Void
    @State private var over = false

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Self.corner, style: .circular) }

    var body: some View {
        Button(action: open) {
            LogoATile(size: Self.side)
                .overlay(shape.strokeBorder(Theme.cardOutline.color, lineWidth: 1)) // seen on a dark page too
                .contentShape(shape)
        }
        .buttonStyle(PressStyle(scale: 0.94))
        .scaleEffect(over && !Motion.reduceMotion ? 1.06 : 1)
        .animation(Motion.animation(.spring(response: 0.22, dampingFraction: 0.86)), value: over)
        .frame(width: AskBox.logoSize.width, height: AskBox.logoSize.height)
        .onHover { over = $0 }
        .help("Ask about the highlighted text")
        .accessibilityLabel("Ask about the highlighted text")
        .environment(\.colorScheme, .dark)
        .environment(\.onCard, true)
    }
}

/// One line: the field, Dictate and the round send button, in the chat card's colours.
struct AskBoxView: View {
    @ObservedObject var model: AskBoxModel
    let dictate: () -> Void
    let submit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 4) {
            TextField("", text: $model.draft)
                .textFieldStyle(.plain)
                .opacity(model.dictating && !model.draft.isEmpty ? 0 : 1)
                .focused($focused)
                .font(.geist(13))
                .foregroundStyle(Theme.ink.color)
                .onSubmit(submit)
                .accessibilityLabel("Ask about the highlighted text")
                .background(alignment: .leading) { // drawn here: the field's own placeholder comes out as bright as typed text
                    if model.draft.isEmpty {
                        Text(model.dictating ? "Listening…" : "Ask").font(.geist(13)).foregroundStyle(Theme.inkTertiary.color)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .overlay(alignment: .leading) { // while you speak the newest words show; the field itself would show the first ones
                    if model.dictating {
                        Text(model.draft).font(.geist(13)).foregroundStyle(Theme.ink.color).lineLimit(1).truncationMode(.head)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .padding(.trailing, 4)
            DictateControl(model: model, action: dictate)
            Button(action: submit) { SendGlyph(busy: false, canSubmit: !model.draft.isEmpty, size: 28) }
                .buttonStyle(PressStyle(scale: 0.92))
                .help("Ask (empty = open the chat)")
                .accessibilityLabel("Ask")
        }
        .padding(.leading, 16)
        .padding(.trailing, 6) // the same room above, below and beside the button
        .frame(width: AskBox.size.width, height: AskBox.size.height)
        .background(Capsule(style: .circular).fill(Theme.cardFill.color))
        .background(Capsule(style: .circular).fill(Theme.card.color))
        .overlay(Capsule(style: .circular).strokeBorder(Theme.cardOutline.color, lineWidth: 1))
        .environment(\.colorScheme, .dark)
        .environment(\.onCard, true)
        // A click anywhere on the box gives it the keyboard, so the caret must be in the field then, not only after a
        // click on the line of text itself.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            if note.object is AskBoxPanel { DispatchQueue.main.async { focused = true } }
        }
        .onChange(of: model.draft) { if model.dictating { Dictation.shared.boxChanged(model) } } // you typed: it stops
        .onAppear { if model.startsFocused { DispatchQueue.main.async { focused = true } } }
    }
}

/// So the first click both gives the box the keyboard and reaches the field or the button.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Esc closes the box (unless an input method is still composing a word).
private final class AskBoxPanel: FloatingPanel {
    var onEscape: (() -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53,
           (firstResponder as? NSTextView)?.hasMarkedText() != true {
            onEscape?()
            return
        }
        super.sendEvent(event)
    }
}

extension NSPanel {
    /// For tests: a press at `local` (panel coordinates), a six-step drag by `delta` and a release, as real mouse events.
    func debugPlayDrag(from local: NSPoint, by delta: NSSize) {
        let start = NSPoint(x: frame.minX + local.x, y: frame.minY + local.y)
        func send(_ type: NSEvent.EventType, at screen: NSPoint) {
            let location = NSPoint(x: screen.x - frame.minX, y: screen.y - frame.minY)
            guard let e = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: windowNumber, context: nil,
                                             eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            sendEvent(e)
        }
        send(.leftMouseDown, at: start)
        for i in 1...6 {
            let f = CGFloat(i) / 6
            send(.leftMouseDragged, at: NSPoint(x: start.x + delta.width * f, y: start.y + delta.height * f))
        }
        send(.leftMouseUp, at: NSPoint(x: start.x + delta.width, y: start.y + delta.height))
    }
}
