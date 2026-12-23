import AppKit
import SwiftUI

// The Library's grid: how cards are laid out and walked with the arrow keys, the card itself, and the controls above it.

// MARK: - Layout and arrow keys

/// The grid's arithmetic. The columns drawn and the rows the arrow keys jump by come from the same numbers, so they always agree.
enum LibGrid {
    /// Between two cards. (Each card also has its own 8 pt inset, which its hover fill and highlight use.)
    static let spacing: CGFloat = 6
    /// The page's side margin, as far as the cards' own edge.
    static let margin: CGFloat = 16
    /// How far a card's picture sits inside the card, so the page's text lines up with the pictures.
    static let inset: CGFloat = 8

    static func minimum(compact: Bool) -> CGFloat { compact ? 150 : 200 }

    /// How many equal columns of at least `minimum` fit in `width`. Never less than one.
    static func columns(width: CGFloat, minimum: CGFloat, spacing: CGFloat = LibGrid.spacing) -> Int {
        max(1, Int((width + spacing) / (minimum + spacing)))
    }

    enum Step { case left, right, up, down }

    /// Where the highlight goes. `sizes` is how many cards each date group holds; every group starts a new row. Left and right go
    /// by one card; up and down go by a row and keep the column as well as they can. Nothing highlighted yet: the first card.
    static func move(_ index: Int?, _ step: Step, sizes: [Int], columns: Int) -> Int? {
        let sizes = sizes.filter { $0 > 0 }
        let total = sizes.reduce(0, +)
        guard total > 0 else { return nil }
        guard let index, index >= 0, index < total else { return 0 }
        switch step {
        case .left: return max(0, index - 1)
        case .right: return min(total - 1, index + 1)
        case .up, .down: break
        }
        var group = 0, start = 0
        while index >= start + sizes[group] { start += sizes[group]; group += 1 }
        let columns = max(1, columns)
        let place = index - start, column = place % columns, row = place / columns
        let lastRow = (sizes[group] - 1) / columns
        if step == .down {
            if row < lastRow { return start + min(place + columns, sizes[group] - 1) }
            guard group + 1 < sizes.count else { return index }
            return start + sizes[group] + min(column, sizes[group + 1] - 1)
        }
        if row > 0 { return index - columns }
        guard group > 0 else { return index }
        let above = sizes[group - 1]
        let aboveRow = (above - 1) / columns
        return start - above + min(aboveRow * columns + column, above - 1)
    }

    /// What to show once `ref` is gone: the next one, or the one before if it was last. Nil when it was the only one.
    static func neighbor(of ref: ItemRef, in refs: [ItemRef]) -> ItemRef? {
        guard let i = refs.firstIndex(of: ref) else { return nil }
        if i + 1 < refs.count { return refs[i + 1] }
        return i > 0 ? refs[i - 1] : nil
    }
}

// MARK: - The card

/// One thing in the grid: its picture (or its first words), its title, and one quiet line. Every card has the same shape.
struct LibraryCard: View {
    let item: FeedItem
    /// The keyboard's place in the grid.
    let highlighted: Bool
    /// Ticked, or not, while you pick several. Nil when you aren't.
    var ticked: Bool?
    let inBin: Bool
    /// The sector's name on the quiet line (left out inside a sector, where every card would say the same).
    let showSector: Bool
    let compact: Bool
    var showPreview = false
    var hovered = false
    var lifted = false
    var dragCount = 1
    let sectors: [String]
    @Binding var moveOpen: Bool
    let onOpen: () -> Void
    let onStar: () -> Void
    let onClear: () -> Void
    let onRestore: () -> Void
    let onForever: () -> Void
    let onMove: (String) -> Void
    let onDragStart: () -> Void
    let onPointerBack: () -> Void
    @State private var hover = false

