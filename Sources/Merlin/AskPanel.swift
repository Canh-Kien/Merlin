import AppKit
import SwiftUI

enum AgentPhase {
    case idle      // no question asked yet
    case working   // searching / writing
    case done
    case failed
}

/// A press in the chat's header: a drag of the window, or a click on what is under the pointer? Decided by how far the
/// pointer moves while the button is down. Pure (no AppKit), so the rule can be tested without a window.
struct HeaderPress {
    /// The pointer must move this far before the press becomes a window drag. Less than this and it's a click.
    static let slop: CGFloat = 4
    private(set) var start: NSPoint?
    private(set) var dragging = false

    var isHeld: Bool { start != nil }

    mutating func down(at screen: NSPoint) { start = screen; dragging = false }

    /// The pointer moved with the button down. Returns how far to move the window from where it started, once it's a drag.
    mutating func moved(to screen: NSPoint) -> NSPoint? {
        guard let start else { return nil }
        let dx = screen.x - start.x, dy = screen.y - start.y
        if !dragging, (dx * dx + dy * dy).squareRoot() >= Self.slop { dragging = true }
        return dragging ? NSPoint(x: dx, y: dy) : nil
    }

    /// The button came up. True when the press never became a drag: it was a click, and the control under it must get it.
    mutating func up() -> Bool {
        defer { start = nil; dragging = false }
        return start != nil && !dragging
    }
}

/// The chat window. Pressing on its top edge and moving drags the whole window, and Merlin is told where it ended up.
/// A press there that doesn't move is an ordinary click, passed on to whatever is under it (the Learn switch, a header
/// button). Done here, not in SwiftUI, because SwiftUI keeps the mouse for itself.
final class ChatPanel: FloatingPanel {
    var onMoved: (() -> Void)?
    /// A drag on an edge changed the size (`ended`: the button came up).
    var onResized: ((_ ended: Bool) -> Void)?
    private var press = HeaderPress()
    /// The mouse-down being held back until we know whether it's a drag or a click.
    private var heldDown: NSEvent?
    private var originStart = NSPoint.zero
    /// The click count of the newest header press (2: the second click of a double-click).
    private(set) var headerClickCount = 0
    /// An edge drag under way: which edge, and where the window and the pointer started.
    private var resizing: (zone: PanelResize.Zone, frame: NSRect, pointer: NSPoint)?
    var isResizing: Bool { resizing != nil }
    private var resizeChanged = false

    /// The edge cursors sit in their own view on top of the content (it never takes a click).
    override var contentView: NSView? {
        didSet {
            guard let contentView, edges.superview !== contentView else { return }
            edges.frame = contentView.bounds
            edges.autoresizingMask = [.width, .height]
            contentView.addSubview(edges, positioned: .above, relativeTo: nil)
        }
    }
    private let edges = ResizeEdgesView()

    /// The padding strip along the top and the whole header row. (The header's controls still get their clicks: see `sendEvent`.)
    func startsDrag(at p: NSPoint) -> Bool {
        frame.height - p.y < PanelResize.header
    }

    /// The screen a resize may fill: the visible frame of the screen the chat is on.
    var visibleArea: NSRect {
        (screen ?? NSScreen.screens.first { $0.frame.intersects(frame) } ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown where startsDrag(at: event.locationInWindow):
            press.down(at: convertPoint(toScreen: event.locationInWindow))
            heldDown = event
            headerClickCount = event.clickCount
            originStart = frame.origin
            if !AskPanelController.demoMode, !isKeyWindow { makeKey() } // clicking the chat still gives it the keyboard
        case .leftMouseDown:
            // An edge (the 6 pt band outside the content's padding, so no control is there): a resize. Not passed on.
            guard let zone = PanelResize.zone(at: event.locationInWindow, in: frame.size) else { return super.sendEvent(event) }
            resizing = (zone, frame, convertPoint(toScreen: event.locationInWindow))
            resizeChanged = false
            ResizeEdgesView.cursor(for: zone).set()
            if !AskPanelController.demoMode, !isKeyWindow { makeKey() }
        case .leftMouseDragged where resizing != nil:
            guard let r = resizing else { return }
            let p = convertPoint(toScreen: event.locationInWindow)
            let target = PanelResize.resized(r.frame, zone: r.zone, by: NSPoint(x: p.x - r.pointer.x, y: p.y - r.pointer.y),
                                             within: visibleArea)
            if target != frame {
                setFrame(target, display: true) // live, no animation
                resizeChanged = true
                onResized?(false)
            }
        case .leftMouseUp where resizing != nil:
            resizing = nil
            if resizeChanged { onResized?(true) } // a click on the edge that didn't move it is not a size set by hand
            resizeChanged = false
        case .leftMouseDragged where press.isHeld:
            if let delta = press.moved(to: convertPoint(toScreen: event.locationInWindow)) {
                heldDown = nil // it's a drag now: the control under the press never hears of it
                setFrameOrigin(NSPoint(x: originStart.x + delta.x, y: originStart.y + delta.y))
                onMoved?()
            }
        case .leftMouseUp where press.isHeld:
            let down = heldDown
            heldDown = nil
            if press.up(), let down { // no movement: a normal click for the switch or button under the pointer
                super.sendEvent(down)
                super.sendEvent(event)
            }
        default:
            super.sendEvent(event)
        }
    }
}

/// Shows a resize cursor over the chat's edges. A tracking area that is always active (the chat is a non-activating panel,
/// often not the key window, where cursor rects don't update), setting the cursor on each move. Never takes a click.
final class ResizeEdgesView: NSView {
    private var showing: PanelResize.Zone?

    static func cursor(for zone: PanelResize.Zone) -> NSCursor {
        switch zone {
        case .left: return .frameResize(position: .left, directions: .all)
        case .right: return .frameResize(position: .right, directions: .all)
        case .bottom: return .frameResize(position: .bottom, directions: .all)
        case .bottomLeft: return .frameResize(position: .bottomLeft, directions: .all)
        case .bottomRight: return .frameResize(position: .bottomRight, directions: .all)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) { update(event) }
    override func mouseEntered(with event: NSEvent) { update(event) }
    override func mouseExited(with event: NSEvent) {
        guard showing != nil, !((window as? ChatPanel)?.isResizing ?? false) else { return }
        showing = nil
        NSCursor.arrow.set()
    }

    private func update(_ event: NSEvent) {
        guard let window, !((window as? ChatPanel)?.isResizing ?? false) else { return }
        let zone = PanelResize.zone(at: event.locationInWindow, in: window.frame.size)
        if let zone {
            Self.cursor(for: zone).set()
        } else if showing != nil {
            NSCursor.arrow.set() // leaving the edge: back to the arrow (the content sets its own, e.g. over text)
        }
        showing = zone
    }
}

/// Owns one agent: its popup window, its Claude session, its screenshot and its decay timer.
/// The AgentDock decides where it goes when minimized.
final class AskPanelController {
    enum Anchor {
        case selection(NSRect) // the ? icon's frame (or the snip's end point)
        case dock(NSRect)      // the sidebar's frame; the chat opens to its left
    }

