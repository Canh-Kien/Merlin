import AppKit

extension FeatureTests {
    /// The ask box above a highlight: where it goes, when it closes and what it sends. No window is put on screen.
    static func askBoxChecks(_ check: (String, Bool) -> Void) {
        let screen = NSRect(x: 0, y: 0, width: 1000, height: 800), size = AskBox.size
        func origin(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) -> NSPoint {
            AskBox.origin(from: NSPoint(x: a.0, y: a.1), to: NSPoint(x: b.0, y: b.1), in: screen)
        }
        check("ask box: above the words, a little left of where they start", origin((300, 400), (500, 400)) == NSPoint(x: 288, y: 415))
        check("ask box: a drag either way gives the same spot", origin((500, 400), (300, 400)) == origin((300, 400), (500, 400)))
        check("ask box: several lines, above the first one", origin((300, 460), (500, 400)).y == 475)
        check("ask box: under the words when the top of the screen is in the way",
              origin((300, 790), (500, 770)).y == 770 - 15 - size.height)
        check("ask box: stays on screen at both sides",
              origin((2, 400), (40, 400)).x == 4 && origin((990, 400), (998, 400)).x == 1000 - size.width - 4)

        func anchor(_ x: CGFloat, _ y: CGFloat) -> NSRect { AskBox.anchor(at: NSPoint(x: x, y: y), in: screen) }
        check("ask box: the chat opens below the words", anchor(300, 400) == NSRect(x: 308, y: 362, width: 30, height: 30))
        check("ask box: the chat stays on the words' screen at its edges",
              screen.contains(anchor(999, 400)) && screen.contains(anchor(300, 1)) && screen.contains(anchor(999, 799)))

        check("ask box: a click elsewhere always closes it", AskBox.closes(on: .click, draft: "half a question", hasKeyboard: true))
        check("ask box: a scroll or a key closes an untouched box",
              AskBox.closes(on: .scroll, draft: "", hasKeyboard: false) && AskBox.closes(on: .key, draft: "", hasKeyboard: false))
        check("ask box: a scroll keeps a box in use",
              !AskBox.closes(on: .scroll, draft: "why", hasKeyboard: false) && !AskBox.closes(on: .scroll, draft: "", hasKeyboard: true))

        let box = AskBox()
        let selection = Selection(text: "a highlighted line", appName: "Safari", context: ContextBox(resolved: nil),
                                  pid: 0, mouse: .zero)
        var asked: [String] = []
        var room = false
        box.onAsk = { _, question, _ in asked.append(question); return room }
        box.prepare(selection, at: NSPoint(x: 100, y: 100), in: screen)
        box.model.draft = "  why?  "
        box.submit()
        check("ask box: with no room for a chat it keeps your question", box.isHolding && box.model.draft == "  why?  ")
        room = true
        box.submit()
        box.submit()
        check("ask box: sends the trimmed question once, then closes", asked == ["why?", "why?"] && !box.isHolding)
        box.prepare(selection, at: .zero, in: screen)
        check("ask box: a new highlight starts with an empty field", box.model.draft.isEmpty)
        box.submit()
        check("ask box: an empty Return just opens the chat", asked.last == "" && !box.isHolding)
    }
}