    private static let shape = RoundedRectangle(cornerRadius: Theme.Radius.container, style: .continuous)
    private static let pictureShape = RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)

    var body: some View {
        let over = hover || hovered
        ZStack(alignment: .topTrailing) {
            Button(action: onOpen) { content }
                .buttonStyle(LibPressStyle())
                .accessibilityLabel("\(item.kindName): \(item.headline.text), \(meta)")
                .accessibilityAddTraits(highlighted || ticked == true ? .isSelected : [])
            buttons(over).padding(LibGrid.inset + 6)
        }
        .background {
            if lifted { Self.shape.fill(Ink.solid) } // a lifted card floats over the others, so it is opaque underneath
            Self.shape.fill(highlighted || ticked == true || lifted ? Ink.high : (over ? Ink.hover : .clear))
        }
        .overlay { if highlighted { Self.shape.strokeBorder(Ink.onVariant, lineWidth: 1.5).allowsHitTesting(false) } }
        .shadow(color: .black.opacity(lifted ? 0.28 : 0), radius: lifted ? 12 : 0, y: lifted ? 5 : 0)
        .zIndex(lifted ? 1 : 0)
        .probe("card:\(item.ref.id)")
        .onHover { inside in
            hover = inside
            if inside { onPointerBack() }
        }
        .animation(LibMotion.hover, value: hover)
        .onDrag {
            onDragStart()
            return NSItemProvider(object: item.title as NSString)
        } preview: {
            DragChip(item: item, count: dragCount)
        }
        .popover(isPresented: $moveOpen, arrowEdge: .bottom) {
            MovePicker(current: item.sector) { moveOpen = false; onMove($0) }
        }
        .contextMenu { menu }
    }

    private var meta: String {
        if let left = item.daysLeft { return "\(left) day\(left == 1 ? "" : "s") left" }
        let sector = item.sector.isEmpty ? Sector.other : item.sector
        return showSector ? "\(sector) · \(Feed.ago(item.date))" : Feed.ago(item.date)
    }

    private var content: some View {
        let head = item.headline
        return VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(1.6, contentMode: .fit)
                .overlay {
                    if let thumb = item.thumb { CardPicture(url: thumb) } else { words }
                }
                .background(Ink.low)
                .clipShape(Self.pictureShape)
                .overlay(Self.pictureShape.strokeBorder(Ink.edge, lineWidth: 1))
                .overlay(alignment: .topLeading) { tick.padding(8) }
            VStack(alignment: .leading, spacing: 3) {
                Text(head.text)
                    .font(head.quoted ? .geistItalic(13) : .geist(13, .medium))
                    .foregroundStyle(Ink.onSurface).lineLimit(2).multilineTextAlignment(.leading)
                if showPreview && !item.snippet.isEmpty {
                    Text(item.snippet).font(.geist(12)).foregroundStyle(Ink.onVariant).lineLimit(1)
                }
                Text(meta).font(.geist(12)).monospacedDigit().lineLimit(1)
                    .foregroundStyle((item.daysLeft ?? 99) <= 3 ? Ink.error : (highlighted || ticked == true ? Ink.onVariant : Ink.outline))
            }
            // The same height for one line of title or two, so every card in a row is equal.
            .frame(maxWidth: .infinity, minHeight: showPreview ? 74 : 54, maxHeight: showPreview ? 74 : 54, alignment: .topLeading)
        }
        .padding(LibGrid.inset)
        .contentShape(Rectangle())
    }

    /// A chat or a note: what kind it is, then its first words, where a screenshot has its picture.
    private var words: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: item.symbol).font(.system(size: 11)).foregroundStyle(Ink.outline)
                .frame(height: 14)
                .opacity(ticked == nil ? 1 : 0) // the tick takes its place
            Text(item.snippet.isEmpty ? item.quote : item.snippet)
                .font(.geist(12)).lineSpacing(2).foregroundStyle(Ink.onVariant)
                .lineLimit(compact ? 3 : 5).multilineTextAlignment(.leading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var tick: some View {
        if let ticked {
            Group {
                if item.starred && !ticked {
                    Image(systemName: "bookmark.fill").font(.system(size: 11)).foregroundStyle(Ink.onVariant)
                        .help("Bookmarked, so it can't be deleted")
                } else {
                    MerlinDoneBadge(on: ticked, size: 18, mark: Ink.solid)
                }
            }
            .frame(width: 24, height: 24)
            .background(Circle().fill(Ink.solid))
        }
    }

    @ViewBuilder
    private func buttons(_ over: Bool) -> some View {
        HStack(spacing: 4) {
            if inBin {
                CardButton(symbol: "arrow.uturn.backward", help: "Restore", probe: "restore:\(item.ref.id)", action: onRestore)
                CardButton(symbol: "xmark.bin", help: "Delete forever", danger: true, probe: "forever:\(item.ref.id)", action: onForever)
            } else if ticked == nil {
                if item.ref.kind == .chat {
                    CardButton(symbol: item.starred ? "bookmark.fill" : "bookmark", help: item.starred ? "Remove the bookmark" : "Bookmark: keep on top, safe from delete",
                               probe: "star:\(item.ref.id)", action: onStar)
                        .opacity(over || item.starred ? 1 : 0).allowsHitTesting(over || item.starred)
                }
                if !item.starred {
                    CardButton(symbol: "trash", help: "Move to Bin", danger: true, probe: "clear:\(item.ref.id)", action: onClear)
                        .opacity(over ? 1 : 0).allowsHitTesting(over)
                }
            }
        }
    }

    @ViewBuilder
    private var menu: some View {
        if inBin {
            Button("Open", action: onOpen)
            Button("Restore", action: onRestore)
            Divider()
            Button("Delete forever", role: .destructive, action: onForever)
        } else {
            Button("Open", action: onOpen)
            Button("Copy title") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.title, forType: .string)
            }
            if item.movable {
                Menu("Move to…") {
                    ForEach(sectors, id: \.self) { s in
                        Button { onMove(s) } label: {
                            if s == item.sector { Label(s, systemImage: "checkmark") } else { Text(s) }
                        }
                    }
                }
            }
            Divider()
            if item.ref.kind == .chat { Button(item.starred ? "Remove Bookmark" : "Bookmark", action: onStar) }
            Button("Move to Bin", role: .destructive, action: onClear).disabled(item.starred) // protected until you unstar it
        }
    }
}

