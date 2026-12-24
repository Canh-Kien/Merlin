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

    static let size = NSSize(width: 264, height: 36)
    /// The small logo in its place ("When I highlight text" in the settings). A click turns it into the box.
    /// About as tall as a line of text, so it fits beside one.
    static let logoSize = NSSize(width: 24, height: 24)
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
        // The box stands over the words; the logo right beside the word where you stopped.
        let place = HighlightSpot(selection.boxes, from: start, to: end, in: visible)
        (spot, usualOrigin) = (place, Self.origin(from: start, to: end, in: visible))
        let origin = small ? place.logo(Self.logoSize) : usualOrigin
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
            Motion.popIn(view, from: 0.97, response: 0.25, damping: 1) // small and without overshoot: it shows often
        }
        scheduleHide(after: Self.idleSeconds)
    }

    /// Takes the selection and starts an empty box, without putting anything on screen.
    func prepare(_ selection: Selection, at end: NSPoint, in visible: NSRect) {
        hideTimer?.invalidate()
        showGeneration += 1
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
        guard isHolding, Self.closes(on: signal, draft: model.draft, hasKeyboard: panel.isKeyWindow) else { return }
        hide()
    }

    func submit() {
        guard let selection else { return }
        let question = model.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (onPart.map { $0(question) } ?? onAsk?(selection, question, chatAnchor)) == true else { return }
        putAway()
    }

    func hide() {
        hideTimer?.invalidate()
        guard panel.isVisible, !panel.isKeyWindow else { return putAway() } // a box with the keyboard gives it back at once
        selection = nil
        (chat, onPart) = (nil, nil)
        stopWatchingOwnClicks()
        let gen = showGeneration
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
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
        stopWatchingOwnClicks()
        panel.orderOut(nil)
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
            if self.panel.isKeyWindow || !self.model.draft.isEmpty || NSMouseInRect(NSEvent.mouseLocation, self.panel.frame, false) {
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
        return host(AskBoxView(model: model) { [weak self] in self?.submit() }, Self.size, radius: Self.size.height / 2)
    }

    private func logo() -> NSView { host(AskLogoView { [weak self] in self?.openUp() }, Self.logoSize, radius: AskLogoView.corner) }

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

final class AskBoxModel: ObservableObject {
    @Published var draft = ""
    /// It opened from the logo, with a click: you want to type.
    var startsFocused = false
}

/// Logo A as a small button.
struct AskLogoView: View {
    static let corner = AskBox.logoSize.width * LogoA.corner / LogoA.grid
    let open: () -> Void
    @State private var over = false

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Self.corner, style: .circular) }

    var body: some View {
        Button(action: open) {
            LogoATile(size: AskBox.logoSize.width)
                .overlay(shape.strokeBorder(Theme.cardOutline.color, lineWidth: over ? 2 : 1)) // seen on a dark page too
                .contentShape(shape)
        }
        .buttonStyle(PressStyle(scale: 0.92))
        .onHover { over = $0 }
        .help("Ask about the highlighted text")
        .accessibilityLabel("Ask about the highlighted text")
        .environment(\.colorScheme, .dark)
        .environment(\.onCard, true)
    }
}

/// One line: the field and the round send button, in the chat card's colours.
struct AskBoxView: View {
    @ObservedObject var model: AskBoxModel
    let submit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            TextField("", text: $model.draft)
                .textFieldStyle(.plain)
                .focused($focused)
                .font(.geist(13))
                .foregroundStyle(Theme.ink.color)
                .onSubmit(submit)
                .accessibilityLabel("Ask about the highlighted text")
                .background(alignment: .leading) { // drawn here: the field's own placeholder comes out as bright as typed text
                    if model.draft.isEmpty {
                        Text("Ask").font(.geist(13)).foregroundStyle(Theme.inkTertiary.color)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
            Button(action: submit) { SendGlyph(busy: false, canSubmit: !model.draft.isEmpty) }
                .buttonStyle(PressStyle(scale: 0.92))
                .help("Ask (empty = open the chat)")
                .accessibilityLabel("Ask")
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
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
