import SwiftUI

final class AskModel: ObservableObject {
    struct Turn: Identifiable {
        let id = UUID()
        var question: String
        var answer = ""
        var done = false
        var isError = false
        /// What went with the question, for its bubble: small pictures and file names. (The saved chat keeps only the words.)
        var added: [Added] = []
        /// The end of `question` that says the same in words. The bubble leaves it out when it shows `added`.
        var suffix = ""

        struct Added: Identifiable {
            let id = UUID()
            var name: String?
            var thumb: NSImage?
        }

        /// The words in the bubble.
        var asked: String { added.isEmpty ? question : String(question.dropLast(suffix.count)) }
    }

    let selection: Selection
    /// Text, code, a link or maths: worked out once, for the icon beside the quote.
    let selectionKind: SelectionKind
    /// e.g. "Sonnet · web search on · sees your screen": what this agent can use.
    @Published var footnote: String
    /// Decoded once (the view re-renders every frame while text flows in).
    let snipImage: NSImage?

    @Published var turns: [Turn] = []
    @Published var draft = ""
    @Published var isStreaming = false
    /// Live activity while working, e.g. "Searching “swift 6.4 release”".
    @Published var status: String?
    /// Set when the session can't continue (CLI missing, process died).
    @Published var fatal: String?
    /// Bumped to put the cursor back in the question field (e.g. after re-expanding).
    @Published var focusToken = 0
    /// The chat has a size set by hand (or fills the screen): it takes the window's size, and only the answer area scrolls.
    @Published var isManualSize = false
    /// The chat fills the screen (the ⤢ button's state).
    @Published var isFilled = false
    /// The chat's name and sector, from Claude's hidden <meta> line (nil until the first answer arrives).
    @Published var autoTitle: String?
    @Published var sector: String?
    /// Answers kept in the library.
    @Published var keptTurns: Set<UUID> = []
    /// Showing the two Summarize choices in place of the quick questions.
    @Published var choosingSummary = false
    /// Learn mode, for this chat: Merlin's answers mark the few words that carry the key ideas. Off unless the panel turns it on.
    @Published var learnMode = false
    /// This chat sends a screenshot, so Summarize works even with nothing highlighted.
    var seesScreen = false
    /// The first answer named the chat (title and sector).
    var onMeta: (() -> Void)?
    /// A turn finished printing (its text is complete): time to save the chat.
    var onTurnComplete: (() -> Void)?
    var onKeep: ((_ turn: UUID) -> Void)?
    /// Starred from this window (it's applied when the chat is first saved, if that hasn't happened yet).
    @Published var starred = false
    /// Something added for the next question: a screenshot (double-tap Shift), or a photo or file from this Mac.
    struct Attachment: Identifiable {
        let id = UUID()
        /// JPEGs. A file of words has none; a scanned PDF has one for each page.
        let images: [Data]
        let thumb: NSImage?
        /// The file's name. Nil: a screenshot.
        var name: String?
        /// The words of a file.
        var text: String?
        /// The Library item it came from (the shelf beside a full-screen chat).
        var item: UUID?

        init(images: [Data], thumb: NSImage?, name: String? = nil, text: String? = nil) {
            self.images = images
            self.thumb = thumb
            self.name = name
            self.text = text
        }

        init(data: Data, thumb: NSImage?) { self.init(images: [data], thumb: thumb) }
    }
    @Published var attachments: [Attachment] = []
    static let maxAttachments = 3
    var onAttachScreenshot: (() -> Void)?
    var onAttachFile: (() -> Void)?
    /// A click on an item in the shelf: add it to the question, or take it off again.
    var onPickItem: ((ItemRef) -> Void)?
    /// Library items that went with a question: Claude has them, so they are not sent twice.
    @Published var sentItems: Set<UUID> = []
    /// The shelf's search has the cursor (Esc then goes back to the question, and does not close the chat).
    @Published var searchingShelf = false
    /// A picture from the source panel, shown large over the chat.
    @Published var zoomed: NSImage?
    /// Asks where to save a picture from an answer.
    var onSavePicture: ((NSImage, String) -> Void)?
    /// Files or Library items still being read for the next question. Return waits for them, so a question never leaves without them.
    @Published private(set) var loading = 0
    private(set) var submitWhenLoaded = false
    /// For tests and pictures: the shelf shows this library, not yours.
    var shelfLibrary: Library?
    var onToggleStar: (() -> Void)?
    var onAsk: ((_ prompt: String) -> Void)?
    /// The Learn toggle was used: remember it for the next chat.
    var onLearnChange: ((Bool) -> Void)?
    var onClose: (() -> Void)?
    var onMinimize: (() -> Void)?
    var onToggleSize: (() -> Void)?
    /// A click on empty header space (the controller fills the screen when it was the second click of a double-click).
    var onHeaderTap: (() -> Void)?
    var onActivity: (() -> Void)?
    var onHeight: ((CGFloat) -> Void)?

    /// Minimized agents skip the typewriter and take text as it comes.
    var instantText = false {
        didSet { if instantText { drainAll() } }
    }

    // Typewriter: Claude's text arrives in bursts; we reveal it at a steady 60 fps.
    private var pending = ""
    private var finishWhenDrained = false
    private var drainTimer: Timer?

    init(selection: Selection, footnote: String) {
        self.selection = selection
        self.selectionKind = SelectionKind.of(selection.text)
        self.footnote = footnote
        self.snipImage = selection.regionImage.flatMap { NSImage(data: $0) }
    }

    var canSubmit: Bool { !isStreaming && fatal == nil }
    var canMinimize: Bool { fatal == nil }

    /// The small grey line under the popup's title.
    var statusLine: String {
        if fatal != nil { return "Stopped" }
        if isStreaming {
            if let status { return status.hasSuffix("…") ? status : status + "…" }
            return (turns.last?.answer.isEmpty ?? true) ? "Thinking…" : "Answering…"
        }
        if loading > 0 { return "Adding…" }
        return turns.last?.isError == true ? "Something went wrong" : "Ready"
    }

    /// The width carried over from the last hand resize (`ChatStartSize`). Nil: the default width.
    var startWidth: CGFloat?
    var width: CGFloat { startWidth ?? AskPanelController.width }
    var maxThreadHeight: CGFloat { 360 }

    var canGoDeeper: Bool {
        guard let last = turns.last else { return false }
        return last.done && !last.isError && !isStreaming && last.question != Self.deeperLabel
    }

    /// Learn mode can be switched at any point in a chat.
    var canToggleLearn: Bool { true }

    /// Whether this chat's answers should carry highlighted key words (Learn mode on).
    var learnApplies: Bool { learnMode && canToggleLearn }

    /// The Learn switch at the top of the chat. Later chats start from this choice. It changes what the model is asked for
    /// from the next question on, so answers already given keep what they have.
    func toggleLearn() {
        guard canToggleLearn else { return }
        withAnimation(Motion.animation(Motion.functional)) { learnMode.toggle() }
        onLearnChange?(learnMode)
    }

    static let deeperLabel = "Go deeper"
    static let screenshotSuffix = " · with screenshot"

    /// The newest answer is finished and has something worth keeping.
    var canKeep: Bool {
        guard let last = turns.last else { return false }
        return last.done && !last.isError && !last.answer.isEmpty && !isStreaming && fatal == nil
    }

    var newestIsKept: Bool { turns.last.map { keptTurns.contains($0.id) } ?? false }