/// A round button over a card's picture: solid underneath, so its icon reads on any picture.
struct CardButton: View {
    let symbol: String
    let help: String
    var danger = false
    var probe: String?
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium))
                .foregroundStyle(hover ? (danger ? Ink.error : Ink.onSurface) : Ink.onVariant)
                .roundOutline(size: 26, hovering: hover)
                .background(Circle().fill(Ink.solid))
        }
        .buttonStyle(LibPressStyle())
        .onHover { hover = $0 }
        .animation(LibMotion.hover, value: hover)
        .help(help)
        .accessibilityLabel(help)
        .probe(probe)
    }
}

/// What the pointer carries while you drag a card: a small raised label, with a count for several.
struct DragChip: View {
    let item: FeedItem
    let count: Int

    var body: some View {
        HStack(spacing: 7) {
            sectorMark(item.sector.isEmpty ? Sector.other : item.sector, active: true)
            Text(item.headline.text).font(.mUI.weight(.medium)).foregroundStyle(Ink.onSurface).lineLimit(1)
            if count > 1 {
                Text(String(count)).font(.geist(12, .semibold)).foregroundStyle(Ink.onSurface)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule(style: .circular).fill(Ink.high))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(maxWidth: 260)
        .boxed(Ink.solid, radius: Theme.Radius.container)
        .environment(\.colorScheme, .dark) // the drag preview is drawn outside the window
    }
}

// MARK: - Pictures

/// Small copies of the screenshots, read from the files once.
enum Thumbnails {
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.totalCostLimit = 160 << 20 // about 200 cards' worth
        return c
    }()

    /// The pixels a card's picture can need: the widest card, on a Retina display.
    private static let cover = CGSize(width: 600, height: 375)

    static func cached(_ url: URL) -> NSImage? { cache.object(forKey: url.path as NSString) }

    /// The longest side to read so the picture still covers a card (a tall page needs more than a wide one). Never enlarged.
    static func longestSide(width: CGFloat, height: CGFloat) -> Int {
        guard width > 0, height > 0 else { return Int(cover.width) }
        let scale = min(1, max(cover.width / width, cover.height / height))
        return min(2400, Int((max(width, height) * scale).rounded(.up)))
    }

    /// Reads a small copy (slow: call it off the main thread) and keeps it. Nil when the file is missing or unreadable.
    static func load(_ url: URL) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let side = longestSide(width: info?[kCGImagePropertyPixelWidth] as? CGFloat ?? 0, height: info?[kCGImagePropertyPixelHeight] as? CGFloat ?? 0)
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ] as CFDictionary) else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        cache.setObject(image, forKey: url.path as NSString, cost: cg.width * cg.height * 4)
        return image
    }
}

/// A screenshot filling a card's picture area from the top down, read in the background.
struct CardPicture: View {
    let url: URL
    @State private var image: NSImage?
    @State private var missing = false

    init(url: URL) {
        self.url = url
        // Already read: there at once, no blank frame. (Pictures for design reviews wait for the file.)
        _image = State(initialValue: Thumbnails.cached(url) ?? (Motion.still ? Thumbnails.load(url) : nil))
    }

