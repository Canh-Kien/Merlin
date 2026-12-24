import AppKit
import SwiftUI

extension FeatureTests {
    /// The slim strip: the word in each box, the boxes and their places, the card, and the logo. No window is made.
    static func slimDockChecks(_ check: (String, Bool) -> Void) {
        wordChecks(check)
        boxChecks(check)
        besideChecks(check)
        dockLogoChecks(check)
    }

    private static func wordChecks(_ check: (String, Bool) -> Void) {
        for (title, word) in [("Why the integral needs + C", "Integral"), ("Closures capture by reference", "Closures"), ("Supply shift effects", "Supply"),
                              ("Stress in замок", "Stress"), ("Write a poem about rain", "Poem"), ("What is the difference between mitosis and meiosis?", "Mitosis"),
                              ("Newton’s second law", "Newton"), ("Explain “recursion” to me", "Recursion"), ("Chat from Safari", "Safari"),
                              ("How do I use iPhone widgets?", "iPhone"), ("C++ or Rust?", "C++"), ("Что такое падеж?", "Падеж"), ("supply/demand", "Supply")] {
            check("dock word: \(title) → \(word)", DockWord.pick(title) == word)
        }
        check("dock word: only small words, the first of them", DockWord.pick("What is this?") == "What")
        check("dock word: no letters, what there is", DockWord.pick("2+2") == "2+2" && DockWord.pick("1984") == "1984")
        check("dock word: nothing at all", DockWord.pick("") == "Chat" && DockWord.pick(" \n … ") == "Chat")
        let eight: (String) -> Bool = { $0.count <= 8 }
        check("dock word: a word that fits comes before a long one that must be cut", DockWord.pick("Photosynthesis in leaves", fits: eight) == "Leaves")
        check("dock word: a long word alone is cut with …", DockWord.pick("Photosynthesis", fits: eight) == "Photosy…")
        check("dock word: a short word that says less does not take its place", DockWord.pick("Photosynthesis map", fits: eight) == "Photosy…")
        check("dock word: every word fits its box", ["Electronegativity", "WWWWWWWWWWWWWWWW", "Электроотрицательность", "光合作用的过程是怎样进行的呢", "Thermodynamics"]
            .allSatisfy { DockWord.fits(DockWord.pick($0)) })
    }

    private static func boxChecks(_ check: (String, Bool) -> Void) {
        typealias L = DockLayout
        for count in [1, 2, 7] {
            let h = L.height(count, room: 900), boxes = (0..<count).map { L.box($0, of: count) }
            check("slim dock: \(count) fill the whole strip, with small gaps",
                  boxes[0].top == L.endRim && boxes[count - 1].top + boxes[count - 1].height == h - L.endRim
                  && zip(boxes, boxes.dropFirst()).allSatisfy { $1.top - ($0.top + $0.height) == L.boxGap })
        }
        check("slim dock: only the ends are taller, by the slope", L.box(0, of: 7).height == L.boxHeight + L.slope && L.box(3, of: 7).height == L.boxHeight
              && L.box(6, of: 7).height == L.boxHeight + L.slope && L.box(0, of: 1).height == L.boxHeight + 2 * L.slope)
        let tall = L.height(5000, room: 900)
        check("slim dock: it stops at 60% of the screen, on a whole box", tall <= 540 && tall > 540 - L.pitch && (1...40).contains { L.contentHeight($0) == tall })
        check("slim dock: with no chats only a small piece is left", L.height(0, room: 900) == L.bare.height && L.stripWidth(0) == L.bare.width)

        let h = L.height(7, room: 900)
        func at(_ x: CGFloat, _ y: CGFloat, offset: CGFloat = 0, count: Int = 7) -> Int? { L.box(at: CGPoint(x: x, y: y), count: count, offset: offset, height: h) }
        check("slim dock: every box is found at its middle", (0..<7).allSatisfy { at(33, L.middle($0)) == $0 })
        check("slim dock: the first and the last box reach into the slope", at(L.width - 1, 12) == 0 && at(L.width - 1, h - 12) == 6)
        check("slim dock: outside the slope there is no box", at(8, 12) == nil && at(8, h - 12) == nil && at(1, h / 2) == nil)
        check("slim dock: none in a gap", at(33, L.box(2, of: 7).top - L.boxGap / 2) == nil)
        check("slim dock: scrolled, the next boxes are under the same places", at(33, L.middle(0), offset: 3 * L.pitch, count: 20) == 3)

        let r = CGRect(x: 0, y: 0, width: L.width, height: h), shape = DockStripShape().path(in: r)
        check("slim dock: taller at the screen edge than at its left side", shape.contains(CGPoint(x: L.width - 1, y: 3)) && !shape.contains(CGPoint(x: 2, y: 20))
              && shape.contains(CGPoint(x: 2, y: 40)) && shape.boundingRect.height == h)
        check("slim dock: the boxes stay inside the dark rim", shape.boundingRect.contains(DockStripShape(inset: true).path(in: r).boundingRect.insetBy(dx: 0.1, dy: 0)))
    }

