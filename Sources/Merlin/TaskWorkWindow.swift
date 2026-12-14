import AppKit
import SwiftUI

// The work window of one task (Round 19 S3): the request, the live steps, the result with its cards, Stop, a held
// yes/no, and the routines with Cancel. A titled window of normal level, centred on the dock's screen (so its buttons
// are never under the strip or the pointer). A routines-only mode lists the routines when no task exists.
// The held card is a copy of the old window's card: fixed labels, No before Yes, the countdown only while it waits, no
// key can press either button, and its two buttons make the one existing call on the agents' store with the message id.
// Motion (motion.dev "layout" pattern, translated): the content fades and scales in from 0.96 (never from 0).

/// Where a window of Merlin's tasks goes: the visible frame of the screen that holds the dock (pure, for the tests).
enum TaskScreen {
    /// `dock`: the dock's screen frame (nil: unknown). `screens`: each screen's frame and visible frame, the menu-bar
    /// screen first. The screen whose frame holds the dock's centre wins, else the first screen.
    static func visible(for dock: NSRect?, screens: [(frame: NSRect, visible: NSRect)]) -> NSRect? {
        if let dock, let s = screens.first(where: { $0.frame.contains(NSPoint(x: dock.midX, y: dock.midY)) }) { return s.visible }
        return screens.first?.visible
    }

    static var live: [(frame: NSRect, visible: NSRect)] { NSScreen.screens.map { ($0.frame, $0.visibleFrame) } }

    /// A window of `size` centred on `visible`.
    static func centred(_ size: CGSize, in visible: NSRect) -> NSRect {
        let w = min(size.width, visible.width), h = min(size.height, visible.height)
        return NSRect(x: (visible.midX - w / 2).rounded(), y: (visible.midY - h / 2).rounded(), width: w, height: h)
    }
}

enum TaskWorkWindow {
    enum Key: Hashable { case task(UUID), routines }

    static let size = CGSize(width: 520, height: 600)
    static let minSize = NSSize(width: 420, height: 360)

    private static var panels: [Key: LibraryPanel] = [:]
    /// Each panel's close watcher, held strongly here (a window's delegate is weak); removed on close.
    private static var closers: [Key: Closer] = [:]

    /// Opens a task's window (or brings it forward). Never in the tests or pictures.
    static func open(_ id: UUID, tray: TaskTray, screen: NSRect? = nil) {
        let title = tray.items.first { $0.id == id }.map { String($0.job.task.prefix(60)) } ?? "Task"
        show(.task(id), title: title, screen: screen, onClose: { tray.seen(id) }) {
            TaskWorkView(id: id, tray: tray, bots: AgentBots.shared)
        }
    }

    /// The routines alone (the strip's Routines pill).
    static func openRoutines(screen: NSRect? = nil) {
        guard let bots = AgentBots.shared else { return }
        show(.routines, title: "Routines", screen: screen, onClose: {}) { TaskRoutinesView(schedules: bots.schedules) }
    }

    private static func show<V: View>(_ key: Key, title: String, screen: NSRect?, onClose: @escaping () -> Void,
                                      @ViewBuilder content: () -> V) {
        guard !DockAgents.harness else { return }
        if let p = panels[key] {
            NSApp.activate(ignoringOtherApps: true)
            p.makeKeyAndOrderFront(nil)
            return
        }
        let p = LibraryWindow.makePanel(ThemedRoot { content() }, size: size)
        p.title = title
        // After makePanel: a normal window (not floating), a small floor of its own, and our watcher as the delegate.
        p.level = .normal
        p.minSize = minSize
        let closer = Closer(key: key, onClose: onClose)
        closers[key] = closer
        p.delegate = closer
        if let visible = TaskScreen.visible(for: screen, screens: TaskScreen.live) {
            p.setFrame(TaskScreen.centred(p.frame.size, in: visible), display: false)
        } else {
            p.center()
        }
        panels[key] = p
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
    }

    /// The window closed: the task is seen (a finished circle goes; a running one stays). R7: the maps let go of the
    /// window and its watcher at once, so a reopen right after the close builds a new window that this close never
    /// clears; the two stay alive until the next turn (not freed inside their own close), when the delegate is reset.
    private final class Closer: NSObject, NSWindowDelegate {
        let key: Key
        let onClose: () -> Void
        init(key: Key, onClose: @escaping () -> Void) { self.key = key; self.onClose = onClose }