    func keepNewest() {
        guard canKeep, let last = turns.last, !keptTurns.contains(last.id) else { return }
        withAnimation(Motion.animation(Motion.functional)) { keptTurns.insert(last.id) }
        onKeep?(last.id)
    }

    /// The questions and answers so far, without the newest question (it's the one being asked now).
    /// Old blocks become plain words so they read well in a prompt.
    func earlierExchanges(excludingNewest: Bool = true) -> [(question: String, answer: String)] {
        let past = excludingNewest ? Array(turns.dropLast()) : turns
        let done = past.filter { $0.done && !$0.isError }
        // The newest picture goes along as its code, so "make the hat red" still works; older ones by name.
        let drawn = done.last { t in t.answer.count < Prompts.maxPicture && Drawing.parts(t.answer).contains { if case .picture = $0 { return true }; return false } }?.id
        return done.map { ($0.question, Answer.plainText($0.answer, keepPictures: $0.id == drawn)) }
    }

    func beginLoading() { loading += 1 }

    /// Call it after the thing that was read is added. `ok` false: it couldn't be read, so a waiting question stays put for you to decide.
    func endLoading(ok: Bool) {
        loading = max(0, loading - 1)
        if !ok { submitWhenLoaded = false }
        guard loading == 0, submitWhenLoaded else { return }
        submitWhenLoaded = false
        submit()
    }

    /// The question changed while it waited: it goes when you press Return again.
    func draftChanged() { submitWhenLoaded = false }

    func submit() {
        guard canSubmit else { return }
        guard loading == 0 else {
            submitWhenLoaded = true
            return
        }
        let q = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty, !attachments.isEmpty {
            let about = attachments.contains { $0.name != nil } ? Prompts.aboutFile : Prompts.aboutScreenshot
            ask(display: about, prompt: about)
        } else if q.isEmpty {
            guard turns.isEmpty else { return }
            ask(display: Prompts.emptySubmit, prompt: Prompts.emptySubmit)
        } else {
            draft = ""
            ask(display: q, prompt: q)
        }
    }

    func ask(display: String, prompt: String) {
        guard canSubmit else { return }
        let suffix = FileAttach.suffix(attachments)
        sentItems.formUnion(attachments.compactMap(\.item))
        let added = attachments.map { Turn.Added(name: $0.name, thumb: $0.thumb) }
        withAnimation(Motion.animation(Motion.functional)) {
            turns.append(Turn(question: display + suffix, added: added, suffix: suffix))
            isStreaming = true
            status = nil
        }
        onAsk?(prompt)
    }

    /// For `--voicedemo`: a finished turn without calling Claude.
    func debugInject(question: String, answer: String) {
        turns.append(Turn(question: question, answer: answer, done: true))
    }

    func goDeeper() { ask(display: Self.deeperLabel, prompt: Prompts.deeper) }

    func summarize(_ kind: Prompts.Summary) {
        choosingSummary = false
        ask(display: kind.display, prompt: kind.prompt)
    }

    func append(_ text: String) {
        guard !turns.isEmpty, !text.isEmpty else { return }
        if status != nil {
            withAnimation(Motion.animation(Motion.small)) { status = nil }
        }
        pending += text
        if instantText { drainAll() } else { startDrain() }
    }

    /// A tool started: anything written so far was narration ("Let me look that up…").
    func toolActivity(_ label: String) {
        pending = ""
        withAnimation(Motion.animation(Motion.functional)) {
            if let i = turns.indices.last, !turns[i].done { turns[i].answer = "" }
            status = label
        }
    }

    func finishTurn() {
        finishWhenDrained = true
        if pending.isEmpty || instantText { drainAll() }
    }

    func fail(_ message: String, sessionDead: Bool) {
        finishWhenDrained = false
        flushPending()
        withAnimation(Motion.animation(Motion.functional)) {
            isStreaming = false
            status = nil
            if let i = turns.indices.last {
                let partial = turns[i].answer
                turns[i].answer = partial.isEmpty ? message : partial + "\n\n" + message
                turns[i].isError = true
                turns[i].done = true
            }
            if sessionDead { fatal = turns.isEmpty ? message : "Close this and select the text again to retry." }
        }
    }

    func stopAnimations() {
        drainTimer?.invalidate()
        drainTimer = nil
    }

    private func startDrain() {
        guard drainTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.drainTick() }
        RunLoop.main.add(timer, forMode: .common)
        drainTimer = timer
    }

    private func drainTick() {
        guard let i = turns.indices.last, !pending.isEmpty else {
            stopAnimations()
            if finishWhenDrained { completeTurn() }
            return
        }
        // A steady flow that speeds up when Claude is far ahead, so we never lag behind much.
        let n = max(2, pending.count / 12)
        let chunk = String(pending.prefix(n))
        pending.removeFirst(chunk.count)
        turns[i].answer += chunk
    }

    private func flushPending() {
        stopAnimations()
        if let i = turns.indices.last, !pending.isEmpty { turns[i].answer += pending }
        pending = ""
    }

    private func drainAll() {
        flushPending()
        if finishWhenDrained { completeTurn() }
    }

    private func completeTurn() {
        finishWhenDrained = false
        guard let i = turns.indices.last else { return }
        // The hidden <meta> line names and files the chat. It comes off.
        let meta = Answer.meta(in: turns[i].answer)
        withAnimation(Motion.animation(Motion.functional)) {
            turns[i].answer = Answer.withoutMeta(turns[i].answer)
            turns[i].done = true
            isStreaming = false
            status = nil
        }
        if let meta, autoTitle == nil {
            autoTitle = meta.title
            sector = Sector.normalize(meta.sector, known: Library.shared.allSectors)
            onMeta?()
        }
        onTurnComplete?()
    }
}

// MARK: - Views

private let accent = Theme.accent.color
private let wash = Theme.accentWash.color
private let raised = Theme.surfaceRaised.color
private let hair = Theme.hairline.color
private let hairStrong = Theme.hairlineStrong.color
private let inkColor = Theme.ink.color
private let inkSecondary = Theme.inkSecondary.color
private let inkTertiary = Theme.inkTertiary.color
private let accentText = Theme.accentText.color

/// How much room the chat's header takes, from the chat's width: tight in the small card, and more air (and larger
/// buttons) as the chat gets wider. Pure.
struct HeaderSpace: Equatable {
    /// Between the buttons.
    let gap: CGFloat
    /// A button's side, and the Learn switch's height.
    let button: CGFloat
    /// From the chat's left and right edges to the header.
    let edge: CGFloat
    /// From the chat's top edge to the header.
    let top: CGFloat
    /// The header's type and symbols, against the small card's.
    var type: CGFloat { 1 + (button - 24) / 8 * 0.2 }

    /// The small card's sizes up to here.
    static let growsFrom: CGFloat = 560
    static let fullAt: CGFloat = 1440

    init(width: CGFloat) {
        let t = max(0, (width - Self.growsFrom) / (Self.fullAt - Self.growsFrom))
        func grow(_ from: CGFloat, _ to: CGFloat, most: CGFloat) -> CGFloat { min(most, (from + (to - from) * t).rounded()) }
        gap = grow(5, 16, most: 22) // still grows on a screen wider than a laptop's
        edge = grow(14, 30, most: 40)
        button = grow(24, 32, most: 32)
        top = grow(13, 20, most: 20) // with the button, inside the strip that moves the window (`PanelResize.header`)
    }
}

