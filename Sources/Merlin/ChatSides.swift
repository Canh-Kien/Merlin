import AppKit
import SwiftUI

/// What lies beside or above the messages. Your Library opens above the question field, to add a screenshot or a note to the
/// question. On the full screen, what the chat is about stays in view on the right. Neither one asks Claude anything.

/// How wide the panel on the right and the messages beside it are, from the chat's width. Pure.
struct SideSpace: Equatable {
    let panel: CGFloat
    /// The messages' width.
    let column: CGFloat

    static let gap: CGFloat = 24
    static let least: CGFloat = 240
    static let most: CGFloat = 380
    /// On a small screen the messages give up some room for the panel, but no more than this.
    static let leastColumn: CGFloat = 560

    /// Nil: too narrow for a panel, so the chat stays as it is without it.
    init?(width: CGFloat) {
        panel = min(Self.most, max(Self.least, (width * 0.24).rounded(.down)))
        let left = width - 2 * HeaderSpace(width: width).edge - Self.gap - panel
        guard left >= Self.leastColumn else { return nil }
        column = min(AskView.columnWidth, left)
    }
}

// MARK: - The Library side

/// One screenshot or note in the shelf.
struct ShelfItem: Identifiable, Equatable {
    let ref: ItemRef
    let title: String
    let detail: String
    let created: Date
    /// The picture's file. Nil: a note.
    let picture: URL?
    var id: ItemRef { ref }

    /// Screenshots and notes that match, newest first. (Chats are left out: a chat is not something a question can carry.)
    static func all(in library: Library, query: String = "") -> [ShelfItem] {
        let shots = library.search(screenshots: query).map { s in
            ShelfItem(ref: ItemRef(kind: .screenshot, id: s.id), title: name(s), detail: s.sector, created: s.created, picture: library.imageURL(for: s))
        }
        let notes = library.search(notes: query).map { n in
            ShelfItem(ref: ItemRef(kind: .note, id: n.id), title: name(n), detail: n.sector, created: n.created, picture: nil)
        }
        return (shots + notes).sorted { $0.created > $1.created }
    }

    /// Reads an item for a question, the same way as a file from this Mac: nil when it is no longer in the Library.
    /// Look it up on the main thread, then run what comes back off it.
    static func loader(for ref: ItemRef, in library: Library) -> (name: String, read: () throws -> AskModel.Attachment)? {
        switch ref.kind {
        case .screenshot:
            guard let shot = library.screenshot(ref.id) else { return nil }
            let url = library.imageURL(for: shot), title = name(shot)
            return (title, {
                var read = try FileAttach.read(url)
                read.name = title // the file's own name is only an id
                read.item = ref.id
                return read
            })
        case .note:
            guard let note = library.notes.first(where: { $0.id == ref.id }) else { return nil }
            let title = name(note), words = words(note)
            return (title, {
                var read = try FileAttach.document(words, name: title)
                read.item = ref.id
                return read
            })
        case .chat: return nil
        }
    }

    /// What a note says to Claude: what was highlighted, what you asked, and the answer you kept (a picture as its code, so Claude can change it).
    static func words(_ note: Note) -> String {
        var parts: [String] = []
        if !note.quote.isBlank { parts.append("Highlighted: " + note.quote) }
        if !note.question.isBlank { parts.append("Question: " + note.question) }
        if !note.text.isBlank { parts.append(note.text) }
        return parts.joined(separator: "\n\n")
    }

    private static func name(_ shot: ScreenshotRecord) -> String { shot.title.isBlank ? "Screenshot" : shot.title }
    private static func name(_ note: Note) -> String {
        [note.name, note.title, note.question].first { !$0.isBlank } ?? "Note"
    }
}

/// Your Library, above the question field. A click adds an item to the question; another click takes it off again.
struct LibraryShelf: View, Equatable {
    nonisolated(unsafe) let library: Library // only compared by identity in `==`
    /// Waiting to go with the next question.
    let waiting: Set<UUID>
    /// Went with an earlier question: Claude has them already.
    let sent: Set<UUID>
    let focus: FocusState<Bool>.Binding
    let onClose: () -> Void
    let onPick: (ItemRef) -> Void