        func windowWillClose(_ notification: Notification) {
            onClose()
            let closing = notification.object as? NSWindow
            guard let closing, TaskWorkWindow.panels[key] === closing else { return }
            let window = TaskWorkWindow.panels.removeValue(forKey: key)
            let watcher = TaskWorkWindow.closers.removeValue(forKey: key)
            DispatchQueue.main.async {
                if window?.delegate === watcher { window?.delegate = nil }
                _ = watcher
            }
        }
    }
}

/// One task: its request, state, steps, result, Stop, a held yes/no and the routines.
struct TaskWorkView: View {
    let id: UUID
    @ObservedObject var tray: TaskTray
    let bots: AgentBots?
    @State private var shown = false

    var body: some View {
        Group {
            if let item = tray.items.first(where: { $0.id == id }) {
                content(item)
            } else {
                Text("This task is no longer in the list.")
                    .font(Font.geist(14)).foregroundStyle(Ink.onVariant)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Ink.lowest)
        .modifier(TaskArrival(shown: $shown))
    }

    private func content(_ item: TaskTray.Item) -> some View {
        let job = item.job
        let arc = AgentArcModel.of(phase: job.arcPhase, endedAt: job.ended, live: item.isActive && !Motion.still,
                                   reduceMotion: Motion.reduceMotion, small: true)
        let ended = !item.isActive && !item.needsAnswer
        return VStack(alignment: .leading, spacing: 20) {
            header(item, arc: arc)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // R20 B4: the result card comes first once the task has ended; the steps fold under it.
                    if ended {
                        resultCard(item)
                            .transition(Motion.reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
                    }
                    if item.phase == .queued {
                        HStack(spacing: 8) {
                            AgentArcView(model: arc, palette: .standard, size: 12).frame(width: 12, height: 12)
                            Text("Waiting to start").font(Font.geist(12)).foregroundStyle(Ink.onVariant)
                        }
                    } else {
                        TaskStepsList(job: job, active: item.isActive, folded: ended, arc: arc)
                    }
                    asking(item)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(Motion.still ? nil : (Motion.reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.25)), value: ended)
            }
            .scrollIndicators(.automatic)
            if let bots { TaskRoutinesDisclosure(schedules: bots.schedules) }
            if item.isActive {
                HStack {
                    Spacer()
                    Button { tray.stop(id) } label: {
                        Text("Stop").font(Font.geist(12, .medium)).padding(.horizontal, 12).padding(.vertical, 4)
                            .background(Ink.high, in: Capsule())
                    }
                    .buttonStyle(AgentPressStyle()).foregroundStyle(Ink.onSurface)
                    .focusable(false)
                    .help("Stop this task")
                }
            }
        }
        .padding(.horizontal, 20).padding(.top, 34).padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// R20 B4: the task's words (two lines at most) and one state pill. R22-L: the pill holds the 14 pt task token and
    /// the state label (`TaskStatePill`); the elapsed time sits beside it.
    private func header(_ item: TaskTray.Item, arc: AgentArcModel) -> some View {
        let job = item.job
        return VStack(alignment: .leading, spacing: 8) {
            Text(job.task).font(Font.geist(18, .semibold)).foregroundStyle(Ink.onSurface)
                .lineLimit(2).truncationMode(.tail).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                TaskStatePill(phase: item.phase, arc: item.phase == .running ? arc : nil)
                // The elapsed clock ticks once a second only while the task is active.
                if item.isActive {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(job.elapsedText(now: ctx.date)).font(Font.geist(12).monospacedDigit()).foregroundStyle(Ink.onVariant)
                    }
                } else {
                    Text(job.elapsedText()).font(Font.geist(12).monospacedDigit()).foregroundStyle(Ink.onVariant)
                }
            }
        }
    }

    /// R20 B4: the end of the task in one card: the result, its cards and one row of actions. The held opens (B2) are
    /// buttons here: the owner's click is case (3) of the front rule. R22-L: the header is the 28 pt task token, the
    /// task's title and one reason line in words; a neutral body with a hairline, no coloured stripe.
    private func resultCard(_ item: TaskTray.Item) -> some View {
        let job = item.job
        let full = job.result ?? job.step
        let line = item.phase == .done && full.hasPrefix("Done: ") ? String(full.dropFirst(6)) : full
        let held = tray.held[id] ?? []
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                TaskToken(phase: item.phase, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.name).font(Font.geist(14, .semibold)).foregroundStyle(Ink.onSurface).lineLimit(1)
                    Text(Self.reason(job, phase: item.phase))
                        .font(Font.geist(12))
                        .foregroundStyle(Ink.onVariant).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
            // R22-L2: the reason line carries a fault's first line and a stop's reason; the body adds what it does not.
            if let body = Self.body(phase: item.phase, line: line) {
                Text(body)
                    .font(item.phase == .failed ? .system(size: 12, design: .monospaced) : Font.geist(14)).lineSpacing(2)
                    .foregroundStyle(Ink.onSurface)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(job.cards ?? []) { card in AgentCardView(card: card, open: nil) }
            if job.resultNote != nil || !held.isEmpty || !line.isEmpty {
                HStack(spacing: 8) {
                    if job.resultNote != nil { action("Open note") { tray.openResult(id) } }
                    ForEach(Array(held.enumerated()), id: \.offset) { _, open in
                        action(Self.label(open)) { Self.perform(open) }
                    }
                    if !line.isEmpty { action("Copy") { Self.copy(line) } }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.container, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Ink.edge, lineWidth: 0.5))
    }

    private func action(_ title: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(title).font(Font.geist(12, .medium)).padding(.horizontal, 12).padding(.vertical, 4)
                .background(Ink.high, in: Capsule())
        }
        .buttonStyle(AgentPressStyle()).foregroundStyle(Ink.onSurface)
        .focusable(false)
    }

    /// A held question of an unattended agent job shows its card here; any other question is a dialog on screen.
    @ViewBuilder private func asking(_ item: TaskTray.Item) -> some View {
        if let bots, let botID = item.job.botID {
            TaskHeldCard(bots: bots, job: item.job, botID: botID)
        } else if item.needsAnswer {
            TaskReplyCard(item: item, tray: tray) // R20 A4: Merlin's question, its choices and the owner's reply field
        } else if item.phase == .asking {
            Text("Merlin asks in a dialog on your screen.").font(Font.geist(12)).foregroundStyle(Ink.onVariant)
        }
    }

    static func label(_ open: TaskHeldOpen) -> String {
        switch open {
        case .draft: return "Open draft"
        case .page: return "Open page"
        case .folder: return "Show folder"
        }
    }

    /// The owner's click on a held open (B1, case 3): only here does Mail, the browser or Finder come to the front.
    static func perform(_ open: TaskHeldOpen) {
        switch open {
        case .draft:
            guard let mail = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.mail") else { return }
            NSWorkspace.shared.openApplication(at: mail, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        case .page(let url):
            guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return }
            NSWorkspace.shared.open(url)
        case .folder(let url):
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func word(_ phase: TaskTray.Phase) -> String {
        switch phase {
        case .queued: return "Waiting for a free agent"
        case .running: return "Working"
        case .asking: return "Needs you"
        case .done: return "Done"
        case .declined: return "Not done: you said no"
        case .failed: return "Failed"
        case .stopped: return "Stopped"
        }
    }

    /// R22-L: the state pill's label.
    static func pillLabel(_ phase: TaskTray.Phase) -> String {
        switch phase {
        case .queued: return "Queued"
        case .running: return "Running"
        case .asking: return "Needs your answer"
        case .done: return "Done"
        case .failed: return "Fault"
        case .declined: return "Declined"
        case .stopped: return "Stopped"
        }
    }

    /// R22-L: the result card's one reason line, in words (pure): "Done in 2 min 14 s", "Fault: <error text>",
    /// "Declined by you", "Stopped by you", "Stopped at the 10-minute limit". A stop for another reason (a token or
    /// money limit, an ended question) shows its own line; a limit stop never says "by you".
    /// R22-L2: the text under the header on the result card, or nil. A stop shows its partial result with the leading
    /// "Stopped: <reason>. " cut off (the reason line already says it). A fault shows the whole error (raw, monospaced)
    /// only when it is longer than the reason line. Any other phase shows its text as before.
    static func body(phase: TaskTray.Phase, line: String) -> String? {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty || text == word(phase) { return nil }
        switch phase {
        case .stopped:
            guard text.hasPrefix("Stopped: ") else { return text }
            guard let dot = text.range(of: ". ") else { return nil }
            let rest = text[dot.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            return rest.isEmpty ? nil : rest
        case .failed:
            var error = text
            for prefix in ["Failed: ", "Error: "] where error.hasPrefix(prefix) { error = String(error.dropFirst(prefix.count)) }
            return error == AgentPool.firstLine(error) ? nil : error
        default:
            return text
        }
    }

    static func reason(_ job: AgentJobView, phase: TaskTray.Phase) -> String {
        let full = (job.result ?? job.step).trimmingCharacters(in: .whitespacesAndNewlines)
        let first = full.isEmpty ? "" : AgentPool.firstLine(full)
        switch phase {
        case .done:
            guard let started = job.started, let ended = job.ended else { return "Done" }
            let s = max(0, Int(ended.timeIntervalSince(started).rounded()))
            if s < 60 { return "Done in \(s) s" }
            if s < 3600 { return s % 60 == 0 ? "Done in \(s / 60) min" : "Done in \(s / 60) min \(s % 60) s" }
            return "Done in \(s / 3600) h \(s % 3600 / 60) min"
        case .failed:
            var error = first
            for prefix in ["Failed: ", "Error: "] where error.hasPrefix(prefix) { error = String(error.dropFirst(prefix.count)) }
            return error.isEmpty ? "Fault" : "Fault: " + error
        case .declined:
            return "Declined by you"
        case .stopped:
            let low = full.lowercased()
            if let r = low.range(of: #"took over (\d+) (min|s)\b"#, options: .regularExpression) {
                let parts = low[r].split(separator: " ")
                if parts.count >= 4 { return "Stopped at the \(parts[2])-\(parts[3] == "min" ? "minute" : "second") limit" }
            }
            if full.isEmpty || low.contains("you stopped it") || low.hasPrefix("stopped before it started") { return "Stopped by you" }
            return first
        case .queued, .running, .asking:
            return pillLabel(phase)
        }
    }
}

/// Round 20 (A4, F5): Merlin's question waits here with no time limit while the circle exists. The typed words are the
/// owner's own; a choice button sends its label marked as picked from Merlin's choices (model text, never own words).
/// It answers no yes dialog: the reply starts the follow-up run in the same circle (`TaskTray.reply`).
private struct TaskReplyCard: View {
    let item: TaskTray.Item
    @ObservedObject var tray: TaskTray
    @State private var words = ""
    @Environment(\.colorScheme) private var scheme
    /// R22-L2: the ask role colour as text, moved until it holds 4.5:1 on the card.
    private var askText: NSColor { TaskTokenPalette(dark: scheme == .dark).text(.ask) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Merlin asks").font(Font.geist(12, .medium)).foregroundStyle(Color(nsColor: askText))
                Spacer(minLength: 8)
                // R20 B (carry-over): the visible way out; it ends the wait the same as the typed reply "cancel".
                Button { tray.dismissQuestion(item.id) } label: {
                    Text("Dismiss").font(Font.geist(12, .medium)).foregroundStyle(Ink.onVariant)
                }
                .buttonStyle(AgentPressStyle()).focusable(false)
                .help("End Merlin's question")
            }
            Text(item.job.result ?? item.job.step).font(Font.geist(14)).foregroundStyle(Ink.onSurface)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            if let choices = item.job.choices, !choices.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(choices.prefix(AgentRequest.maxChoices).enumerated()), id: \.offset) { _, label in
                        Button { tray.reply(item.id, label, picked: true) } label: {
                            Text(label).font(Font.geist(12, .medium)).lineLimit(1)
                                .padding(.horizontal, 12).padding(.vertical, 4)
                                .background(Ink.high, in: Capsule())
                        }
                        .buttonStyle(AgentPressStyle()).foregroundStyle(Ink.onSurface)
                        .focusable(false)
                    }
                }
            }
            HStack(spacing: 8) {
                TextField("Your reply", text: $words)
                    .textFieldStyle(.roundedBorder).font(Font.geist(12))
                    .onSubmit(send)
                Button(action: send) {
                    Text("Send").font(Font.geist(12, .medium)).padding(.horizontal, 12).padding(.vertical, 4)
                        .background(Ink.high, in: Capsule())
                }
                .buttonStyle(AgentPressStyle()).foregroundStyle(Ink.onSurface)
                .focusable(false)
                .disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .background(Ink.container, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Color(nsColor: TaskTokenPalette(dark: scheme == .dark).role(.ask)), lineWidth: 1)) // R22-L2: the ask role colour
    }

    private func send() {
        let t = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        words = ""
        tray.reply(item.id, t, picked: false)
    }
}