struct AskView: View {
    @ObservedObject var model: AskModel
    @FocusState private var fieldFocused: Bool
    @FocusState private var shelfFocused: Bool
    @State private var threadHeight: CGFloat = 0
    /// How tall the answer area shows (a size set by hand gives it all the room left).
    @State private var threadViewport: CGFloat = 0
    /// Taller than this, the answer area scrolls (and follows the newest line).
    private var scrollLimit: CGFloat { model.isManualSize ? threadViewport : model.maxThreadHeight }
    @State private var cardWidth: CGFloat = 0
    /// Filling the screen (or dragged nearly that wide): laid out like a messages window, with both sides in bubbles, in a
    /// column narrow enough to read.
    private var isWide: Bool { model.isFilled || (model.isManualSize && cardWidth >= Self.wideFrom) }
    static let wideFrom: CGFloat = 820
    static let columnWidth: CGFloat = 760
    private var space: HeaderSpace { HeaderSpace(width: cardWidth) }
    /// The panels beside the messages. Nil: no room for them.
    private var sides: SideSpace? { isWide ? SideSpace(width: cardWidth) : nil }
    private var column: ReadingColumn { ReadingColumn(on: isWide, width: sides?.column ?? Self.columnWidth) }

    var body: some View {
        VStack(alignment: .leading, spacing: isWide ? 20 : 10) {
            header.padding(.horizontal, isWide ? space.edge - 14 : 0) // in a narrower chat it lines up with the text below
            if sides == nil { sourceRow.modifier(column) } // else the panel on the right shows it whole
            if !model.turns.isEmpty {
                thread
            } else if isWide {
                Spacer(minLength: 0) // the question field stays at the bottom, where it will be for the whole chat
            }
            if let fatal = model.fatal {
                Text(fatal)
                    .font(.geist(12))
                    .foregroundStyle(Theme.inkSecondary.color)
                    .fixedSize(horizontal: false, vertical: true)
                    .modifier(column)
                    .transition(.opacity)
            } else {
                if model.turns.isEmpty && model.choosingSummary {
                    chips.modifier(column).transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
                }
                inputRow.modifier(column)
            }
        }
        .overlay { if let sides { sidePanels(sides).transition(.opacity) } }
        .padding(.horizontal, 14)
        .padding(.top, space.top)
        .padding(.bottom, isWide ? 28 : 12)
        .foregroundStyle(inkColor)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { cardWidth = $0 }
        // Auto size: the chat's own width, and as tall as its content. A size set by hand: the window's size.
        .frame(width: model.isManualSize ? nil : model.width, alignment: .leading)
        .frame(maxWidth: model.isManualSize ? .infinity : nil, maxHeight: model.isManualSize ? .infinity : nil, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: !model.isManualSize)
        .background(GeometryReader { g in
            Color.clear.preference(key: PanelHeightKey.self, value: g.size.height)
        })
        .onPreferenceChange(PanelHeightKey.self) { h in model.onHeight?(h) }
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top) // while the panel grows, clip the bottom, not both ends
        .background(RoundedRectangle(cornerRadius: AskPanelController.cornerRadius, style: .continuous).fill(Theme.card.color))
        .overlay(RoundedRectangle(cornerRadius: AskPanelController.cornerRadius, style: .continuous)
            .strokeBorder(Theme.cardBorder.color, lineWidth: 1))
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { fieldFocused = true }
        }
        .onChange(of: model.draft) {
            model.draftChanged()
            model.onActivity?()
        }
        .onChange(of: model.focusToken) {
            shelfFocused = false // said outright: a stopped chat has no question field to take the cursor
            fieldFocused = true
        }
        .onChange(of: model.isStreaming) {
            if !model.isStreaming, !shelfFocused { fieldFocused = true } // an answer that ends doesn't take the cursor out of a search
        }
        .onChange(of: shelfFocused) { model.searchingShelf = shelfFocused }
        .onChange(of: sides == nil) {
            guard sides == nil else { return }
            model.zoomed = nil
            model.searchingShelf = false
            fieldFocused = true
        }
        .environment(\.colorScheme, .dark) // the card is dark in light mode too (maths and tables follow this)
        .environment(\.onCard, true)
        .environment(\.pictureActions, pictureActions)
    }

    private var pictureActions: PictureActions {
        var out = PictureActions()
        // Shown large over the whole chat: only the wide chat has the room (in the small one it is as wide as the card already).
        if sides != nil { out.zoom = { image in withAnimation(Motion.animation(Motion.small)) { model.zoomed = image } } }
        if let save = model.onSavePicture { out.save = save }
        return out
    }

    /// Your Library on the left and the source on the right, under the header. They lie beside the messages, so the messages
    /// and the question field stay the same views (and keep the cursor) when the panels come and go.
    private func sidePanels(_ sides: SideSpace) -> some View {
        ZStack {
            HStack(spacing: 0) {
                LibraryShelf(library: model.shelfLibrary ?? .shared, waiting: Set(model.attachments.compactMap(\.item)), sent: model.sentItems,
                             focus: $shelfFocused) { model.onPickItem?($0) }
                    .equatable()
                    .frame(width: sides.panel)
                Spacer(minLength: 0)
                SourcePanel(text: model.selection.text, kind: model.selectionKind, app: model.selection.appName, snip: model.snipImage,
                            files: model.turns.flatMap(\.added)) { image in
                    withAnimation(Motion.animation(Motion.small)) { model.zoomed = image }
                }
                .equatable()
                .frame(width: sides.panel)
            }
            if let image = model.zoomed {
                ZoomedPicture(image: image) { withAnimation(Motion.animation(Motion.small)) { model.zoomed = nil } }
                    .transition(.opacity)
            }
        }
        .padding(.top, space.button + 20)
        .padding(.horizontal, space.edge - 14)
    }

    /// What the chat is about, under the header: a snip or the selected passage. A blank chat shows nothing.
    @ViewBuilder
    private var sourceRow: some View {
        if model.snipImage != nil || !model.selection.isBlank {
            source
        }
    }

    @ViewBuilder
    private var source: some View {
        if let image = model.snipImage {
            // One object: the picture and its label share a box and a centre line. The picture keeps its own shape (within
            // reason), so the words in it are not cut off at the sides.
            let aspect = image.size.height > 0 ? image.size.width / image.size.height : 1
            HStack(spacing: 10) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: min(max(36 * aspect, 36), 108), height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                Text("Snip · \(model.selection.appName)")
                    .mLabelStyle()
                    .foregroundStyle(inkSecondary)
                    .lineLimit(1)
            }
            .padding(6).padding(.trailing, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.cardFill.color))
            .accessibilityElement(children: .combine)
        } else {
            // The selected passage: what it is (icon and word), then the words themselves behind a thin bar.
            QuoteMark(text: model.selection.text, label: "\(model.selectionKind.title) · \(model.selection.appName)",
                      icon: model.selectionKind.symbol, gap: isWide ? 8 : 4)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .center, spacing: space.gap) {
                // Spark and title. Not clickable, so this part of the header drags the chat.
                HStack(spacing: 8) {
                    SparkMark(busy: model.isStreaming)
                    Text("Merlin") // fixed: a chat's name does not fit beside the pills (the sidebar and Library show it)
                        .font(.geist(14 * space.type, .bold))
                        .lineLimit(1)
                    if isWide { statusText } // one line with the title, level with the buttons
                }
                .allowsHitTesting(false)
                Spacer(minLength: 0)
                headerPills
            }
            // The status line has the whole width under them, so a search can be read.
            if !isWide { statusText.padding(.leading, 26).allowsHitTesting(false) }
        }
        // Empty header space: a double-click fills the screen (the controls above it keep their own clicks).
        // A plain button, not a tap gesture: the window replays a header click to the view (see `ChatPanel.sendEvent`),
        // and a button answers a replayed click where a tap gesture does not.
        .background(Button(action: { model.onHeaderTap?() }) { Color.clear.contentShape(Rectangle()) }
            .buttonStyle(.plain).focusable(false).accessibilityHidden(true))
    }

    private var statusText: some View {
        Text(model.statusLine)
            .font(.geist(12 * space.type))
            .foregroundStyle(inkSecondary)
            .lineLimit(1)
            .contentTransition(.opacity)
            .animation(Motion.animation(Motion.small), value: model.statusLine)
    }

    private var headerPills: some View {
        HStack(spacing: space.gap) {
            if model.canToggleLearn { learnSwitch }
            // One star: it stars the chat and keeps the newest answer (`ChatStar`).
            let star = ChatStar.state(saveHistory: Settings.shared.saveHistory, starred: model.starred,
                                      canKeep: model.canKeep, newestIsKept: model.newestIsKept)
            if star.shown {
                HeaderButton(symbol: star.filled ? "star.fill" : "star", help: star.help, active: star.filled, size: space.button) {
                    if star.keeps { model.keepNewest() }
                    if star.togglesChat { model.onToggleStar?() }
                }
                .disabled(!star.keeps && !star.togglesChat)
                .accessibilityLabel(star.help)
            }
            HeaderButton(symbol: model.isFilled ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                         help: model.isFilled ? "Back to its size" : "Fill the screen", size: space.button) {
                model.onToggleSize?()
            }
            if model.canMinimize {
                HeaderButton(symbol: "sidebar.right", help: "Put away in the sidebar (keeps working)", size: space.button) {
                    model.onMinimize?()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
            // Closing ends the chat. It stays in the Library (⌘⇧L) unless history is off, or "Delete chat when I close it" is on (then it goes to the Bin).
            HeaderButton(symbol: "xmark", help: Settings.shared.saveHistory
                         ? (Settings.shared.deleteChatOnClose
                            ? "Close this chat (it moves to the Bin, unless it's starred)"
                            : "Close this chat (it stays in your Library, \(KeybindStore.shared.current.chord(.history).display))")
                         : "Close this chat (history is off, so it won't be kept)", size: space.button) {
                model.onClose?()
            }
        }
    }

    private var thread: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: isWide ? 32 : 20) {
                    ForEach(model.turns) { turn in
                        TurnView(turn: turn, bubbles: isWide, waiting: turn.id == model.turns.last?.id ? model.statusLine : "")
                            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 10)),
                                                    removal: .opacity))
                    }
                    if model.canGoDeeper || model.canKeep {
                        HStack(spacing: isWide ? 28 : 16) {
                            if model.canGoDeeper {
                                Button { model.goDeeper() } label: {
                                    Label("Go deeper", systemImage: "arrow.down.right")
                                }
                                .buttonStyle(GhostStyle())
                            }
                            if model.canKeep {
                                Button { model.keepNewest() } label: {
                                    Label(model.newestIsKept ? "Kept" : "Keep",
                                          systemImage: model.newestIsKept ? "bookmark.fill" : "bookmark")
                                }
                                .buttonStyle(GhostStyle())
                                .disabled(model.newestIsKept)
                                .help("Save this answer to your library")
                            }
                        }
                        .padding(.leading, isWide ? 18 : 0) // under the words of the bubble, not under its edge
                        .padding(.top, isWide ? -16 : -8) // it belongs to the answer above it
                        .transition(.opacity.combined(with: .offset(y: 6)))
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(column)
                .background(GeometryReader { g in
                    Color.clear.preference(key: ThreadHeightKey.self, value: g.size.height)
                })
            }
            // Auto size: as tall as the answer, up to a cap. A size set by hand: whatever room the window leaves.
            .frame(height: model.isManualSize ? nil : min(max(threadHeight, 24), model.maxThreadHeight))
            .frame(minHeight: model.isManualSize ? 24 : nil, maxHeight: model.isManualSize ? .infinity : nil)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { threadViewport = $0 }
            // Between the panels, so its scroll bar is not under one of them.
            .padding(.horizontal, sides.map { space.edge - 14 + $0.panel + SideSpace.gap / 2 } ?? 0)
            .onPreferenceChange(ThreadHeightKey.self) { threadHeight = $0 }
            .onChange(of: threadHeight) {
                // Only fires when a new line starts, so this glides instead of jittering per letter.
                guard threadHeight > scrollLimit else { return }
                scrollToBottom(proxy)
            }
            .onChange(of: model.canGoDeeper) {
                if model.canGoDeeper && threadHeight > scrollLimit {
                    scrollToBottom(proxy, after: 0.2)
                }
            }
        }
    }

    /// Deferred so rows that are still animating in (like Go deeper) count toward the bottom.
    private func scrollToBottom(_ proxy: ScrollViewProxy, after delay: Double = 0) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            proxy.scrollTo("bottom", anchor: .bottom) // pinned, flat: no animation while the answer streams
        }
    }


    private var chips: some View {
        summaryChoices
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 10)), removal: .opacity))
    }

    /// After tapping Summarize: how to summarize it.
    private var summaryChoices: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Button {
                    withAnimation(Motion.animation(Motion.functional)) { model.choosingSummary = false }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.mLabel.weight(.semibold))
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.inkSecondary.color)
                .help("Back")
                Text(model.selection.isBlank ? "Summarize what's on your screen by its…" : "Summarize it by its…")
                    .mLabelStyle()
            }
            FlowLayout(spacing: 6) {
                ForEach(Array(Prompts.Summary.allCases.enumerated()), id: \.element) { index, kind in
                    Button { model.summarize(kind) } label: {
                        Label(kind.title, systemImage: kind.symbol)
                    }
                    .buttonStyle(ChipStyle())
                }
            }
        }
    }

    /// Learn mode as a small pill beside the header buttons: outlined when off, filled white when on.
    private var learnSwitch: some View {
        let on = model.learnMode
        return Button { model.toggleLearn() } label: {
            Text("Learn")
                .font(.geist(11.5 * space.type, .medium))
                .fixedSize()
                .foregroundStyle(on ? Theme.cardSolid.color : inkSecondary)
                .padding(.horizontal, 9 + (space.button - 24) * 0.75)
                .frame(height: space.button)
                .background(Capsule(style: .circular).fill(on ? inkColor : Color.clear))
                .overlay(Capsule(style: .circular).strokeBorder(on ? Color.clear : Theme.cardOutline.color, lineWidth: 1))
                .animation(Motion.still ? nil : Motion.animation(Motion.snappy), value: on)
                .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(PressStyle())
        .help(on ? "Learn mode is on: answers explain more, in simpler steps, and highlight the key words to remember. Click to turn it off."
                 : "Turn on Learn mode: answers explain more, in simpler steps, and highlight the key words to remember.")
        .accessibilityLabel("Learn mode")
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }

    private var placeholder: String {
        switch model.turns.count {
        case 0:
            if model.selection.isBlank { return "Ask anything…" }
            return model.snipImage == nil ? "What's confusing about this?" : "What do you want to know about this?"
        case 1...3: return "Ask a follow-up…"
        default: return "Still stuck? This might deserve your main chat."
        }
    }

    private var inputRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !model.attachments.isEmpty { attachmentStrip }
            inputField
        }
    }

    /// What waits to go with the next question.
    private var attachmentStrip: some View {
        HStack(spacing: 10) {
            ForEach(model.attachments) { item in
                AttachmentTile(name: item.name, thumb: item.thumb, maxWidth: model.attachments.count > 2 ? 104 : 150)
                    .overlay(alignment: .topTrailing) {
                        Button {
                            withAnimation(Motion.animation(Motion.small)) { model.attachments.removeAll { $0.id == item.id } }
                        } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 14))
                                .foregroundStyle(Theme.ink.color, Theme.canvas.color)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain).offset(x: 5, y: -5)
                        .help("Remove").accessibilityLabel("Remove \(item.name ?? "screenshot")")
                    }
            }
            if model.attachments.count == 1 {
                Text("Goes with your next question")
                    .font(.geist(12, .medium)).foregroundStyle(inkSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 4)
        .transition(.opacity)
    }

    private var inputField: some View {
        HStack(spacing: 8) {
            Menu {
                Button { model.onAttachFile?() } label: { Label("Photo or file…", systemImage: "paperclip") }
                Button { model.onAttachScreenshot?() } label: { Label("Screenshot of my screen", systemImage: "camera.viewfinder") }
            } label: {
                Image(systemName: "plus").font(.system(size: 14, weight: .medium)).foregroundStyle(inkSecondary)
                    .frame(width: 28, height: 28).contentShape(Circle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("Add a photo, a file or a screenshot (tap Shift twice for a screenshot)")
            .accessibilityLabel("Add a photo, file or screenshot")
            TextField(placeholder, text: $model.draft)
                .textFieldStyle(.plain)
                .font(.geist(13))
                .focused($fieldFocused)
                .onSubmit { model.submit() }
            Button { model.submit() } label: {
                SendGlyph(busy: model.isStreaming, canSubmit: model.canSubmit)
            }
            .buttonStyle(PressStyle(scale: 0.92))
            .disabled(!model.canSubmit)
            .help(model.turns.isEmpty ? "Ask (empty = explain simpler)" : "Ask")
        }
        .padding(isWide ? 8 : 5)
        .background(Capsule(style: .circular).fill(Theme.cardFill.color))
        .overlay(Capsule(style: .circular)
            .strokeBorder(fieldFocused ? Theme.cardOutline.color : Theme.cardBorder.color, lineWidth: 1))
        .animation(Motion.animation(Motion.small), value: fieldFocused)
    }
}

/// The selected passage: a 2 pt neutral bar on the left, Geist Italic in secondary ink, and a small sentence-case
/// "Selection · App" label above it. Static: nothing animates on first paint.
struct QuoteMark: View {
    let text: String
    var label: String? = nil
    var lines: Int? = 2
    /// An SF Symbol before the label: what kind of thing was highlighted.
    var icon: String? = nil
    /// Between the label and the words.
    var gap: CGFloat = 4
    @State private var drawn: Bool

    /// `animated: false` draws the bar already in place (the library has no sweep). `lines: nil` shows the whole quote.
    init(text: String, label: String? = nil, animated: Bool = true, lines: Int? = 2, icon: String? = nil, gap: CGFloat = 4) {
        self.icon = icon
        self.gap = gap
        self.text = text
        self.label = label
        self.lines = lines
        _drawn = State(initialValue: true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: gap) {
            if let label {
                HStack(spacing: 5) {
                    if let icon {
                        Image(systemName: icon)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Theme.spark.color)
                            .accessibilityHidden(true) // the label says the kind in words
                    }
                    Text(label)
                        .mLabelStyle()
                        .lineLimit(1)
                }
            }
            Text(text)
                .font(.mQuote)
                .foregroundStyle(Theme.inkSecondary.color)
                .lineSpacing(3)
                .lineLimit(lines)
                .truncationMode(.tail)
                .padding(.leading, 10)
                .overlay(alignment: .leading) {
                    GeometryReader { g in
                        // Neutral: lime is kept for the one primary action.
                        Rectangle().fill(inkTertiary)
                            .frame(width: 2, height: drawn ? g.size.height : 0)
                    }
                    .frame(width: 2)
                }
        }
        .help(text)
    }
}

