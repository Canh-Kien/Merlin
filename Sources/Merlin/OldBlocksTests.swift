import AppKit

/// Chats made before graphs, quizzes, calendar cards, boards and 3D scenes were removed.
extension FeatureTests {
    static func oldBlockChecks(_ check: (String, Bool) -> Void) {
        let quiz = #"{"title":"Recap","questions":[{"q":"2 + 2?","options":["3","4"],"answer":1,"why":"Add them."}]}"#
        let event = #"{"allDay":false,"end":"2026-05-02T20:00:00Z","guessedMeridiem":false,"missingDate":false,"missingTime":false,"start":"2026-05-02T19:00:00Z","title":"Dinner with Sam"}"#
        let graph = #"{"title":"Supply and demand","x":{"label":"Quantity","min":0,"max":10},"y":{"label":"Price","min":0,"max":10},"plots":[{"name":"D","label":"Demand","y":"9-x"}]}"#
        let board = #"{"n":[{"id":"cap","t":"Price ceiling","sub":"Legal maximum","r":0}],"s":[{"c":"The government sets a maximum price.","n":["cap"]}]}"#
        let scene = #"{"p":[{"id":"n","k":"sphere"},{"k":"label","x":"Nucleus","at":[0,1.5,0]}],"cap":"An atom."}"#
        let cases: [(tag: String, json: String, words: [String])] = [
            ("quiz", quiz, ["Quiz: Recap", "1. 2 + 2?", "Answer: 4", "Add them."]),
            ("event", event, ["Calendar event: Dinner with Sam", "2026"]),
            ("graph", graph, ["Graph: Supply and demand", "Across: Quantity.", "Shows: Demand"]),
            ("board", board, ["Price ceiling: Legal maximum", "The government sets a maximum price."]),
            ("scene", scene, ["3D scene: An atom. (Nucleus)"]),
        ]
        for c in cases {
            let answer = "Look:\n```json\n<\(c.tag)>\(c.json)</\(c.tag)>\n```\nDone."
            let pieces = Answer.pieces(answer)
            let shown = pieces.compactMap { if case .text(let t) = $0 { return t }; return nil }.joined(separator: "\n")
            let all = [shown, Answer.plainText(answer)]
            check("old chat: a \(c.tag) block opens as plain words",
                  pieces.count == 1 && all.allSatisfy { out in
                      c.words.allSatisfy(out.contains) && out.contains("Look:") && out.contains("Done.")
                          && !out.contains("{") && !out.contains("<") && !out.contains("```")
                  })
        }
        check("old chat: a broken or unfinished block shows one line, never its JSON",
              Answer.plainText("A <graph>{oops</graph> B") == "A \n[a graph was shown here]\n B"
                  && Answer.plainText("Ok.\n<quiz>{\"title\":\"x") == "Ok.\n\n[a quiz was shown here]")
        check("old chat: a saved diagram tag is dropped",
              Answer.plainText("Here.\n\n<visual kind=\"diagram\" file=\"1.svg\"/>") == "Here.")
        check("old chat: XML in an answer is left as written",
              Answer.plainText("Use <event>click</event> here.") == "Use <event>click</event> here.")
        let swift = "```swift\nfunc load() -> Result<Event> {\n    return cache\n}\n```\nThen call load() once."
        check("old chat: Swift code with <Event> { is left as written",
              Answer.plainText(swift) == swift && Answer.pieces(swift, hidePartial: true) == [.text(swift)])
        let atEnd = "The type is Result<Event>"
        check("old chat: an answer that ends in <Event> keeps it", Answer.plainText(atEnd) == atEnd)
        let generic = "struct App: View { var body: some <Scene> {\n    window\n} }\nThat is all."
        check("old chat: code with <Scene> { is left as written", Answer.plainText(generic) == generic)
        let later = "Use Result<Event> {\n}\nThen:\n<event>{\"title\":\"Tea\"}</event>"
        check("old chat: code before a real block is kept",
              Answer.plainText(later) == "Use Result<Event> {\n}\nThen:\n\nCalendar event: Tea")
    }

    /// Rows about kept parts that lived in the test files of removed features.
    static func keptAfterCutChecks(_ check: (String, Bool) -> Void) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-oldsheet-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let table = "| Term | Meaning |\n|---|---|\n| Demand | What buyers will pay |"
        let sheet = Note(kind: .sheet, title: "Terms", sector: "Economics", app: "", quote: "", question: "Terms",
                         body: "Demand: What buyers will pay", name: "Terms", markup: table)
        let first = Library(directory: dir)
        first.add(sheet)
        first.flush()
        let library = Library(directory: dir)
        check("old sheet: still a kept note, and reads as its Markdown", library.notes.first?.isSheet == true
              && library.notes.first?.text == table && Notebook.markdown(library.notes[0]).contains(table))
        library.delete(note: sheet.id)
        check("old sheet: comes back from the Bin as it was", library.restore(sheet.id)
              && library.notes.first?.kind == .sheet && library.notes.first?.markup == table)

        check("rules: Context and Chat rules still use their old saved keys",
              Settings.contextKey == "personalContext" && Settings.rulesKey == "personalRules")

        let screen = NSRect(x: 0, y: 0, width: 1512, height: 944) // a 14" MacBook's visible frame, menu bar and Dock taken off
        let grown = LibraryPanel.fitted(NSRect(x: 196, y: -1245, width: 1120, height: 2189), in: screen)
        check("window: a saved frame taller than the screen comes back on it, as tall as the screen",
              screen.contains(grown) && grown.height == screen.height && grown.width == 1120)
        let normal = NSRect(x: 196, y: 122, width: 1120, height: 700)
        check("window: a frame that fits is left exactly as it was", LibraryPanel.fitted(normal, in: screen) == normal)
        let offRight = LibraryPanel.fitted(NSRect(x: 1400, y: 100, width: 1120, height: 700), in: screen)
        check("window: a frame hanging off an edge is moved in, same size", screen.contains(offRight) && offRight.size == normal.size)
        let small = LibraryPanel.fitted(NSRect(x: 0, y: 0, width: 1120, height: 700), in: NSRect(x: 0, y: 0, width: 800, height: 480))
        check("window: on a screen smaller than the smallest window, it fills the screen", small == NSRect(x: 0, y: 0, width: 800, height: 480))
    }
}