/// The content fades and scales in from 0.96 (Reduce Motion: a fade only; pictures: at once).
private struct TaskArrival: ViewModifier {
    @Binding var shown: Bool
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown || Motion.reduceMotion ? 1 : 0.96)
            .onAppear {
                guard !Motion.still else { shown = true; return }
                withAnimation(Motion.reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.25).delay(0.08)) { shown = true }
            }
    }
}

/// The steps as a timeline, oldest first: a 6 pt dot and a thin line; a finished step has a small check, the current
/// one the arc. A new one slides in 6 pt and the list follows it. R20 B4: after the end they fold into "N steps".
private struct TaskStepsList: View {
    let job: AgentJobView
    let active: Bool
    var folded = false
    let arc: AgentArcModel
    @State private var open = false

    /// The step lines; a question that waits for the owner is in its own card, so not again as the last step.
    private var steps: [String] {
        var all = job.steps ?? (job.step.isEmpty ? [] : [job.step])
        if job.needsAnswer == true, !active, all.last == (job.result ?? job.step) { all.removeLast() }
        return all
    }

    var body: some View {
        let steps = steps
        if folded {
            if !steps.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        if Motion.still || Motion.reduceMotion { open.toggle() } else { withAnimation(.snappy(duration: 0.25)) { open.toggle() } }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                                .rotationEffect(.degrees(open ? 90 : 0))
                            Text(steps.count == 1 ? "1 step" : "\(steps.count) steps").font(Font.geist(12, .medium))
                        }
                        .foregroundStyle(Ink.onVariant).contentShape(Rectangle())
                    }
                    .buttonStyle(AgentPressStyle()).focusable(false)
                    if open { timeline(steps).transition(.opacity) }
                }
            }
        } else {
            ScrollViewReader { reader in
                timeline(steps)
                    .animation(Motion.still ? nil : .snappy(duration: 0.25), value: steps.count)
                    .onChange(of: steps.count) { _, n in
                        guard n > 0 else { return }
                        if Motion.still { reader.scrollTo(n - 1) } else { withAnimation(.snappy(duration: 0.25)) { reader.scrollTo(n - 1) } }
                    }
            }
        }
    }

    private func timeline(_ steps: [String]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, line in
                let current = i == steps.count - 1 && active
                HStack(alignment: .top, spacing: 8) {
                    ZStack {
                        if current {
                            AgentArcView(model: arc, palette: .standard, size: 12)
                        } else if i < steps.count - 1 || job.state == .done || job.needsAnswer == true {
                            Image(systemName: "checkmark").font(.system(size: 7, weight: .bold)).foregroundStyle(Ink.onVariant)
                        } else {
                            Circle().fill(Ink.onVariant).frame(width: 6, height: 6)
                        }
                    }
                    .frame(width: 12, height: 16)
                    Text(line).font(Font.geist(12)).foregroundStyle(current ? Ink.onSurface : Ink.onVariant)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 1).padding(.bottom, i < steps.count - 1 ? 12 : 0)
                }
                .background(alignment: .topLeading) {
                    // The thin line from this step's mark down to the next one.
                    if i < steps.count - 1 {
                        Rectangle().fill(Ink.outline.opacity(0.3)).frame(width: 1)
                            .padding(.top, 17).padding(.bottom, -1).padding(.leading, 5.5)
                    }
                }
                .transition(Motion.reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6)))
                .id(i)
            }
        }
    }
}