/// The send button's face: a white circle with an arrow, which SwiftUI's symbol transition turns into a square while an
/// answer streams. There is no stop action yet, so the square only shows state and the button stays disabled.
struct SendGlyph: View {
    let busy: Bool
    let canSubmit: Bool

    var body: some View {
        Image(systemName: busy ? "stop.fill" : "arrow.up")
            .font(.system(size: busy ? 10 : 13, weight: .bold))
            .contentTransition(.symbolEffect(.replace))
            .foregroundStyle(canSubmit ? Theme.cardSolid.color : inkTertiary)
            .frame(width: 28, height: 28)
            .background(Circle().fill(canSubmit ? inkColor : Theme.cardFill.color))
            .animation(Motion.animation(Motion.small), value: busy)
            .animation(Motion.animation(Motion.small), value: canSubmit)
    }
}

/// Merlin's spark in orange. While an answer is on its way it breathes (SwiftUI's phase animator).
struct SparkMark: View {
    let busy: Bool

    var body: some View {
        Group {
            if busy && !Motion.still && !Motion.reduceMotion {
                mark.phaseAnimator([1.0, 0.4]) { view, opacity in
                    view.opacity(opacity)
                } animation: { _ in .easeInOut(duration: 0.7) }
            } else {
                mark
            }
        }
        .accessibilityHidden(true)
    }