    @State private var query = ""
    @State private var items: [ShelfItem]

    init(library: Library, waiting: Set<UUID>, sent: Set<UUID>, focus: FocusState<Bool>.Binding, onClose: @escaping () -> Void, onPick: @escaping (ItemRef) -> Void) {
        self.library = library
        self.waiting = waiting
        self.sent = sent
        self.focus = focus
        self.onClose = onClose
        self.onPick = onPick
        _items = State(initialValue: Motion.still ? ShelfItem.all(in: library) : []) // pictures for design reviews don't wait
    }

    /// The chat redraws for every bit of an answer that comes in. The shelf only when one of these changes.
    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.library === b.library && a.waiting == b.waiting && a.sent == b.sent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Add from your Library").mLabelStyle()
                Spacer(minLength: 0)
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.inkSecondary.color)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.92)).help("Close (Esc)").accessibilityLabel("Close the Library list")
            }
            .frame(height: 16)
            search
            if items.isEmpty {
                Text(query.isBlank ? "Screenshots you take and answers you keep show up here." : "Nothing matches “\(query)”.")
                    .font(.geist(12)).foregroundStyle(Theme.inkSecondary.color)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(items) { item in
                            ShelfRow(item: item, state: waiting.contains(item.ref.id) ? .waiting : sent.contains(item.ref.id) ? .sent : .free) { onPick(item.ref) }
                        }
                    }
                }
                .contentMargins(.bottom, 10, for: .scrollContent)
                .padding(.horizontal, -6) // the rows' hover fill reaches past the words, which line up with the title
                .padding(.bottom, -16) // the list runs to the panel's edge, so no row stops short of it
            }
        }
        .sidePanel()
        .onAppear { reload() }
        .onChange(of: query) { reload() }
        .onReceive(NotificationCenter.default.publisher(for: Library.changed).receive(on: RunLoop.main)) { _ in reload() }
    }

    private func reload() { items = ShelfItem.all(in: library, query: query) }

    private var search: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 11.5)).foregroundStyle(Theme.inkSecondary.color).accessibilityHidden(true)
            TextField("Find an item", text: $query)
                .textFieldStyle(.plain).font(.geist(12.5))
                .focused(focus)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(Theme.inkSecondary.color)
                        .frame(width: 20, height: 20).contentShape(Circle())
                }
                .buttonStyle(PressStyle(scale: 0.92)).help("Clear the search").accessibilityLabel("Clear the search")
            }
        }
        .padding(.leading, 11).padding(.trailing, 6)
        .frame(height: 32)
        .background(Capsule(style: .circular).fill(Theme.cardFill.color))
        .overlay(Capsule(style: .circular).strokeBorder(Theme.cardBorder.color, lineWidth: 1))
    }
}

private struct ShelfRow: View {
    enum Place { case free, waiting, sent }
    let item: ShelfItem
    let state: Place
    let action: () -> Void
    @State private var hovering = false