    /// Normal width; the "make bigger" toggle multiplies it (see AskModel.width).
    static let width: CGFloat = 380
    static let cornerRadius: CGFloat = Theme.Radius.card
    /// `--demo` runs without taking keyboard focus from whatever the user is doing.
    static var demoMode = false

    /// Seconds of idleness before the popup starts fading, and when it goes back to the sidebar.
    private static let fadeStart: TimeInterval = 16
    private static let minimizeAfter: TimeInterval = 20
    /// Don't hold the first question back forever waiting on a screenshot.
    private static let screenshotTimeout: TimeInterval = 3

    /// Called once, as soon as closing begins.
    var onClosed: (() -> Void)?
    /// The user (or a click-away) wants this put back in the sidebar.
    var onMinimizeRequest: (() -> Void)?
    /// This chat just took the keyboard (you clicked or typed in it): the dock treats it as the one you're using.
    var onFocused: (() -> Void)?
    /// How far this chat is nudged from where it would open, so chats opened at the same spot don't sit exactly on top
    /// of each other. Ignored once you've dragged the chat somewhere.
    var cascade = NSPoint.zero
    private var focusObserver: Any?
    /// Hidden for a moment so a snip doesn't catch it. It comes straight back after.
    private var hiddenForCapture = false
    private var alphaBeforeCapture: CGFloat = 1
    /// Phase or activity changed (drives the sidebar row).
    var onUpdate: (() -> Void)?

    private(set) var phase: AgentPhase = .idle {
        didSet { if phase != oldValue { onUpdate?() } }
    }
    private(set) var isMinimized = false
    var activity: String? { model.status }
    /// The chat's sector once Claude (or a quick guess on this Mac) has filed it.
    var sector: String? { model.sector }
    var title: String {
        // A name you gave it in History wins.
        if let saved = Library.shared.chat(recordID), saved.titleLocked { return saved.title }
        return model.autoTitle
            ?? model.turns.first?.question
            ?? (!selection.text.isEmpty ? selection.text
                : selection.regionImage != nil ? "Snip from \(selection.appName)" : "Chat from \(selection.appName)")
    }

    private let panel: ChatPanel
    /// The soft shadow around the chat (its own window, which follows this one).
    private let glow: PanelGlow
    private let hosting: NSHostingView<ThemedRoot<AskView>>
    private let model: AskModel
    /// Whatever is answering this chat. It's created at the first question, so a chat that is never asked anything
    /// starts nothing.
    private var session: AnswerSession?
    private let choice: ModelChoice
    private let webSearch: Bool
    /// How this chat is answered (decided at the first question).
    private var plan: Router.Plan?
    /// The prompt behind the newest question (the chat shows a label, e.g. "Summarize: overall meaning").
    private var lastPrompt = ""
    private let selection: Selection
    private let context: String?
    private let screenMode: ScreenContext
    private var anchor: Anchor
    /// Where you dragged the chat to (its top-left corner). Once set, the chat stays there: it opens
    /// there, grows from there, and doesn't fade away by itself.
    private var placedTopLeft: NSPoint?
    /// A size set by hand (or the filled screen). Set: the chat keeps it, through minimize and restore, and stops growing
    /// with its answer (the answer area scrolls). Nil: the auto size.
    private var manualSize: CGSize?
    /// The ⤢ button: fill the screen, and back.
    private var fill = FillToggle()
    /// The running hand resize started on a filled chat (so its end is not saved for new chats).
    private var dragStartedFilled = false
    private var contentHeight: CGFloat = 140
    private var monitors: [Any] = []
    private var tick: Timer?
    private var lastActivity = Date()
    private var sentFirst = false
    private var closed = false

    /// Waiting for SwiftUI's first measurement, so the popup appears at its real size.
    private var awaitingFirstLayout = false
    /// A minimize/expand flight is running; the real window stays hidden meanwhile.
    private var inFlight = false
    private var fading = false

    private var screenshot: Data?
    private var screenshotReady = false
    /// Work that needs the screenshot (the first question to Claude), waiting for it to arrive or time out.
    private var afterScreenshot: (() -> Void)?

    /// No word from the answerer for this long while a question is out: give up instead of waiting forever.
    private static let stallTimeout: TimeInterval = 180
    private var watchdog: Timer?
    private var lastEvent = Date()

    init(selection: Selection, iconFrame: NSRect) {
        let settings = Settings.shared
        let choice = settings.model // the CLI gets `ModelChoice.cliID` (Sonnet: the full id)
        let web = settings.webSearch
        self.choice = choice
        self.webSearch = web
        self.selection = selection
        self.context = selection.context.get(waitingUpTo: 0.4)
        self.anchor = .selection(iconFrame)
        self.screenMode = ScreenCapture.hasPermission ? settings.screenContext : .off

        let askModel = AskModel(selection: selection,
                                footnote: Self.footnote(choice: choice, web: web, screen: screenMode, plan: nil))
        askModel.seesScreen = screenMode != .off
        askModel.learnMode = settings.learnMode
        askModel.onLearnChange = { Settings.shared.learnMode = $0 }
        // A new chat starts at the auto size: its height fits its content. Only a sane width from the last hand resize
        // carries over (test windows never read it: a stale saved size can't move them).
        let center = NSPoint(x: iconFrame.midX, y: iconFrame.midY)
        let screenArea = (NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) } ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        askModel.startWidth = Self.demoMode ? nil
            : ChatStartSize.resolve(saved: settings.chatSize, screen: screenArea)
        manualSize = nil
        askModel.isManualSize = false
        model = askModel
        panel = ChatPanel(size: NSSize(width: askModel.width, height: 140),
                          canKey: !Self.demoMode) // test windows can never take your typing