    private var mark: some View {
        SparkShape()
            .stroke(Theme.spark.color, style: StrokeStyle(lineWidth: ClaudeMark.lineWidth(radius: 9), lineCap: .round))
            .frame(width: 18, height: 18)
    }

    private struct SparkShape: Shape {
        func path(in rect: CGRect) -> Path {
            Path(ClaudeMark.path(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2))
        }
    }
}

private struct HeaderButton: View {
    let symbol: String
    let help: String
    /// Lit up (the star of a starred chat).
    var active = false
    var size: CGFloat = 24
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.geist(10.5 * size / 24, .semibold))
                .foregroundStyle(hovering || active ? inkColor : inkSecondary)
                .frame(width: size, height: size)
                .background(Circle().fill(hovering ? Theme.cardFill.color : Color.clear))
                .overlay(Circle().strokeBorder(Theme.cardOutline.color, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle(scale: 0.92))
        .onHover { h in withAnimation(Motion.animation(Motion.small)) { hovering = h } }
        .help(help)
    }
}

/// Keeps a part of the chat in the centred column when the chat fills the screen.
private struct ReadingColumn: ViewModifier {
    let on: Bool
    let width: CGFloat
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: on ? width : nil, alignment: .leading)
            .frame(maxWidth: on ? .infinity : nil)
    }
}

/// A picture, or a file's icon and name: above the question field while it waits, and over the question it went with.
struct AttachmentTile: View {
    let name: String?
    let thumb: NSImage?
    /// For a name: three must fit side by side in the small card.
    var maxWidth: CGFloat = 150

    var body: some View {
        Group {
            if let thumb {
                Image(nsImage: thumb).resizable().scaledToFill().frame(width: 64, height: 40)
                    .allowsHitTesting(false) // a tall picture is clipped, but its hidden part would still take the clicks above it
            } else {
                HStack(spacing: 6) {
                    Image(systemName: name == nil ? "camera.viewfinder" : "doc.text").font(.system(size: 13)).foregroundStyle(inkSecondary)
                    Text(name ?? "Screenshot").font(.geist(12, .medium)).foregroundStyle(inkColor).lineLimit(1).truncationMode(.middle)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: maxWidth).fixedSize(horizontal: true, vertical: false)
                .frame(height: 40)
                .background(Theme.cardFill.color)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.cardBorder.color, lineWidth: 1))
        .help(name ?? "Screenshot")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name ?? "Screenshot")
    }
}