    private static func besideChecks(_ check: (String, Bool) -> Void) {
        typealias L = DockLayout
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900), edge = L.Edge(frame: screen, visible: screen)
        let panel = L.panel(height: L.height(7, room: 900), on: edge), logo = L.logoFrame(on: edge)
        check("dock logo: outside the strip, at the middle of its left side", logo.maxX == panel.minX - L.logoGap && logo.midY == panel.midY && logo.width == 40)
        let cards = (0..<7).map { L.card(CGSize(width: 206, height: 52), atY: panel.maxY - L.middle($0), panel: panel, on: edge) }
        check("dock card: it covers neither the strip nor the logo, for any box", cards.allSatisfy { !$0.intersects(panel) && !$0.intersects(logo) && screen.contains($0) })
        check("dock card: left of the strip, and beside the logo left of the logo", cards[0].maxX == panel.minX - L.cardGap && cards[3].maxX == logo.minX - L.cardGap)
        check("dock: the way from the strip to the logo does not close it",
              stride(from: logo.minX, to: edge.x, by: 1).allSatisfy { L.isOver(NSPoint(x: $0, y: logo.midY), panel: panel, on: edge) })
        check("dock: beside the strip, above the logo, is outside", !L.isOver(NSPoint(x: logo.midX, y: panel.maxY - 20), panel: panel, on: edge))

        let token = NSObject(), id = ObjectIdentifier(token)
        func item(_ phase: AgentPhase, _ title: String = "Supply", activity: String? = nil, isNew: Bool = false) -> DockItem {
            DockItem(DockChat(id: id, title: title, phase: phase, activity: activity, isOpen: false, isNew: isNew))
        }
        check("dock signs: yellow, red, working, none", item(.done, isNew: true).sign == .new && item(.failed).sign == .failed
              && item(.working).sign == .working && item(.done).sign == .none && item(.idle).sign == .none)
        check("dock card: what it says under the title", item(.done, isNew: true).note == "New answer" && item(.failed).note == "Something went wrong"
              && item(.working).note == "Working" && item(.working, activity: "Searching the web").note == "Searching the web" && item(.done).note == nil)
        check("dock box: VoiceOver reads the full title and the state", item(.done, "Why the integral needs + C", isNew: true).spoken == "Why the integral needs + C, New answer")
        let long = DockCard.size(item(.done, String(repeating: "a long title ", count: 40), isNew: true))
        check("dock card: a very long title stays a small card", long.width <= L.cardText + 2 + 2 * L.cardPad.width && long.height < 190
              && long.height > DockCard.size(item(.done, isNew: true)).height)
        withExtendedLifetime(token) {}
    }

    private static func dockLogoChecks(_ check: (String, Bool) -> Void) {
        let dock = ChatDock(onScreen: false)
        var opened = 0, selected: [ObjectIdentifier] = [], closed: [ObjectIdentifier] = [], saved: [UUID] = []
        dock.model.onLibrary = { opened += 1 }
        dock.model.onSelect = { selected.append($0) }
        dock.model.onClose = { closed.append($0) }
        dock.model.onOpenSaved = { saved.append($0) }
        dock.toggle()
        dock.openLibrary()
        check("dock logo: a click opens the Library and hides the strip", opened == 1 && !dock.isVisible)
        let token = NSObject(), id = ObjectIdentifier(token), old = UUID()
        dock.model.live = [DockChat(id: id, title: "Supply", phase: .done, activity: nil, isOpen: false, isNew: false)]
        dock.model.saved = [DockSaved(id: old, title: "Demand", date: Date())]
        let items = (0..<3).map(dock.model.item)
        check("dock boxes: the live chats, then the saved ones", items[0]?.isLive == true && items[1]?.id == .saved(old) && items[2] == nil && dock.model.count == 2)
        items.compactMap { $0 }.forEach { dock.model.open($0); dock.model.close($0) }
        check("dock boxes: a click opens the chat or its page in the Library, and only a live chat can be closed",
              selected == [id] && saved == [old] && closed == [id])
        withExtendedLifetime(token) {}
    }
}