/// The held question of this job: a copy of the old window's card (the same fields, the same fixed labels, No first,
/// the countdown only while it waits). Neither button takes the keyboard focus, and neither has a key.
private struct TaskHeldCard: View {
    @ObservedObject var bots: AgentBots
    let job: AgentJobView
    let botID: UUID

    var body: some View {
        if let m = bots.chats[botID]?.first(where: { $0.jobID == job.id && $0.approval != nil && $0.approval?.outcome == nil
                                                   && bots.isLive($0.id) }),
           let a = m.approval {
            card(m, a)
        }
    }

    private func card(_ m: AgentMessage, _ a: AgentApproval) -> some View {
        let live = bots.isLive(m.id) && a.outcome == nil
        let bot = bots.bots.first { $0.id == botID }
        return HStack(alignment: .top, spacing: 10) {
            if let bot { AgentMark(bot: bot, job: nil, size: 24).padding(.top, 2) }
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: live ? "hand.raised.fill" : "xmark").font(.system(size: 10, weight: .semibold))
                    Text(live ? "Waiting for your yes" : "Expired").font(Font.geist(11, .medium))
                    Spacer(minLength: 8)
                    if live {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            let left = max(0, Int(a.deadline.timeIntervalSince(ctx.date).rounded(.up)))
                            Text(String(format: "%d:%02d left", left / 60, left % 60))
                                .font(Font.geist(11).monospacedDigit())
                                .contentTransition(.numericText())
                        }
                    }
                }
                .foregroundStyle(live ? Color.orange : Ink.onVariant)
                Text(a.title).font(Font.geist(14, .semibold)).foregroundStyle(live ? Ink.onSurface : Ink.onVariant)
                    .fixedSize(horizontal: false, vertical: true)
                if !a.detail.isEmpty {
                    // While it waits, all of it shows (the yes covers exactly what is here).
                    Text(a.detail).font(Font.geist(12.5)).lineSpacing(1.5).foregroundStyle(Ink.onVariant)
                        .lineLimit(live ? nil : 3).fixedSize(horizontal: false, vertical: live).textSelection(.enabled)
                }
                if live, let more = a.details, !more.isEmpty {
                    ScrollView {
                        Text(more).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Ink.onSurface)
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(8)
                    }
                    .frame(maxHeight: 180)
                    .background(Ink.high.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                if let w = a.warning, live { Text(w).font(Font.geist(11.5)).foregroundStyle(Color.orange) }
                if let r = a.rule { AgentRuleTag(text: r) }
                if live {
                    HStack(spacing: 8) {
                        // No key answers it: only a click (like the dialog, where no key can say yes).
                        Button { bots.answer(m.id, yes: false) } label: {
                            Text("Don't allow").font(Font.geist(12.5, .medium)).padding(.horizontal, 12).padding(.vertical, 5)
                                .background(Ink.high, in: Capsule())
                        }
                        .buttonStyle(AgentPressStyle()).foregroundStyle(Ink.onSurface)
                        .focusable(false)
                        Button { bots.answer(m.id, yes: true) } label: {
                            Text("Allow").font(Font.geist(12.5, .semibold)).padding(.horizontal, 14).padding(.vertical, 5)
                                .background(Ink.accent, in: Capsule())
                        }
                        .buttonStyle(AgentPressStyle()).foregroundStyle(Ink.onAccent)
                        .focusable(false)
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 13).padding(.vertical, 11)
            .background(Ink.container, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(live ? Color.orange.opacity(0.5) : Ink.outline.opacity(0.14), lineWidth: 1))
            .frame(maxWidth: 540, alignment: .leading)
            .animation(AgentMotion.arriveOrFade, value: live)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(live ? "Waiting for your yes" : "Expired"): \(a.title)")
    }
}

