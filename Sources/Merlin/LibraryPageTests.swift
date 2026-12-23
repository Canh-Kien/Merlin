import AppKit
import Foundation

extension FeatureTests {
    /// The Library page's own logic: the grid's columns and arrow keys, the type chips with the sector and the search, stepping back
    /// with Esc, links from the rest of the app, and what an old saved view opens.
    static func libraryPageChecks(_ check: (String, Bool) -> Void) {
        // Columns: as many as fit, never none.
        check("grid: the usual window holds four columns, the smallest three",
              LibGrid.columns(width: 1120 - 209 - 32, minimum: 200) == 4 && LibGrid.columns(width: 920 - 209 - 32, minimum: 200) == 3)
        check("grid: compact cards fit more", LibGrid.columns(width: 879, minimum: LibGrid.minimum(compact: true)) == 5)
        check("grid: exact fits and tiny widths", LibGrid.columns(width: 406, minimum: 200, spacing: 6) == 2
              && LibGrid.columns(width: 405, minimum: 200, spacing: 6) == 1 && LibGrid.columns(width: 0, minimum: 200) == 1)

        // Arrow keys: groups of 5, 2 and 4 cards in three columns.
        //   0 1 2 / 3 4   |   5 6   |   7 8 9 / 10
        func go(_ from: Int?, _ step: LibGrid.Step) -> Int? { LibGrid.move(from, step, sizes: [5, 2, 4], columns: 3) }
        check("arrows: nothing highlighted starts at the first card", go(nil, .down) == 0 && go(nil, .left) == 0 && go(99, .up) == 0)
        check("arrows: left and right go by one and stop at the ends", go(4, .right) == 5 && go(5, .left) == 4 && go(0, .left) == 0 && go(10, .right) == 10)
        check("arrows: down goes by a row, and to a short row's last card", go(0, .down) == 3 && go(2, .down) == 4)
        check("arrows: down crosses into the next group in the same column", go(3, .down) == 5 && go(4, .down) == 6 && go(6, .down) == 8)
        check("arrows: up mirrors it", go(3, .up) == 0 && go(5, .up) == 3 && go(6, .up) == 4 && go(9, .up) == 6 && go(10, .up) == 7)
        check("arrows: up and down stop at the edges", go(1, .up) == 1 && go(10, .down) == 10)
        check("arrows: an empty grid has nowhere to go", LibGrid.move(nil, .down, sizes: [], columns: 3) == nil)

        let a = ItemRef(kind: .chat, id: UUID()), b = ItemRef(kind: .note, id: UUID()), c = ItemRef(kind: .screenshot, id: UUID())
        check("grid: after a delete comes the next card, or the one before at the end, or none",
              LibGrid.neighbor(of: a, in: [a, b, c]) == b && LibGrid.neighbor(of: c, in: [a, b, c]) == b
                && LibGrid.neighbor(of: a, in: [a]) == nil && LibGrid.neighbor(of: a, in: [b]) == nil)

        // Thumbnails cover the card, small ones are never enlarged, very tall ones are capped.
        check("thumbnails: big enough to fill a card, never enlarged", Thumbnails.longestSide(width: 2880, height: 1800) == 600
              && Thumbnails.longestSide(width: 900, height: 1500) == 1000 && Thumbnails.longestSide(width: 200, height: 100) == 200
              && Thumbnails.longestSide(width: 1000, height: 90_000) == 2400)

        // A throwaway library: a chat and a note in Math, screenshots in Math and Physics.
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("merlin-librarypage-\(UUID().uuidString)", isDirectory: true)
        let real = Library.shared.directory
        Library.shared.directory = dir
        defer { Library.shared.directory = real; try? fm.removeItem(at: dir) }
        let suite = "merlin.librarypage.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = Settings(defaults: defaults)
        func fresh() -> LibraryState { let s = LibraryState(); s.lastViewStore = store; return s }
        let lib = Library.shared

        let empty = fresh()
        empty.apply(defaultView: .last, last: "chats")
        check("last view: \"chats\" with no chats opens All items, not an empty page", empty.mode == .all && empty.kind == nil)

        let chat = ChatRecord(title: "Limits", sector: "Math", app: "x", quote: "", turns: [.init(question: "q", answer: "a limit")])
        lib.save(chat)
        let note = Note(title: "N", sector: "Math", app: "x", quote: "", question: "Limit of 1/x?", body: "Zero.")
        lib.add(note)
        let mathShot = ScreenshotRecord(title: "Limit graph", sector: "Math"), physicsShot = ScreenshotRecord(created: Date().addingTimeInterval(-3600), title: "Slope", sector: "Physics")
        lib.add(mathShot); lib.add(physicsShot)

        let all = Feed.items(in: lib)
        check("feed: All items holds every kind, with the chips' counts", all.count == 4 && Feed.counts(all) == [.chat: 1, .note: 1, .screenshot: 2])
        check("feed: the counts follow the sector and the search", Feed.counts(Feed.items(in: lib, query: "limit", sector: "Math")) == [.chat: 1, .note: 1, .screenshot: 1]
              && Feed.counts(Feed.items(in: lib, query: "slope")) == [.screenshot: 1])
        check("feed: one type, in either order", Feed.ordered(all, kind: .screenshot, newestFirst: true).count == 2
              && Feed.ordered(all, kind: .screenshot, newestFirst: true).map(\.ref) == Feed.ordered(all, kind: .screenshot, newestFirst: false).map(\.ref).reversed())

        // The chips keep the sector and the search; a sector keeps the type if it has some.
        let state = fresh()
        state.sector = "Math"; state.query = "limit"
        state.kind = .screenshot
        check("chips: another type keeps the sector and the search", state.mode == .screenshots && state.sector == "Math" && state.query == "limit")
        state.openSector("Physics", holding: [.screenshot])
        check("sectors: another sector keeps the type when it has some, and the search", state.sector == "Physics" && state.kind == .screenshot && state.query == "limit")
        state.kind = .note
        state.openSector("Physics", holding: [.screenshot])
        check("sectors: ...and shows every type when it has none", state.sector == "Physics" && state.kind == nil)
        state.mode = .bin
        state.query = "old"
        state.openSector("Math", holding: [.chat])
        check("sectors: opening one from the Bin leaves the Bin and its search", !state.inBin && state.sector == "Math" && state.query.isEmpty)

        // Esc, one level at a time.
        let esc = fresh()
        esc.sector = "Math"; esc.query = "limit"
        esc.selectedChat = chat.id
        check("open: setting a chat opens its page", esc.opened && esc.selection == ItemRef(kind: .chat, id: chat.id))
        esc.escape()
        check("esc: the item page goes back to the grid, on the same card", !esc.opened && esc.selection?.id == chat.id && esc.query == "limit")
        esc.selecting = true
        esc.escape()
        check("esc: picking stops first", !esc.selecting && esc.query == "limit")
        esc.multi = [ItemRef(kind: .chat, id: chat.id), ItemRef(kind: .note, id: note.id)]
        esc.escape()
        check("esc: ...and so do the ⌘-clicked cards", esc.multi.isEmpty && esc.query == "limit")
        esc.escape()
        check("esc: then the search", esc.query.isEmpty && esc.sector == "Math")
        esc.escape()
        check("esc: then the sector, then nothing", esc.sector == nil && !esc.escape())

        // The sector you are in is renamed, merged or deleted in Settings.
        let inside = LibraryState()
        inside.sector = "Before the rename"
        NotificationCenter.default.post(name: Library.sectorReplaced, object: nil, userInfo: ["old": "Before the rename", "new": "After it"])
        check("sectors: a renamed sector stays open under its new name", inside.sector == "After it")
        NotificationCenter.default.post(name: Library.sectorReplaced, object: nil, userInfo: ["old": "After it", "new": Sector.other])
        check("sectors: a deleted one gives way to all items", inside.sector == nil)

        // Links from the rest of the app land on the item, whatever was showing.
        let link = fresh()
        link.mode = .notebook
        link.selectedScreenshot = mathShot.id
        check("links: a screenshot opens over the Notes list", link.opened && link.kind == nil && link.selection?.id == mathShot.id)
        link.mode = .bin
        check("links: going to the Bin closes the item page", link.inBin && !link.opened)
        link.selectedChat = chat.id
        check("links: a chat opens from the Bin, back in the Library", link.opened && !link.inBin && link.selection?.id == chat.id)

        // Deleting on an item page: the next item, and the grid after the last.
        link.clear(ItemRef(kind: .chat, id: chat.id), next: ItemRef(kind: .note, id: note.id))
        check("delete: the item page goes on to the next item", link.opened && link.selection?.id == note.id)
        link.clear(ItemRef(kind: .note, id: note.id), next: nil)
        check("delete: ...and back to the grid when none is left", !link.opened && link.selection == nil)
        lib.restore(chat.id)

        // What Settings and an older version saved.
        for (view, last, mode, kind) in [(LibraryDefaultView.desk, "", LibraryState.Mode.all, nil as BinItem.Kind?), (.all, "screenshots", .all, nil), (.last, "desk", .all, nil),
                                         (.last, "", .all, nil), (.last, "nonsense", .all, nil), (.last, "all", .all, nil), (.last, "chats", .all, .chat),
                                         (.last, "notebook", .notebook, .note), (.last, "screenshots", .screenshots, .screenshot)] {
            let s = fresh()
            s.sector = "Math"; s.query = "x"; s.selectedChat = chat.id
            s.apply(defaultView: view, last: last)
            check("last view: \(view.rawValue) \"\(last)\" opens a valid page", s.mode == mode && s.kind == kind && s.sector == nil && s.query.isEmpty && !s.opened)
        }
        let last = fresh()
        last.kind = .screenshot
        check("last view: a type is remembered", store.libraryLastView == "screenshots")
        last.kind = .chat
        check("last view: ...chats too", store.libraryLastView == "chats")
        last.mode = .bin
        check("last view: the Bin comes back as All items", store.libraryLastView == "all")
    }
}