/// One exchange. Your question is a bubble on the right at every size, so a long chat reads as separate turns. Merlin's
/// answer has the card's full width in the small chat, and a bubble of its own on the left when the chat fills the screen.
private struct TurnView: View {
    let turn: AskModel.Turn
    var bubbles = false
    /// What Merlin is doing, for the empty bubble before the first words (the header is far from the eye on a full screen).
    var waiting = ""

    private var hasAnswer: Bool { !turn.answer.isEmpty || turn.done }
    /// A picture and a sentence or two: the bubble is as wide as the picture, with no empty side.
    private var isPicture: Bool {
        Drawing.isMostlyPicture(turn.answer, streaming: !turn.done)
    }
    /// A one-line answer gets a bubble its own size. Anything longer keeps the full width, so it doesn't change while text flows in.
    private var isShort: Bool { turn.done && turn.answer.count < 60 && !turn.answer.contains("\n") }

    var body: some View {
        VStack(alignment: .leading, spacing: bubbles ? 16 : 12) {
            VStack(alignment: .trailing, spacing: 6) {
                if !turn.added.isEmpty {
                    HStack(spacing: 6) { ForEach(turn.added) { AttachmentTile(name: $0.name, thumb: $0.thumb, maxWidth: turn.added.count > 2 ? 94 : 130) } }
                }
                QuestionBubble(text: turn.asked, roomy: bubbles)
            }
            .padding(.leading, bubbles ? 160 : 48) // never the full width, so it always reads as your side
            .frame(maxWidth: .infinity, alignment: .trailing)

            if bubbles {
                Group {
                    if hasAnswer {
                        answer.frame(maxWidth: isShort || isPicture ? nil : .infinity, alignment: .leading)
                    } else {
                        Text(waiting).font(.geist(13)).foregroundStyle(inkSecondary)
                    }
                }
                .padding(.horizontal, 18).padding(.vertical, 15)
                .background(QuestionBubble.shape(mine: false).fill(Theme.cardHover.color))
                .overlay(QuestionBubble.shape(mine: false).strokeBorder(Theme.cardBorder.color, lineWidth: 1))
                .padding(.trailing, 64)
            } else if hasAnswer { // until then the header's status line says what is happening
                answer
            }
        }
    }

    private var answer: some View {
        AnswerView(text: turn.answer, streaming: !turn.done)
            .foregroundStyle(turn.isError ? Theme.alert.color : inkColor)
            .transition(.opacity)
    }
}

/// Your own words, in a chat and in a saved one.
struct QuestionBubble: View {
    let text: String
    /// In the full-screen chat.
    var roomy = false

    var body: some View {
        Text(text)
            .font(.geist(13, .medium))
            .foregroundStyle(inkColor)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, roomy ? 16 : 12).padding(.vertical, roomy ? 11 : 8)
            .background(Self.shape(mine: true).fill(Theme.bubbleMine.color))
            .accessibilityLabel("You asked: \(text)")
    }

    /// Rounded, with one tight corner on the speaker's side.
    static func shape(mine: Bool) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: mine ? 16 : 5, bottomTrailingRadius: mine ? 5 : 16,
                               topTrailingRadius: 16, style: .continuous)
    }
}

/// Status text with a soft highlight sweeping across it, like it's thinking.
struct ShimmerText: View {
    let text: String
    @State private var phase: CGFloat = 0