/// "Routines (n)" in a task's window: the list folds open.
private struct TaskRoutinesDisclosure: View {
    @ObservedObject var schedules: AgentScheduleStore
    @State private var open = false

    var body: some View {
        if !schedules.schedules.isEmpty {
            DisclosureGroup(isExpanded: $open) {
                TaskRoutinesList(schedules: schedules).padding(.top, 6)
            } label: {
                Text("Routines (\(schedules.schedules.count))").font(Font.geist(12, .medium)).foregroundStyle(Ink.onSurface)
            }
        }
    }
}

/// The routines-only window (the strip's pill): every routine, with Cancel.
struct TaskRoutinesView: View {
    @ObservedObject var schedules: AgentScheduleStore
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Routines").font(Font.geist(16, .semibold)).foregroundStyle(Ink.onSurface)
            ScrollView { TaskRoutinesList(schedules: schedules) }
            Text("No routine runs from 04:00 to 12:00.").font(Font.geist(10.5)).foregroundStyle(Ink.onVariant)
        }
        .padding(.horizontal, 20).padding(.top, 34).padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Ink.lowest)
        .modifier(TaskArrival(shown: $shown))
    }
}

/// Each routine: its task, when, and Cancel (or Remove when it no longer runs). Cancel is the store's own cancel by id.
private struct TaskRoutinesList: View {
    @ObservedObject var schedules: AgentScheduleStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if schedules.schedules.isEmpty {
                Text("No routines.").font(Font.geist(12)).foregroundStyle(Ink.onVariant)
            }
            ForEach(schedules.schedules) { s in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .top, spacing: 8) {
                        Text(s.task).font(Font.geist(12, .medium)).foregroundStyle(s.active ? Ink.onSurface : Ink.onVariant)
                            .lineLimit(2).help(s.task)
                        Spacer(minLength: 4)
                        Button { withAnimation(AgentMotion.arriveOrFade) { _ = schedules.cancel(s.id) } } label: {
                            Text(s.active ? "Cancel" : "Remove").font(Font.geist(12, .medium)).padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Ink.high, in: Capsule())
                        }
                        .buttonStyle(AgentPressStyle()).foregroundStyle(Ink.onSurface)
                        .focusable(false)
                        .help(s.active ? "Stop this routine" : "Remove it from the list")
                    }
                    Text(s.when.label()).font(Font.geist(12)).foregroundStyle(Ink.onVariant).lineLimit(2)
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Ink.high.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }
}