    var body: some View {
        Color.clear
            .overlay(alignment: .top) {
                if let image {
                    // A snip of one line is far wider than the card: shown whole, not cropped to its middle.
                    let strip = image.size.width > image.size.height * 3
                    Image(nsImage: image).resizable().interpolation(.high)
                        .aspectRatio(contentMode: strip ? .fit : .fill)
                        .frame(maxHeight: strip ? .infinity : nil)
                } else if missing {
                    Image(systemName: "photo").font(.system(size: 18, weight: .light)).foregroundStyle(Ink.outline)
                        .frame(maxHeight: .infinity)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: url) {
                guard image == nil else { return }
                let url = url
                let loaded = await Task.detached(priority: .userInitiated) { Thumbnails.load(url) }.value
                image = loaded
                missing = loaded == nil
            }
    }
}

// MARK: - The row above the grid

/// All · Chats · Notes · Screenshots, each with how many there are here. The chosen one is filled white; an empty one is dim.
struct TypeChips: View {
    let kind: BinItem.Kind?
    let counts: [BinItem.Kind: Int]
    let onPick: (BinItem.Kind?) -> Void

    private static let options: [(label: String, value: BinItem.Kind?)] = [("All", nil), ("Chats", .chat), ("Notes", .note), ("Screenshots", .screenshot)]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Self.options, id: \.label) { option in
                let n = option.value.map { counts[$0] ?? 0 } ?? counts.values.reduce(0, +)
                TypeChip(label: option.label, count: n, on: kind == option.value) { onPick(option.value) }
            }
        }
    }
}

private struct TypeChip: View {
    let label: String
    let count: Int
    let on: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(label).font(.geist(12, .semibold))
                Text(String(count)).font(.geist(12, .medium)).monospacedDigit()
                    .foregroundStyle(on ? Ink.solid.opacity(0.75) : Ink.outline)
            }
            .foregroundStyle(on ? Ink.solid : (count == 0 ? Ink.outline : Ink.onSurface))
            .padding(.horizontal, 12).frame(height: 28)
            .background(Capsule(style: .circular).fill(on ? Ink.onSurface : (hover ? Ink.low : .clear)))
            .overlay(Capsule(style: .circular).strokeBorder(on ? .clear : (count == 0 ? Ink.edge : Ink.strong), lineWidth: 1))
            .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(LibPressStyle())
        .fixedSize()
        .onHover { hover = $0 }
        .animation(LibMotion.hover, value: hover)
        .accessibilityLabel("\(label), \(count)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// What takes the chips' place while you pick several: how many, and what you can do with them all at once.
struct SelectionBar: View {
    let count: Int
    /// How many of them can be filed under a sector (notes can't).
    let movable: Int
    let allTicked: Bool
    /// ⌘⇧M bumps this to open Move to….
    let moveRequest: Int
    let onAll: () -> Void
    let onMove: (String) -> Void
    let onClear: () -> Void
    let onCancel: () -> Void
    @State private var moveOpen = false

    var body: some View {
        HStack(spacing: 8) {
            Text(count == 0 ? "Pick items" : "\(count) selected").font(.mUI.weight(.semibold)).monospacedDigit()
                .foregroundStyle(Ink.onSurface).lineLimit(1)
            Spacer(minLength: 8)
            pill(allTicked ? "Select none" : "Select all", action: onAll).probe("select-all")
            pill("Move to…", enabled: movable > 0) { moveOpen = true }
                .help(count > 0 && movable == 0 ? "Notes stay in their own sector" : "Move to another sector")
                .popover(isPresented: $moveOpen, arrowEdge: .bottom) { MovePicker(current: nil) { moveOpen = false; onMove($0) } }
            pill("Move to Bin", tint: Ink.error, enabled: count > 0, action: onClear).probe("select-delete")
            Button(action: onCancel) { Text("Done").font(.geist(12, .semibold)).pillLook(height: 28, filled: true) }
                .buttonStyle(LibPressStyle()).help("Stop picking (Esc)").probe("select-cancel")
        }
        .onChange(of: moveRequest) { _, _ in if movable > 0 { moveOpen = true } }
    }

    private func pill(_ title: String, tint: Color = Ink.onSurface, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).secondaryButtonLook(height: 28, tint: enabled ? tint : Ink.outline) }
            .buttonStyle(LibPressStyle()).disabled(!enabled)
    }
}