    var body: some View {
        label
            .foregroundStyle(Theme.inkSecondary.color)
            .overlay {
                if !Motion.reduceMotion { GeometryReader { g in
                    LinearGradient(colors: [.clear, inkColor, .clear],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: max(36, g.size.width * 0.35))
                        .offset(x: -g.size.width * 0.35 + phase * g.size.width * 1.35)
                }
                .mask(label)
                .allowsHitTesting(false) }
            }
            .contentTransition(.opacity)
            .animation(.easeInOut(duration: 0.2), value: text)
            .onAppear {
                guard !Motion.reduceMotion, !Motion.still else { return } // Reduce Motion: plain secondary text
                withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) { phase = 1 }
            }
    }

    private var label: some View {
        Text(text)
            .mLabelStyle()
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

/// Inline markdown, ``` code fences and pictures (see `Drawing`) — enough for short answers.
struct MarkdownText: View {
    let text: String
    var streaming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(Drawing.parts(text, streaming: streaming).enumerated()), id: \.offset) { _, part in
                switch part {
                case .code(let code): CodeBox(text: code)
                case .picture(let svg, let done): DrawingCard(svg: svg, done: done)
                case .prose(let words):
                    // Tables first (a table's lines are not prose), then display equations and prose as before.
                    ForEach(Array(MarkdownTable.blocks(words, streaming: streaming).enumerated()), id: \.offset) { _, block in
                        switch block {
                        case .table(let table):
                            TableCard(table: table, streaming: streaming)
                        case .text(let text):
                            ForEach(Array(MathRender.blocks(text).enumerated()), id: \.offset) { _, piece in
                                switch piece {
                                case .block(let latex): MathBlock(latex: latex)
                                case .text(let t), .inline(let t), .auto(_, let t): prose(t)
                                }
                            }
                        }
                    }
                }
            }
        }
        .tint(accentText)
        .textSelection(.enabled)
    }

    @ViewBuilder private func prose(_ text: String) -> some View {
        let tidy = text.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        let parts = tidy.components(separatedBy: "Sources:")
        let body = parts.count > 1 ? parts.dropLast().joined(separator: "Sources:") : tidy
        let sources = parts.count > 1 ? (parts.last ?? "").trimmingCharacters(in: .whitespacesAndNewlines) : ""
        ForEach(Array(body.components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, para in
            if !para.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(Self.lines(para).enumerated()), id: \.offset) { _, line in
                        if let marker = line.marker {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(marker).font(.mBody).foregroundStyle(inkSecondary)
                                    .frame(minWidth: 12, alignment: .trailing)
                                MathLine(text: line.text, streaming: streaming)
                            }
                        } else {
                            MathLine(text: line.text, streaming: streaming)
                        }
                    }
                }
            }
        }
        if !sources.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text("Sources")
                    .mLabelStyle()
                let links = Self.sourceLinks(sources)
                if links.isEmpty {
                    Text(Self.inline(sources))
                        .font(.geist(12))
                        .lineSpacing(1)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    FlowLayout(spacing: 12) {
                        ForEach(Array(links.enumerated()), id: \.offset) { _, link in
                            SourceChip(link: link)
                        }
                    }
                }
            }
            .padding(.top, 2)
        }
    }

    /// A paragraph's lines: list items ("- x", "• x", "1. x") split into a marker and text so wrapped lines hang
    /// under the text; other consecutive lines stay together as one block.
    static func lines(_ para: String) -> [(marker: String?, text: String)] {
        var out: [(marker: String?, text: String)] = []
        for raw in para.components(separatedBy: "\n") {
            if let m = raw.range(of: #"^\s*(?:[-*+•]|\d{1,2}[.)])\s+(?=\S)"#, options: .regularExpression) {
                let head = raw[m].trimmingCharacters(in: .whitespaces)
                let marker = head.first?.isNumber == true ? head : "•"
                out.append((marker, String(raw[m.upperBound...])))
            } else if let m = raw.range(of: #"^(?: {2,}|\t)\s*(?=\S)"#, options: .regularExpression) {
                // An indented line (a list step's continuation): an empty marker lines it up with the step's text,
                // wrapped lines included, instead of leading spaces that only move its first line.
                out.append(("", String(raw[m.upperBound...])))
            } else if let last = out.last, last.marker == nil {
                out[out.count - 1].text += "\n" + raw
            } else {
                out.append((nil, raw))
            }
        }
        return out
    }

    static func segments(_ text: String) -> [(text: String, isCode: Bool)] {
        let parts = text.components(separatedBy: "```")
        return parts.enumerated().compactMap { i, part in
            let isCode = i % 2 == 1
            var body = part
            if isCode, let nl = body.firstIndex(of: "\n") {
                let firstLine = body[body.startIndex..<nl]
                if !firstLine.contains(" ") && firstLine.count < 20 { body = String(body[body.index(after: nl)...]) }
            }
            let trimmed = body.trimmingCharacters(in: .newlines)
            return trimmed.isEmpty ? nil : (trimmed, isCode)
        }
    }

    /// While text is still arriving, hide half-typed markdown so it doesn't flash raw symbols:
    /// close an open **bold** or `code`, and show a link's text until its URL finishes.
    static func softenPartial(_ s: String) -> String {
        var t = s
        while t.hasSuffix("*") || t.hasSuffix("`") || t.hasSuffix("[") { t.removeLast() }
        if let r = t.range(of: #"\[([^\]\n]*)\]\([^)\s]*$"#, options: .regularExpression) {
            let linkText = t[r].dropFirst().prefix { $0 != "]" }
            t.replaceSubrange(r, with: linkText)
        }
        if t.components(separatedBy: "**").count % 2 == 0 { t += "**" }
        if t.components(separatedBy: "`").count % 2 == 0 { t += "`" }
        return t
    }

    /// "[Swift book](https://…), [Apple](https://…)" as chips: the site's name (no www.) with the link behind it.
    static func sourceLinks(_ s: String) -> [(title: String, domain: String, url: URL)] {
        guard let regex = try? NSRegularExpression(pattern: #"\[([^\]]*)\]\((https?://[^)\s]+)\)"#) else { return [] }
        let ns = s as NSString
        return regex.matches(in: s, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard let url = URL(string: ns.substring(with: m.range(at: 2))), let host = url.host else { return nil }
            return (ns.substring(with: m.range(at: 1)), host.hasPrefix("www.") ? String(host.dropFirst(4)) : host, url)
        }
    }

    /// A parsed line cut at Highlights' stand-in characters (which are dropped): each stretch with whether a mark covers it.
    /// `inside` carries a mark that is open at the start (an equation came in the middle) and out again at the end.
    static func highlightRuns(_ a: AttributedString, inside: inout Bool) -> [(text: AttributedString, marked: Bool)] {
        var out: [(text: AttributedString, marked: Bool)] = []
        var start = a.startIndex
        var i = a.startIndex
        while i < a.endIndex {
            let next = a.characters.index(after: i)
            let ch = a.characters[i]
            if ch == Highlights.open || ch == Highlights.close {
                if start < i { out.append((AttributedString(a[start..<i]), inside)) }
                inside = ch == Highlights.open
                start = next
            }
            i = next
        }
        if start < a.endIndex { out.append((AttributedString(a[start..<a.endIndex]), inside)) }
        return out
    }

    static func inline(_ s: String) -> AttributedString {
        let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        // Inline-only parsing leaves "- item" as a hyphen; show list items with real bullets.
        let bulleted = s.replacingOccurrences(of: #"(?m)^([ \t]*)[-*+] (?=\S)"#, with: "$1• ", options: .regularExpression)
        let pretty = MathPretty.prettify(bulleted) // LaTeX → symbols; u_y, t^2 marked for real sub/superscripts
        var out = (try? AttributedString(markdown: pretty, options: opts)) ?? AttributedString(pretty)
        MathPretty.style(&out)
        // Inline code: SF Mono 13 on the raised surface.
        for run in out.runs where run.inlinePresentationIntent?.contains(.code) == true {
            out[run.range].font = .mCode
            out[run.range].backgroundColor = Theme.inlineCode.color
        }
        return out
    }
}

/// A Markdown table in an answer: Merlin's surface, a hairline between rows, the header in smaller secondary ink, the first
/// column in medium weight, 10 pt cell padding, text wrapping inside its cell. Columns share the width by content (90 pt
/// at least); a table that still needs more scrolls sideways inside its own card. "Copy table" shows on hover.
struct TableCard: View {
    let table: MarkdownTable
    var streaming = false
    /// Pictures only: show the Copy table button as if the pointer were on the table.
    var forceHover = false
    @State private var available: CGFloat = 0
    @State private var hovering = false
    @State private var copied = false
    @State private var atEnd = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.onCard) private var onCard
    private var fill: Color { onCard ? Theme.cardInset.color : Theme.surface.color }

    static let padding: CGFloat = 10
    static let bodyFont = Font.geist(14), firstFont = Font.geist(14, .medium), headerFont = Font.geist(12, .medium)

    var body: some View {
        let widths = Self.widths(table, available: available, dark: scheme == .dark)
        let total = widths.reduce(0, +)
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            // Measures the width the answer gives the table.
            Color.clear.frame(maxWidth: .infinity).frame(height: 0)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { available = $0 }
            // Before the width is known (first layout pass) the grid also sits in the scroll view, so it can never push the
            // chat wider than itself.
            if available <= 0 || total > available + 0.5 {
                ScrollView(.horizontal, showsIndicators: true) { grid(widths) }
                    .onScrollGeometryChange(for: Bool.self, of: { $0.contentOffset.x + $0.containerSize.width >= $0.contentSize.width - 2 }) { _, end in
                        atEnd = end
                    }
                    // A soft fade at the right edge says there is more to the side, until the end is reached.
                    .overlay(alignment: .trailing) {
                        if !atEnd {
                            LinearGradient(colors: [fill.opacity(0), fill], startPoint: .leading, endPoint: .trailing)
                                .frame(width: 28)
                                .allowsHitTesting(false)
                        }
                    }
            } else {
                grid(widths)
            }
        }
        .background(shape.fill(fill))
        .clipShape(shape)
        .overlay(shape.strokeBorder(hair, lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            if (hovering || forceHover) && !streaming {
                Button(action: copy) {
                    Label(copied ? "Copied" : "Copy table", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(TableCopyStyle())
                .padding(5)
                .transition(.opacity)
            }
        }
        .animation(Motion.still ? nil : Motion.animation(Motion.small), value: hovering)
        .onHover { hovering = $0 }
    }

    private func grid(_ widths: [CGFloat]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            row(table.padded(table.header), widths, header: true)
            ForEach(Array(table.rows.enumerated()), id: \.offset) { _, cells in
                Rectangle().fill(hair).frame(height: 1)
                row(table.padded(cells), widths, header: false)
            }
        }
        .frame(width: widths.reduce(0, +), alignment: .leading)
    }

    private func row(_ cells: [String], _ widths: [CGFloat], header: Bool) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { c, cell in
                MathLine(text: Self.cellText(cell), streaming: streaming,
                         font: header ? Self.headerFont : (c == 0 ? Self.firstFont : Self.bodyFont))
                    .foregroundStyle(header ? inkSecondary : inkColor)
                    .frame(width: max(0, (widths.indices.contains(c) ? widths[c] : MarkdownTable.minimumColumn) - Self.padding * 2),
                           alignment: .topLeading)
                    .padding(Self.padding)
            }
        }
    }

    /// `<br>` inside a cell is a line break.
    static func cellText(_ cell: String) -> String {
        cell.replacingOccurrences(of: #"\s*<br\s*/?>\s*"#, with: "\n", options: [.regularExpression, .caseInsensitive])
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(table.tsv, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
    }

    /// Column widths for the table at this width: content measured in the cell fonts (formulas as their typeset images).
    static func widths(_ table: MarkdownTable, available: CGFloat, dark: Bool) -> [CGFloat] {
        let n = table.columnCount
        var natural = [CGFloat](repeating: 0, count: n), minimum = [CGFloat](repeating: 0, count: n)
        for (r, cells) in ([table.header] + table.rows).enumerated() {
            for (c, cell) in table.padded(cells).enumerated() {
                let font: NSFont = r == 0 ? .merlin(12, .medium) : (c == 0 ? .merlin(14, .medium) : .merlin(14))
                let m = measure(cell, font: font, dark: dark)
                natural[c] = max(natural[c], m.line + padding * 2)
                minimum[c] = max(minimum[c], m.word + padding * 2)
            }
        }
        return MarkdownTable.columnWidths(natural: natural, minimum: minimum, available: available)
    }

    /// A cell's width on one line, and its widest piece that can't wrap (a long word counts up to 130 pt: it can break).
    private static func measure(_ cell: String, font: NSFont, dark: Bool) -> (line: CGFloat, word: CGFloat) {
        let spans = MarkdownTable.mathSpans(cell)
        let words = MarkdownTable.plainCell(spans.rest)
        func width(_ s: String) -> CGFloat { ceil(NSAttributedString(string: s, attributes: [.font: font]).size().width * 1.06) }
        // A cell with <br> is as wide as its longest line.
        var line = cellText(spans.rest).components(separatedBy: "\n").map { width(MarkdownTable.plainCell($0)) }.max() ?? 0
        var widest: CGFloat = 0
        for word in words.split(separator: " ") { widest = max(widest, min(130, width(String(word)))) }
        for latex in spans.latex {
            let w = MathRender.render(latex, size: 15, display: false, dark: dark).image?.size.width
                ?? width(MathRender.fallbackText(latex))
            // The typeset image sits in text with a little side bearing: allow for it, or the formula touches the edge.
            line += w + 8
            widest = max(widest, w + 8)
        }
        return (line, widest)
    }
}

/// The quiet Copy table button: secondary ink on the surface, ink on hover, dips to 0.97 when pressed.
private struct TableCopyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { CopyBody(configuration: configuration) }

    private struct CopyBody: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.geist(12, .medium))
                .labelStyle(.titleAndIcon)
                .foregroundStyle(hovering ? inkColor : inkSecondary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous).fill(Theme.surface.color))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous).strokeBorder(hair, lineWidth: 1))
                .contentShape(Rectangle())
                .pressAndHover(configuration.isPressed, $hovering)
        }
    }
}