// MARK: - Round 20 (B4): pictures of the work window with a fixture task (no model, no send, no store)

extension TaskWorkView {
    /// `--taskshots <dir>`: the work window for a fixture task in three states (running, needs you, done), light, at
    /// the window's size. The tray is a fresh one with no source: nothing reads or writes Merlin's data.
    @MainActor static func renderShots(to dir: URL) {
        Motion.still = true // every effect at its final frame: the picture never waits for a clock
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tray = TaskTray(source: nil)
        let task = "Find the cheapest train to Leeds on Friday and draft an email to probe@example.com"
        let steps = ["Searching the web for Friday trains to Leeds", "Reading the timetable page", "Comparing the fares"]
        let running = tray.beginRun(task: task, stop: {})
        steps.forEach { tray.runStep(running, $0) }
        let asking = tray.beginRun(task: task, stop: {})
        steps.prefix(2).forEach { tray.runStep(asking, $0) }
        tray.endRun(asking, .asking("Which train time suits you on Friday?", ["07:10", "09:40", "12:05"]))
        let done = tray.beginRun(task: task, stop: {})
        (steps + ["Writing the draft in Mail"]).forEach { tray.runStep(done, $0) }
        tray.runHeld(done, .draft)
        tray.runHeld(done, .page(URL(string: "https://example.com/trains")!))
        tray.endRun(done, .done("Done: The 09:40 train is the cheapest at 34 pounds. The draft to probe@example.com is in Mail, not sent."))
        for (name, id) in [("running", running), ("needs-you", asking), ("done", done)] {
            let size = TaskWorkWindow.size
            let host = NSHostingView(rootView: TaskWorkView(id: id, tray: tray, bots: nil)
                .frame(width: size.width, height: size.height))
            host.frame = NSRect(origin: .zero, size: size)
            host.appearance = NSAppearance(named: .aqua)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = host.appearance
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            let out = dir.appendingPathComponent("work-window-\(name).png")
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: out)
            }
            print("TASKSHOT \(out.path)")
        }
        renderTokenShots(to: dir) // R22-L: the token sheet (light, dark) and the four ends of the work window
    }
}