        panel.appearance = NSAppearance(named: .darkAqua) // the card is dark in light mode too
        let effect = NSVisualEffectView.popoverBackdrop(radius: Self.cornerRadius)
        hosting = NSHostingView(rootView: ThemedRoot { AskView(model: askModel) })
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        effect.addSubview(hosting)
        panel.contentView = effect
        hosting.frame = effect.bounds
        glow = PanelGlow(around: panel, cornerRadius: Self.cornerRadius)
        panel.hasShadow = false // PanelGlow draws the one soft shadow (and a faint accent rim)
        panel.ignoresMouseEvents = Self.demoMode // test windows never take your clicks or typing
        focusObserver = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: panel, queue: .main) { [weak self] _ in
            self?.glow.restack() // with several chats open, the one you click comes to the front with its glow
            self?.onFocused?()
        }
    }

    deinit {
        if let focusObserver { NotificationCenter.default.removeObserver(focusObserver) }
    }

    func show() {
        model.onHeight = { [weak self] h in self?.resize(toContentHeight: h) }
        model.onClose = { [weak self] in self?.closeFromUser() }
        model.onMinimize = { [weak self] in self?.onMinimizeRequest?() }
        model.onMeta = { [weak self] in self?.onUpdate?() } // the sidebar row takes the new name
        model.onTurnComplete = { [weak self] in self?.turnCompleted() }
        model.onKeep = { [weak self] id in self?.keep(turn: id) }
        model.onToggleStar = { [weak self] in self?.toggleStar() }
        model.onAttachScreenshot = { [weak self] in self?.attachScreenshot() }
        model.onAttachFile = { [weak self] in self?.attachFiles() }
        model.onSavePicture = { [weak self] image, name in self?.savePicture(image, name: name) }
        model.onPickItem = { [weak self] ref in self?.pick(ref) }
        panel.onMoved = { [weak self] in self?.userMoved() }
        panel.onResized = { [weak self] ended in self?.userResized(ended: ended) }
        model.onToggleSize = { [weak self] in self?.toggleSize() }
        model.onHeaderTap = { [weak self] in
            if self?.panel.headerClickCount == 2 { self?.toggleSize() } // a double-click on empty header space
        }
        model.onActivity = { [weak self] in self?.touch() }
        model.onAsk = { [weak self] prompt in self?.send(prompt) }

        // The session itself starts at the first question (measured: starting it early made no difference to
        // how fast the first answer came). Only the "Claude isn't installed" error is shown right away.
        if ClaudeSession.claudePath == nil { model.fatal = ClaudeSession.StartError.cliNotFound.localizedDescription }
        captureScreen()

        // Put it on screen invisibly so SwiftUI measures itself, then appear at the right size.
        awaitingFirstLayout = true
        panel.setFrame(targetFrame(height: contentHeight), display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        hosting.layoutSubtreeIfNeeded()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.appear() }
    }

    private func appear() {
        guard awaitingFirstLayout, !closed else { return }
        awaitingFirstLayout = false
        panel.setFrame(targetFrame(height: contentHeight), display: true)
        if Self.demoMode { panel.orderFrontRegardless() } else { panel.makeKeyAndOrderFront(nil) }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            ctx.timingFunction = Motion.easeOut
            panel.animator().alphaValue = 1
        }
        if let content = panel.contentView {
            // Raycast-style: from 0.97 (growing out of the cursor) with a quick spring, while the panel fades in over 120 ms.
            let anchorRect: NSRect
            switch anchor { case .selection(let r), .dock(let r): anchorRect = r }
            let origin = Motion.layerPoint(fromScreen: NSPoint(x: anchorRect.midX, y: anchorRect.midY), in: content)
            Motion.popIn(content, from: 0.97, about: origin, response: 0.25, damping: 1)
        }
        glow.popped()
        installMonitors()
        startDecay()
    }

    /// Whether you're typing in this chat right now.
    var isFocused: Bool { panel.isKeyWindow && !isMinimized && !closed }

    /// Where the chat is on screen.
    var frame: NSRect { panel.frame }
    var isOnScreen: Bool { !isMinimized && !closed && panel.isVisible }

    /// The top-left corner this chat would open at with `cascade` applied (so the dock can find a spot nobody is on).
    func candidateTopLeft(cascade trial: NSPoint) -> NSPoint {
        let saved = cascade
        cascade = trial
        defer { cascade = saved }
        let f = targetFrame(height: contentHeight)
        return NSPoint(x: f.minX, y: f.maxY)
    }

    /// Makes the chat invisible while a snip is taken (so it isn't in the picture) and brings it straight back after.
    func setHiddenForCapture(_ hide: Bool) {
        if hide {
            guard isOnScreen, !inFlight, !awaitingFirstLayout, !hiddenForCapture else { return }
            hiddenForCapture = true
            alphaBeforeCapture = panel.alphaValue
            panel.alphaValue = 0
        } else if hiddenForCapture {
            hiddenForCapture = false
            guard !closed, !isMinimized else { return }
            panel.alphaValue = alphaBeforeCapture
        }
    }
    var debugHiddenForCapture: Bool { hiddenForCapture }
    /// Whether this chat has a timer that would fade it and tuck it away by itself (it shouldn't, unless chats are set the old way).
    var debugDecayActive: Bool { tick != nil }

    /// Brings the open chat back under your keyboard (Option+Shift+Tab when you'd clicked elsewhere).
    func focus() {
        guard !closed, !isMinimized, !awaitingFirstLayout else { return }
        if !Self.demoMode { panel.makeKeyAndOrderFront(nil) }
        model.focusToken += 1
        touch()
    }

    /// Nothing in this chat worth coming back to: no question, no draft, no added file, nothing highlighted or snipped.
    var isEmptyChat: Bool {
        model.turns.isEmpty && model.draft.isEmpty && model.attachments.isEmpty && !choosingFile && !readingFiles && selection.isBlank
    }

    /// Click-away / Esc / the shortcut: the chat goes back to the sidebar, still there to reopen.
    /// Only the × buttons delete a chat (a completely empty one has nothing to keep, so it just goes away).
    func dismissGesture() {
        guard !choosingFile else { return }
        if isEmptyChat { close() } else { onMinimizeRequest?() }
    }

    /// The chat was dragged: remember the spot.
    private func userMoved() {
        guard !closed, !isMinimized else { return }
        placedTopLeft = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        touch()
    }

    /// An edge was dragged: from now on the chat keeps this size (and spot). At the end of the drag the size is saved as
    /// the one new chats start at.
    private func userResized(ended: Bool) {
        guard !closed, !isMinimized else { return }
        WindowMotion.cancel(panel) // an auto-grow or a fill still running must not fight the drag
        if fill.isFilled { dragStartedFilled = true } // a drag that starts on a filled chat is never saved
        fill.forget()
        model.isFilled = false
        manualSize = panel.frame.size
        if !model.isManualSize { model.isManualSize = true }
        placedTopLeft = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        if ended {
            if !Self.demoMode, ChatStartSize.shouldSave(size: panel.frame.size, startedFilled: dragStartedFilled,
                                                                 screen: panel.visibleArea) {
                Settings.shared.chatSize = panel.frame.size
            }
            dragStartedFilled = false
        }
        touch()
    }

    /// Flies a snapshot of the chat into its sidebar circle. `landed` runs when it arrives.
    func minimize(into disc: NSRect, landed: @escaping () -> Void) {
        guard !closed, !isMinimized else { return }
        isMinimized = true
        awaitingFirstLayout = false
        model.instantText = true
        model.zoomed = nil // comes back as the chat, not covered by a picture
        stopDecay()
        removeMonitors()

        let from = panel.frame
        let image = panel.isVisible && panel.alphaValue > 0.05 ? snapshot() : nil
        panel.alphaValue = 0
        panel.orderOut(nil)
        guard let image else { return landed() }

        inFlight = true
        Ghost.fly(image, from: from, to: disc,
                  fromRadius: Self.cornerRadius, toRadius: disc.width / 2,
                  toOpacity: 0.25, duration: 0.42, timing: Motion.easeInOut) { [weak self] remove in
            self?.inFlight = false
            landed()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: remove)
        }
    }

    /// Grows the chat back out of its sidebar circle (to where you left it, or beside the sidebar).
    func expand(from disc: NSRect, beside sidebar: NSRect) {
        guard !closed else { return }
        isMinimized = false
        model.instantText = false
        anchor = .dock(sidebar)
        inFlight = true

        // Lay it out (invisibly) at its real size so the flying snapshot matches what lands.
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        hosting.layoutSubtreeIfNeeded()
        let target = targetFrame(height: contentHeight)
        panel.setFrame(target, display: true)
        hosting.layoutSubtreeIfNeeded()

        let land = { [weak self] in
            guard let self, !self.closed, !self.isMinimized else { return }
            self.inFlight = false
            if !Self.demoMode { self.panel.makeKeyAndOrderFront(nil) }
            self.model.focusToken += 1
            self.glow.popped()
            self.installMonitors()
            self.startDecay()
            self.resize(toContentHeight: self.contentHeight)
        }
        guard let image = snapshot() else {
            panel.alphaValue = 1
            return land()
        }
        Ghost.fly(image, from: disc, to: target,
                  fromRadius: disc.width / 2, toRadius: Self.cornerRadius,
                  fromOpacity: 0.3, duration: 0.4, timing: Motion.easeOut) { [weak self] remove in
            guard let self else { return remove() }
            // Cross-fade from the snapshot to the live window.
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.1
                self.panel.animator().alphaValue = 1
            }
            land()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: remove)
        }
    }

    /// Closing a chat names it (see ChatNaming): one small call, only for chats that went on for a while, never for a chat
    /// you named or filed yourself.
    private func nameOnClose() {
        guard Settings.shared.saveHistory, Settings.shared.nameChatsOnClose else { return }
        let record = Library.shared.chat(recordID)
        guard ChatNaming.shouldRename(record, hadClaudeTitle: model.autoTitle != nil) else { return }
        ChatNaming.rename(recordID)
    }

    /// Set when "Delete chat when I close it" moved this chat to the Bin, so nothing saves it again.
    private var movedToBinOnClose = false

    /// The × (on the chat or in the sidebar). With "Delete chat when I close it" on, a saved chat that isn't starred goes to the Bin
    /// (never hard-deleted) and a short "Moved to Bin · Undo" bar shows. Every other way a chat closes keeps it.
    func closeFromUser() {
        guard !closed else { return }
        let frame = panel.frame
        let id = recordID
        let moved = Self.binOnClose(id, library: .shared, settings: .shared)
        movedToBinOnClose = moved
        close()
        if moved {
            UndoToast.show("Moved to Bin", near: frame, undoID: id) { _ = Bin.restore(id) }
        }
    }

    /// "Delete chat when I close it": moves the chat's saved copy to the Bin when the toggle is on. Returns whether it moved.
    /// Nothing happens when the toggle is off, history is off, the chat was never saved (no answer yet, so nothing to keep),
    /// or the chat is starred (`Library.delete` refuses a starred chat). It is the Bin, never a hard delete.
    static func binOnClose(_ id: UUID, library: Library, settings: Settings) -> Bool {
        guard settings.deleteChatOnClose, settings.saveHistory, library.chat(id) != nil else { return false }
        return library.delete(chat: id)
    }

    func close() {
        guard !closed else { return }
        closed = true
        if !movedToBinOnClose { nameOnClose() }
        stopDecay()
        removeMonitors()
        session?.stop()
        stopWatchdog()
        model.stopAnimations()
        onClosed?()
        guard !isMinimized, panel.isVisible else {
            panel.orderOut(nil)
            return
        }
        let panel = self.panel
        if let content = panel.contentView { Motion.shrinkOut(content, to: 0.97, duration: 0.16) }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.16
            ctx.timingFunction = Motion.easeIn
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
            if let content = panel.contentView { Motion.reset(content) }
        })
    }

    // MARK: - Library (history and notebook)

    private let recordID = UUID()

    /// A turn is fully printed: file the chat if Claude didn't, then save it.
    private func turnCompleted() {
        if model.sector == nil {
            let said = model.turns.last.map { Answer.plainText($0.answer) } ?? ""
            model.sector = Sector.guess(from: [selection.text, model.turns.first?.question ?? "", said].joined(separator: " "))
                ?? Sector.other
            onUpdate?()
        }
        saveToLibrary()
    }

    private var libraryQuote: String {
        if !selection.text.isEmpty { return String(selection.text.prefix(600)) }
        if selection.regionImage != nil { return "Snip from \(selection.appName)" }
        return ""
    }

    private func saveToLibrary() {
        guard Settings.shared.saveHistory, !movedToBinOnClose else { return }
        let turns = model.turns.filter { $0.done && !$0.isError && !$0.answer.isEmpty }
            .map { ChatRecord.Turn(question: $0.question, answer: $0.answer) }
        guard !turns.isEmpty else { return }
        let library = Library.shared
        var record = library.chat(recordID)
            ?? ChatRecord(id: recordID, title: title, sector: model.sector ?? Sector.other,
                          app: selection.appName, quote: libraryQuote, turns: turns)
        if !record.titleLocked { record.title = String(title.prefix(80)) }
        // A sector you moved the chat to stays; otherwise it follows the chat.
        if library.chat(recordID) == nil { record.sector = model.sector ?? Sector.other; record.starred = model.starred }
        else if !record.sectorLocked, let named = model.sector { record.sector = named }
        record.turns = turns
        library.save(record)
    }

    /// The star in the header. The Library's copy is the truth once the chat is saved (you may have starred it there).
    func toggleStar() {
        let library = Library.shared
        let now = !isStarred
        model.starred = now
        library.setStarred(recordID, now) // nothing to do yet if it isn't saved: saveToLibrary applies it then
        onUpdate?() // the sidebar row shows it too
    }

    var isStarred: Bool { Library.shared.chat(recordID)?.starred ?? model.starred }

    /// "Keep" under an answer: it goes into the notebook (and its sector's Markdown file).
    private func keep(turn id: UUID) {
        guard let turn = model.turns.first(where: { $0.id == id }) else { return }
        let sector = Library.shared.chat(recordID)?.sector ?? model.sector ?? Sector.other
        let note = Note(title: String(title.prefix(80)), sector: sector, app: selection.appName, quote: libraryQuote,
                        question: turn.question, body: Answer.plainText(turn.answer, keepPictures: true), chatID: recordID)
        Library.shared.add(note)
        if Settings.shared.mirrorNotes { Notebook.export(note) }
        saveToLibrary() // a kept answer's chat is kept too
    }

    // MARK: - Screenshot

    private func captureScreen() {
        guard screenMode != .off else {
            screenshotReady = true
            return
        }
        ScreenCapture.capture(screenMode, at: selection.mouse, pid: selection.pid) { [weak self] data in
            self?.screenshotArrived(data)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.screenshotTimeout) { [weak self] in
            self?.screenshotArrived(nil)
        }
    }

    private func screenshotArrived(_ data: Data?) {
        guard !screenshotReady else { return }
        screenshot = data
        screenshotReady = true
        if let work = afterScreenshot {
            afterScreenshot = nil
            work()
        }
    }

    /// Runs `work` once the screenshot is in (right away if it already is).
    private func whenScreenshotReady(_ work: @escaping () -> Void) {
        if screenshotReady { work() } else { afterScreenshot = work }
    }

    // MARK: - Answering

    /// What the chat's footnote says it can use. `plan` is nil before the first question.
    static func footnote(choice: ModelChoice, web: Bool, screen: ScreenContext, plan: Router.Plan?) -> String {
        if let plan, plan.lean { return "\(choice.title) · text only · web search \(plan.web ? "on" : "off")" }
        var parts = [choice.title, web ? "web search on" : "web search off"]
        switch screen {
        case .smart: parts.append("sees your screen if needed")
        case .screen: parts.append("sees your screen")
        case .window: parts.append("sees this window")
        case .off: break
        }
        return parts.joined(separator: " · ")
    }

    /// What goes with the question being sent: screenshots, photos and files.
    private var pendingItems: [AskModel.Attachment] = []
    /// What earlier questions carried: a chat that moves to a new session takes them along.
    private var sentItems: [AskModel.Attachment] = []
    /// The file chooser is open: nothing puts the chat away meanwhile.
    private var choosingFile: Bool { chooser != nil }
    private var chooser: NSSavePanel? // (an NSOpenPanel is one too)
    /// Files you chose, or items from the shelf, are being read.
    private var readingFiles: Bool { model.loading > 0 }
    private var loadingItems: Set<UUID> = []
    private static let tooMany = "One question can carry \(AskModel.maxAttachments) things at most."

    private func say(_ text: String) {
        let spot = debugPanelFrame
        Toast.show(text, near: NSRect(x: spot.midX, y: spot.maxY, width: 1, height: 1))
    }

    /// Adds photos or files from this Mac to the next question.
    private func attachFiles() {
        if let chooser { return chooser.makeKeyAndOrderFront(nil) }
        guard model.attachments.count < AskModel.maxAttachments else { return say(Self.tooMany) }
        let chooser = NSOpenPanel()
        self.chooser = chooser
        chooser.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary] // also over an app that fills the screen
        chooser.allowsMultipleSelection = true
        chooser.canChooseDirectories = false
        chooser.message = "Choose photos or files to ask Merlin about"
        chooser.prompt = "Add"
        chooser.level = NSWindow.Level(rawValue: panel.level.rawValue + 1) // the chat floats: the chooser must be above it
        NSApp.activate() // Merlin is a menu-bar app, so the chooser would open behind the app in front
        chooser.begin { [weak self] response in
            guard let self, self.chooserClosed() else { return }
            if response == .OK { self.add(files: chooser.urls) }
        }
    }

    /// The chat comes back after a file window. False: the chat was closed meanwhile.
    private func chooserClosed() -> Bool {
        chooser = nil
        guard !closed else { return false }
        if !isMinimized {
            panel.makeKeyAndOrderFront(nil)
            model.focusToken += 1
        }
        touch()
        return true
    }

    /// Asks where to save a picture that Claude drew.
    private func savePicture(_ image: NSImage, name: String) {
        if let chooser { return chooser.makeKeyAndOrderFront(nil) }
        let chooser = NSSavePanel()
        self.chooser = chooser
        chooser.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        chooser.allowedContentTypes = [.png]
        chooser.nameFieldStringValue = name
        chooser.level = NSWindow.Level(rawValue: panel.level.rawValue + 1)
        NSApp.activate()
        chooser.begin { [weak self] response in
            if response == .OK, let url = chooser.url { PictureActions.write(image, to: url) } // (saved even if the chat is gone)
            _ = self?.chooserClosed()
        }
    }

    /// Reads the files in the background and adds each one that can be read. The first problem is said, not all of them.
    private func add(files urls: [URL]) {
        let room = AskModel.maxAttachments - model.attachments.count
        let taken = Array(urls.prefix(max(0, room)))
        model.beginLoading()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var read: [AskModel.Attachment] = []
            var problem = urls.count > taken.count ? Self.tooMany : nil
            for url in taken {
                do { read.append(try FileAttach.read(url)) } catch {
                    problem = ((error as? FileAttach.Failure) ?? .unreadable).message(url.lastPathComponent)
                }
            }
            DispatchQueue.main.async {
                guard let self, !self.closed else { return }
                let free = max(0, AskModel.maxAttachments - self.model.attachments.count) // a screenshot may have come in meanwhile
                withAnimation(Motion.animation(Motion.functional)) { self.model.attachments += read.prefix(free) }
                if let problem { self.say(problem) }
                self.model.endLoading(ok: problem == nil)
            }
        }
    }

    /// A click in the Library shelf: adds that screenshot or note to the next question, or takes it off again.
    private func pick(_ ref: ItemRef) {
        // The second click of a double-click would take off what the first one added.
        if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount > 1 { return }
        guard model.fatal == nil else { return } // no question can follow
        touch()
        model.focusToken += 1 // back to the question, where you type what you want to know about it
        if model.attachments.contains(where: { $0.item == ref.id }) {
            return withAnimation(Motion.animation(Motion.small)) { model.attachments.removeAll { $0.item == ref.id } }
        }
        guard !loadingItems.contains(ref.id) else { return }
        guard !model.sentItems.contains(ref.id) else { return say("That is already in this chat, so you can just ask about it.") }
        guard model.attachments.count + loadingItems.count < AskModel.maxAttachments else { return say(Self.tooMany) }
        guard let item = ShelfItem.loader(for: ref, in: model.shelfLibrary ?? .shared) else { return say("That is no longer in your Library.") }
        loadingItems.insert(ref.id)
        model.beginLoading()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try item.read() }
            DispatchQueue.main.async {
                guard let self, !self.closed else { return }
                self.loadingItems.remove(ref.id)
                var problem: String?
                switch result {
                case .success(let read):
                    if self.model.attachments.count < AskModel.maxAttachments {
                        withAnimation(Motion.animation(Motion.functional)) { self.model.attachments.append(read) }
                    } else {
                        problem = Self.tooMany // a file may have come in meanwhile
                    }
                case .failure(let error):
                    problem = ((error as? FileAttach.Failure) ?? .unreadable).message(item.name)
                }
                if let problem { self.say(problem) }
                self.model.endLoading(ok: problem == nil)
            }
        }
    }

    /// Adds a screenshot of the screen under the mouse to the next question. Merlin's own windows aren't in it.
    func attachScreenshot() {
        guard model.attachments.count < AskModel.maxAttachments else { return say(Self.tooMany) }
        guard ScreenCapture.hasPermission else {
            ScreenCapture.requestPermission()
            return say("Turn on Screen Recording for Merlin in System Settings, then tap Shift twice again.")
        }
        ScreenCapture.capture(.screen, at: NSEvent.mouseLocation, pid: selection.pid) { [weak self] data in
            guard let self else { return }
            guard let data else { return self.say("Couldn't capture the screen.") }
            guard !self.closed else { return }
            guard self.model.attachments.count < AskModel.maxAttachments else { return self.say(Self.tooMany) } // something else came in meanwhile
            withAnimation(Motion.animation(Motion.functional)) {
                self.model.attachments.append(.init(data: data, thumb: NSImage(data: data)))
            }
        }
    }

    private func send(_ prompt: String) {
        pendingItems = model.attachments
        model.attachments = []
        phase = .working
        touch()
        lastPrompt = prompt
        startWatchdog()
        if sentFirst {
            sendFollowUp(prompt)
        } else {
            sentFirst = true
            sendFirst(prompt)
        }
    }

    /// The first question: choose who answers, then start only that.
    private func sendFirst(_ prompt: String) {
        let chosen = Router.plan(.init(prompt: prompt, selection: selection.text,
                                       hasSnip: selection.regionImage != nil || !pendingItems.isEmpty, isBlank: selection.isBlank && pendingItems.isEmpty,
                                       smart: screenMode == .smart, webSearch: webSearch))
        plan = chosen
        model.footnote = Self.footnote(choice: choice, web: webSearch, screen: screenMode, plan: chosen)
        if chosen.lean {
            startClaude(prompt, chosen) // no screenshot to wait for
        } else {
            whenScreenshotReady { [weak self] in self?.startClaude(prompt, chosen) }
        }
    }

    /// Later questions go to whoever started the chat, unless they need something it doesn't have.
    private func sendFollowUp(_ prompt: String) {
        if let plan, Router.needsEscalation(prompt, from: plan) {
            escalate(prompt: prompt, earlier: model.earlierExchanges())
            return
        }
        var text = prompt
        // The first prompt left out the maths instructions; add them now if this question needs them.
        if let claude = session as? ClaudeSession, let extra = Prompts.extraInstructions(for: prompt, selection: FileAttach.hint(pendingItems), have: claude.features, learn: model.learnApplies) {
            text = extra.text + "\n\n" + text
            claude.didSendExtra(extra.added)
        }
        let items = pendingItems
        pendingItems = []
        sentItems += items
        text += FileAttach.note(items)
        session?.send(text, images: items.flatMap(\.images))
    }

    /// Starts a Claude session for this chat. `web`: it gets the web tools (the plan decides; lean only affects the screenshot).
    /// nil (and the error shown) if it can't start.
    private func startClaudeSession(web: Bool, features: Prompts.Features) -> ClaudeSession? {
        let claude = ClaudeSession(model: choice, webSearch: web, features: features)
        attach(claude)
        do {
            try claude.start()
            return claude
        } catch {
            stopWatchdog()
            model.fail(error.localizedDescription, sessionDead: true)
            phase = .failed
            return nil
        }
    }

    /// The first message to Claude: the highlight (or snip, or screenshot) and the question. `earlier` is for a
    /// chat that moved to a new session.
    private func startClaude(_ prompt: String, _ plan: Router.Plan,
                             earlier: [(question: String, answer: String)] = []) {
        var features = Prompts.features(question: prompt, selection: selection.text + " " + FileAttach.hint(pendingItems), context: context)
        if pendingItems.contains(where: { $0.name != nil && !$0.images.isEmpty }) { features.insert(.maths) } // a photo's maths can't be seen from here
        if model.learnApplies { features.insert(.learn) }
        guard !closed, let claude = startClaudeSession(web: plan.web, features: features) else { return }
        var images: [Data] = []
        if let snip = selection.regionImage { images.append(snip) }
        // A lean chat doesn't get the whole-screen screenshot; it's kept in case the chat moves to a full one.
        let shot = plan.lean ? nil : screenshot
        if let shot { images.append(shot) } // straight after the snip: the prompt calls it the second image
        let firstAdded = images.count + 1
        images.append(contentsOf: pendingItems.flatMap(\.images))
        var text = Prompts.first(app: selection.appName, selection: selection.text, context: context,
                                 question: prompt, hasScreenshot: shot != nil,
                                 hasSnip: selection.regionImage != nil,
                                 selectionLimit: Prompts.isSummary(prompt) ? Prompts.maxSummarySelection : Prompts.maxSelection,
                                 earlier: earlier)
        text += FileAttach.note(pendingItems, firstImage: firstAdded)
        sentItems += pendingItems
        pendingItems = []
        claude.send(text, images: images)
        if shot != nil { screenshot = nil }
    }

    /// Moves the chat to a full Claude session (web search, the screenshot) and asks it `prompt`, with what was
    /// said so far. `note` says why, in the footnote.
    private func escalate(prompt: String, earlier: [(question: String, answer: String)], note: String? = nil,
                          lean: Bool = false) {
        session?.stop()
        session = nil
        pendingItems = sentItems + pendingItems
        sentItems = []
        let full = Router.Plan(lean: lean, why: "escalated", web: webSearch && !Router.isFixedTask(prompt))
        plan = full
        let base = Self.footnote(choice: choice, web: webSearch, screen: screenMode, plan: full)
        model.footnote = note.map { "\($0) · \(base)" } ?? base
        if lean { return startClaude(prompt, full, earlier: earlier) }
        whenScreenshotReady { [weak self] in self?.startClaude(prompt, full, earlier: earlier) }
    }

    private func attach(_ new: AnswerSession) {
        session = new
        new.onEvent = { [weak self] event in self?.handle(event) }
        new.onUsage = { [weak self] usage in self?.record(usage) }
    }

    private func record(_ usage: ClaudeSession.Usage) {
        guard let plan else { return }
        let first = model.turns.count <= 1
        // The web tools stay in a lean chat that has them, so only the screenshot is saved.
        let saved = plan.lean ? UsageLog.savedByLean(screenshot: screenMode != .off, web: webSearch && !plan.web) : 0
        UsageLog.record(UsageLog.Entry(engine: "claude", lean: plan.lean, why: plan.why,
                                       first: first, usage: usage, saved: saved))
    }

    // MARK: - Stalls

    private func startWatchdog() {
        lastEvent = Date()
        guard watchdog == nil else { return }
        watchdog = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() } // the chat is gone
            self.checkStall()
        }
    }

    private func stopWatchdog() {
        watchdog?.invalidate()
        watchdog = nil
    }

    private func checkStall() {
        guard !closed, model.isStreaming, Date().timeIntervalSince(lastEvent) > Self.stallTimeout else { return }
        stopWatchdog()
        session?.stop()
        model.fail("Claude didn't answer in time.", sessionDead: true)
        phase = .failed
        onUpdate?()
    }

    private func handle(_ event: ClaudeSession.Event) {
        lastEvent = Date()
        switch event {
        case .delta(let shown):
            let wasResearching = model.status != nil
            model.append(shown)
            if wasResearching { onUpdate?() }
        case .activity(let label):
            model.toolActivity(label)
            onUpdate?()
        case .turnDone:
            stopWatchdog()
            model.finishTurn()
            phase = .done
        case .error(let message):
            stopWatchdog()
            model.fail(message, sessionDead: !(session?.isAlive ?? false))
            phase = .failed
        }
        touch()
    }

    // MARK: - Decay (only while expanded)

    private func touch() {
        lastActivity = Date()
        guard fading else { return }
        fading = false
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            ctx.timingFunction = Motion.easeOut
            panel.animator().alphaValue = 1
        }
    }

    private func startDecay() {
        lastActivity = Date()
        tick?.invalidate()
        tick = nil
        // Chats stay on screen until you close or minimize them: nothing fades them or tucks them away on its own.
        guard !Settings.shared.chatsStayOpen else { return }
        tick = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.decayTick() }
    }

    private func stopDecay() {
        tick?.invalidate()
        tick = nil
        fading = false
    }

    private func decayTick() {
        guard !inFlight, !awaitingFirstLayout, !closed else { return }
        if choosingFile { return touch() }
        if placedTopLeft != nil { return } // you put it there; it stays until you click away
        let hovering = NSMouseInRect(NSEvent.mouseLocation, panel.frame, false)
        let composing = !model.attachments.isEmpty || readingFiles || (model.turns.isEmpty && !model.draft.isEmpty)
        if phase == .working || model.isStreaming || hovering || composing {
            touch()
            return
        }
        let idle = Date().timeIntervalSince(lastActivity)
        if idle >= Self.minimizeAfter {
            dismissGesture()
        } else if idle > Self.fadeStart, !fading {
            // One continuous fade instead of stepping the opacity down.
            fading = true
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = Self.minimizeAfter - idle
                ctx.timingFunction = CAMediaTimingFunction(name: .linear)
                panel.animator().alphaValue = 0.3
            }
        }
    }

    private func installMonitors() {
        removeMonitors()
        guard !Self.demoMode else { return } // the user's own clicks mustn't interfere with --demo
        // Clicks in other apps put the chat away, unless chats are set to stay until you close them (the default).
        // (Global monitors never see Merlin's own windows, like the sidebar.)
        if !Settings.shared.chatsStayOpen,
           let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            self?.dismissGesture()
        }) { monitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            if event.keyCode == 53 { // Esc: one step back, and only then the chat itself
                if self.model.zoomed != nil {
                    withAnimation(Motion.animation(Motion.small)) { self.model.zoomed = nil }
                } else if self.model.searchingShelf, self.model.fatal == nil {
                    self.model.focusToken += 1
                } else {
                    self.dismissGesture()
                }
                return nil
            }
            if self.model.zoomed != nil, !event.modifierFlags.contains(.command) {
                // A large picture hides the question field: typing puts the picture away, and Return sends nothing unseen.
                withAnimation(Motion.animation(Motion.small)) { self.model.zoomed = nil }
                if event.keyCode == 36 || event.keyCode == 76 { return nil }
            }
            self.touch()
            return event
        }) { monitors.append(m) }
    }

    private func removeMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }

    // MARK: - Layout

    /// The header's ⤢ button (or a double-click on the header): fill the screen's visible area, and again to go back to
    /// the exact size and spot it had. 0.25 s ease-out (none with Reduce Motion). While filled the size is fixed.
    private func toggleSize() {
        guard !closed, !isMinimized, !inFlight, !awaitingFirstLayout, !panel.isResizing else { return }
        // An auto-size chat may be mid-grow: go back to where that grow was heading, not a half-grown frame.
        let current = manualSize == nil ? targetFrame(height: contentHeight) : panel.frame
        let to = fill.toggle(current: current, manual: manualSize != nil, screen: panel.visibleArea)
        model.isFilled = fill.isFilled
        manualSize = to.manual ? to.frame.size : nil
        if to.manual { model.isManualSize = true }
        let duration: TimeInterval = Motion.reduceMotion || Motion.still ? 0 : 0.25
        WindowMotion.animate(panel, to: to.frame, duration: duration) { [weak self] in
            guard let self else { return }
            self.panel.invalidateShadow()
            // Back to the auto size: the chat grows with its answer again (from the height it had).
            if !to.manual { self.model.isManualSize = false }
        }
        touch()
    }

    /// The window grows and shrinks with its answer only while no size has been set by hand (and it isn't filling the screen).
    static func followsContent(manualSize: CGSize?, viewIsManual: Bool) -> Bool { manualSize == nil && !viewIsManual }

    private func resize(toContentHeight h: CGFloat) {
        guard h > 0 else { return }
        if awaitingFirstLayout {
            if manualSize == nil { contentHeight = h }
            DispatchQueue.main.async { [weak self] in self?.appear() }
            return
        }
        // A size set by hand wins: the window doesn't follow the content (its height then is the window's, not the answer's).
        guard Self.followsContent(manualSize: manualSize, viewIsManual: model.isManualSize) else { return }
        let changed = abs(h - contentHeight) > 0.5
        contentHeight = h
        guard changed, !closed, !isMinimized, !inFlight else { return }
        let target = targetFrame(height: h)
        WindowMotion.animate(panel, to: target, duration: 0.22) { [weak self] in self?.panel.invalidateShadow() }
    }

    /// Opening below the words (or beside the sidebar) means the bottom edge is the one that moves.
    private var growsDown: Bool {
        switch anchor {
        case .selection(let icon): return icon.minY - visibleFrame(around: icon).minY > 300
        case .dock: return true
        }
    }

    private func visibleFrame(around rect: NSRect) -> NSRect {
        let center = NSPoint(x: rect.midX, y: rect.midY)
        return (NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) } ?? NSScreen.main)?
            .visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func targetFrame(height h: CGFloat) -> NSRect {
        let anchorRect: NSRect
        switch anchor {
        case .selection(let r), .dock(let r): anchorRect = r
        }
        let vf = visibleFrame(around: placedTopLeft.map { NSRect(origin: $0, size: .zero) } ?? anchorRect)
        let width = manualSize?.width ?? model.width
        let height = manualSize?.height ?? min(h, vf.height - 16)
        var x: CGFloat
        var y: CGFloat

        if let placed = placedTopLeft {
            x = placed.x                                     // where you dragged it
            y = placed.y - height
        } else {
            switch anchor {
            case .selection(let icon):
                x = icon.minX - 12
                y = growsDown ? icon.minY - 4 - height : icon.maxY + 4
            case .dock(let sidebar):
                x = sidebar.minX - 12 - width                // to the left of the sidebar
                // A sidebar you've dragged to the left side of the screen has no room there: open on its right instead.
                if x < vf.minX + 8 { x = sidebar.maxX + 12 }
                y = sidebar.maxY - height                    // top-aligned with it
            }
            x += cascade.x
            y += cascade.y
        }
        if manualSize != nil {
            // A size set by hand is kept exactly (only a screen smaller than it trims it); a chat you placed keeps its
            // spot even flush with the screen's edge.
            return PanelResize.fit(NSRect(x: x, y: y, width: width, height: height), into: vf, margin: placedTopLeft == nil ? 8 : 0)
        }
        x = min(max(x, vf.minX + 8), vf.maxX - model.width - 8)
        y = min(max(y, vf.minY + 8), vf.maxY - 8 - height)
        return NSRect(x: x, y: y, width: model.width, height: height)
    }

    // MARK: - Debug hooks for --demo

    /// Asks a question for the user (shown as `display`).
    func ask(_ prompt: String, display: String) {
        model.ask(display: display, prompt: prompt)
    }

    func debugAsk(_ question: String) { model.ask(display: question, prompt: question) }
    /// For --livecheck: the chat's real question path (routing, prompts, sessions) with nothing put on screen, no screenshot
    /// taken and nothing saved to the library.
    func debugWireHeadless() {
        model.onAsk = { [weak self] prompt in self?.send(prompt) }
        screenshotReady = true
    }
    var debugModel: AskModel { model }
    var debugSession: AnswerSession? { session }
    var debugPlan: Router.Plan? { plan }
    var debugTurns: [AskModel.Turn] { model.turns }
    /// Who is answering: "none" until the first question, then "claude".
    var debugEngine: String { session is ClaudeSession ? "claude" : "none" }
    func debugChooseSummary() { model.choosingSummary = true }
    func debugSummarize(_ kind: Prompts.Summary) { model.summarize(kind) }
    func debugSnapshot() -> CGImage? { snapshot() }
    var debugPanelFrame: NSRect { panel.frame }
    var debugPanelAlpha: CGFloat { panel.alphaValue }
    var debugGlow: PanelGlow { glow }
    /// What the shortcut does to a chat you're typing in (test windows can't take the keyboard).
    func debugDismissFromShortcut() { dismissGesture() }
    /// Drags the chat by its top edge with mouse events sent through the window (the same path a real drag
    /// takes; in demo mode the chat doesn't take the keyboard). False if that spot doesn't start a drag.
    func debugDragHeader(by delta: NSSize) -> Bool {
        let local = NSPoint(x: 60, y: panel.frame.height - 22)
        guard panel.startsDrag(at: local) else { return false }
        panel.debugPlayDrag(from: local, by: delta)
        return true
    }
    var debugIsPlaced: Bool { placedTopLeft != nil }
    var debugIsMinimized: Bool { isMinimized }
    func debugToggleSize() { toggleSize() }
    var debugVisibleArea: NSRect { panel.visibleArea }
    var debugIsManualSize: Bool { manualSize != nil }
    /// Drags the chat's right edge with mouse events sent through the window (the path a real resize takes).
    func debugDragRightEdge(by dx: CGFloat) {
        panel.debugPlayDrag(from: NSPoint(x: panel.frame.width - 2, y: (panel.frame.height - PanelResize.header) / 2),
                            by: NSSize(width: dx, height: 0))
    }
    func debugInject(question: String, answer: String) { model.debugInject(question: question, answer: answer) }
    var debugFrame: NSRect { panel.frame }

    /// Catalog colors like windowBackgroundColor don't resolve offscreen, so snapshots use concrete ones.
    private var snapshotBackground: NSColor { Theme.cardSolid.dark }

    /// The chat drawn into an image (over a solid background, since blur can't be captured).
    private func snapshot() -> CGImage? {
        let bounds = hosting.bounds
        guard bounds.width > 1, bounds.height > 1,
              let rep = hosting.snapshotRep() else { return nil }

        let scale = panel.backingScaleFactor
        guard let out = NSBitmapImageRep.rgba(pixelsWide: Int(bounds.width * scale), pixelsHigh: Int(bounds.height * scale)) else { return nil }
        out.size = bounds.size // must be set before the context exists, or drawing lands at 1x in a corner
        guard let ctx = NSGraphicsContext(bitmapImageRep: out) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        let rect = NSRect(origin: .zero, size: bounds.size)
        snapshotBackground.setFill()
        NSBezierPath(roundedRect: rect, xRadius: Self.cornerRadius, yRadius: Self.cornerRadius).fill()
        // draw(in:) alone uses copy compositing and would wipe the background; layer it on top instead.
        rep.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        return out.cgImage
    }
}