/// A source as a plain text link: the site's name, underlined on hover.
private struct SourceChip: View {
    let link: (title: String, domain: String, url: URL)
    @State private var hovering = false

    var body: some View {
        Link(destination: link.url) {
            Text(link.domain)
                .font(.geist(12, .medium))
                .foregroundStyle(hovering ? inkColor : inkSecondary)
                .underline(hovering)
        }
        .animation(Motion.animation(Motion.small), value: hovering)
        .onHover { hovering = $0 }
        .help(link.title)
    }
}

/// A quiet text action (no box): grey, ink on hover, dips to 0.97 when pressed.
struct GhostStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        GhostBody(configuration: configuration)
    }

    private struct GhostBody: View {
        let configuration: Configuration
        @State private var hovering = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(.geist(12, .semibold))
                .foregroundStyle(hovering && enabled ? inkColor : inkSecondary)
                .contentShape(Rectangle())
                .pressAndHover(configuration.isPressed, $hovering)
        }
    }
}

/// Buttons dip slightly when pressed.
struct PressStyle: ButtonStyle {
    /// 0.97 for buttons with a label; small icon-only buttons dip further, or the press would not show.
    var scale: CGFloat = Motion.pressScale
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !Motion.reduceMotion ? scale : 1)
            .animation(Motion.animation(Motion.small), value: configuration.isPressed)
    }
}

/// Lays chips out left to right and wraps onto the next line when they don't fit.
private struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal.width ?? .infinity, subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(bounds.width, subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func arrange(_ maxWidth: CGFloat, _ subviews: Subviews) -> [(items: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], width: CGFloat, height: CGFloat)] = []
        var current: (items: [Int], width: CGFloat, height: CGFloat) = ([], 0, 0)
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.items.isEmpty ? size.width : current.width + spacing + size.width
            if needed > maxWidth, !current.items.isEmpty {
                rows.append(current)
                current = ([index], size.width, size.height)
            } else {
                current.items.append(index)
                current.width = needed
                current.height = max(current.height, size.height)
            }
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}

private struct ChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ChipBody(configuration: configuration)
    }

    private struct ChipBody: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.geist(12, .medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous).fill(configuration.isPressed || hovering ? hairStrong : raised))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous).strokeBorder(hair, lineWidth: 1))
                .foregroundStyle(inkColor)
                .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))
                .pressAndHover(configuration.isPressed, $hovering)
        }
    }
}

private struct PanelHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct ThreadHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private extension View {
    /// The shared button feel: dips to 0.97 while pressed, and tracks whether the pointer is over it.
    func pressAndHover(_ isPressed: Bool, _ hovering: Binding<Bool>) -> some View {
        scaleEffect(isPressed && !Motion.reduceMotion ? Motion.pressScale : 1)
            .animation(Motion.animation(Motion.small), value: isPressed)
            .animation(Motion.animation(Motion.small), value: hovering.wrappedValue)
            .onHover { hovering.wrappedValue = $0 }
    }
}


// MARK: - The one star in the chat header

/// The header's one star does two jobs: it stars the chat (top of the Library, safe from delete) and keeps the newest
/// answer in the notebook. It is full only when both are done (or when the one possible job is done).
enum ChatStar {
    struct State: Equatable {
        let shown: Bool
        let filled: Bool
        /// A click keeps the newest answer.
        let keeps: Bool
        /// A click stars or unstars the chat.
        let togglesChat: Bool
        let help: String
    }

    static func state(saveHistory: Bool, starred: Bool, canKeep: Bool, newestIsKept: Bool) -> State {
        let needsKeep = canKeep && !newestIsKept
        guard saveHistory else {
            // No chat history: the star only keeps the answer.
            return State(shown: canKeep, filled: canKeep && newestIsKept, keeps: needsKeep, togglesChat: false,
                         help: needsKeep ? "Keep this answer" : "Kept")
        }
        if starred && !needsKeep {
            return State(shown: true, filled: true, keeps: false, togglesChat: true, help: "Unstar this chat (kept answers stay in your Library)")
        }
        if starred {
            return State(shown: true, filled: false, keeps: true, togglesChat: false, help: "Keep the newest answer (this chat is starred)")
        }
        return State(shown: true, filled: false, keeps: needsKeep, togglesChat: true,
                     help: needsKeep ? "Star this chat and keep this answer" : "Star this chat (keeps it at the top of your Library and safe from delete)")
    }
}