    private var help: String {
        switch state {
        case .free: return "Add to your question"
        case .waiting: return "Goes with your next question. Click to take it off."
        case .sent: return "Already in this chat"
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Group {
                    if let picture = item.picture {
                        CardPicture(url: picture)
                    } else {
                        Image(systemName: "note.text").font(.system(size: 14)).foregroundStyle(Theme.inkSecondary.color)
                    }
                }
                .frame(width: 56, height: 38)
                .background(Theme.cardFill.color)
                .overlay {
                    // On the picture, so the title has the whole width.
                    if state != .free || hovering {
                        ZStack {
                            Color.black.opacity(0.55)
                            Image(systemName: state == .free ? "plus" : "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                        }
                        .accessibilityHidden(true)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.geist(12.5, .medium)).foregroundStyle(Theme.ink.color).lineLimit(2).multilineTextAlignment(.leading)
                    Text(state == .sent ? "In this chat" : item.detail).font(.geist(11.5)).foregroundStyle(Theme.inkSecondary.color).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(state == .waiting || (hovering && state == .free) ? Theme.cardFill.color : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .help("\(item.title)\n\(help)")
        .accessibilityLabel(item.title)
        .accessibilityHint(help)
        .accessibilityAddTraits(state == .waiting ? .isSelected : [])
    }
}

// MARK: - The source side

/// What the chat is about, whole: the passage you highlighted or the snip, then what went with your questions.
struct SourcePanel: View, Equatable {
    let text: String
    let kind: SelectionKind
    let app: String
    let snip: NSImage?
    let files: [AskModel.Turn.Added]
    let onZoom: (NSImage) -> Void

    /// A whole book can be highlighted. Drawing this much is quick.
    static let maxShown = 12_000

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.snip === b.snip && a.kind == b.kind && a.app == b.app && a.files.map(\.id) == b.files.map(\.id) && a.text == b.text
    }

    static func shown(_ text: String) -> String {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.count > maxShown ? words.prefix(maxShown) + "…\n\n(The rest is not shown here.)" : words
    }

    private var hasSource: Bool { snip != nil || !text.isBlank }

    var body: some View {
        // As tall as what is in it. Longer than the chat: it scrolls.
        ViewThatFits(in: .vertical) {
            content.sidePanel(tall: false)
            ScrollView(.vertical) { content }.sidePanel()
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            if hasSource || files.isEmpty { source }
            if !files.isEmpty {
                Text("Files in this chat").mLabelStyle().padding(.top, hasSource ? 10 : 0)
                ForEach(files) { file in added(file) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var source: some View {
        if let snip {
            label("Snip", icon: "crop")
            picture(snip, name: "Snip from \(app)", tallest: 420)
        } else if !text.isBlank {
            label(kind.title, icon: kind.symbol)
            Text(Self.shown(text))
                .font(kind == .code ? .system(size: 12, design: .monospaced) : .geist(13))
                .foregroundStyle(Theme.ink.color)
                .lineSpacing(kind == .code ? 3 : 5)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("Source").mLabelStyle()
            Text("This chat has no source. Next time, highlight text or snip part of the screen first, and it stays here while you ask.")
                .font(.geist(12)).foregroundStyle(Theme.inkSecondary.color).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func label(_ what: String, icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.inkSecondary.color).accessibilityHidden(true)
            Text(app.isBlank ? what : "\(what) · \(app)").mLabelStyle().lineLimit(1)
        }
    }

    @ViewBuilder
    private func added(_ file: AskModel.Turn.Added) -> some View {
        if let thumb = file.thumb {
            VStack(alignment: .leading, spacing: 5) {
                picture(thumb, name: file.name ?? "Screenshot", tallest: 200)
                Text(file.name ?? "Screenshot").font(.geist(11.5)).foregroundStyle(Theme.inkSecondary.color).lineLimit(1).truncationMode(.middle)
            }
        } else {
            HStack(spacing: 8) {
                Image(systemName: "doc.text").font(.system(size: 13)).foregroundStyle(Theme.inkSecondary.color).accessibilityHidden(true)
                Text(file.name ?? "File").font(.geist(12.5, .medium)).foregroundStyle(Theme.ink.color).lineLimit(2)
            }
            .help(file.name ?? "File")
        }
    }

    private func picture(_ image: NSImage, name: String, tallest: CGFloat) -> some View {
        // The width that gives the tallest height allowed: so the box hugs the picture, wide or tall.
        let widest = image.size.height > 0 ? tallest * image.size.width / image.size.height : tallest
        return Button { onZoom(image) } label: {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                .frame(maxWidth: widest)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .help("Click to see it larger")
        .accessibilityLabel(name).accessibilityHint("Shows it larger")
    }
}

/// One picture from the source panel, over the whole chat. A click or Esc puts it away.
struct ZoomedPicture: View {
    let image: NSImage
    let onClose: () -> Void

    var body: some View {
        Button(action: onClose) {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                // A small snip grows to twice its size at most, or it is only blur.
                .frame(maxWidth: image.size.width * 2, maxHeight: image.size.height * 2)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.cardSolid.color))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .help("Click or press Esc to go back")
        .accessibilityLabel("Larger picture").accessibilityHint("Goes back to the chat")
    }
}

private extension View {
    /// A panel beside the chat: one quiet step up from the card.
    func sidePanel(tall: Bool = true) -> some View {
        padding(16)
            .frame(maxWidth: .infinity, maxHeight: tall ? .infinity : nil, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.045)))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
