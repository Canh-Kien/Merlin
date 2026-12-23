import AppKit
import Foundation

/// Pictures in answers: found in the text, cleaned, named, and asked for in the prompt. (Drawing one needs a web view: see `--uishots`.)
enum DrawingTests {
    static let cat = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 240 200"><title>A cat with a heart</title>\
    <rect width="240" height="200" fill="#dfe8f5"/><g fill="#fffaf5" stroke="#3b3434" stroke-width="3.5" stroke-linejoin="round">\
    <path d="M88 128Q74 182 98 180L142 180Q166 182 152 128Z"/><path d="M66 84L70 36Q92 44 102 58M138 58Q150 44 170 36L174 84"/>\
    <ellipse cx="120" cy="96" rx="62" ry="46"/></g><circle cx="98" cy="98" r="5" fill="#2b2525"/><circle cx="142" cy="98" r="5" fill="#2b2525"/>\
    <path d="M112 110q4 5 8 0q4 5 8 0" fill="none" stroke="#2b2525" stroke-width="3" stroke-linecap="round"/>\
    <path d="M120 172C84 150 100 130 120 146C140 130 156 150 120 172Z" fill="#f2808f" stroke="#3b3434" stroke-width="3"/></svg>
    """

    static func run(_ check: (String, Bool) -> Void) {
        let fenced = "Here it is.\n\n```svg\n\(cat)\n```\n\nIt holds a heart."
        check("picture: an svg block is a picture between its words",
              Drawing.parts(fenced) == [.prose("Here it is."), .picture(svg: cat, done: true), .prose("It holds a heart.")])
        check("picture: whatever the block is called", ["xml", "html", ""].allSatisfy { Drawing.parts("```\($0)\n\(cat)\n```") == [.picture(svg: cat, done: true)] })
        check("picture: an SVG with no block around it", Drawing.parts("Here:\n\(cat)\nDone.") == [.prose("Here:"), .picture(svg: cat, done: true), .prose("Done.")])
        let page = "```html\n<!doctype html>\n<body>\n\(cat)\n</body>\n```"
        check("picture: a web page with an SVG in it stays code", Drawing.parts(page).count == 1 && { if case .code = Drawing.parts(page)[0] { return true }; return false }())
        let talk = "Use the `<svg>` tag, or <svg> in HTML."
        check("picture: words about the tag stay words", Drawing.parts(talk) == [.prose(talk)] && Drawing.parts(talk, streaming: true) == [.prose(talk)])
        check("picture: other code stays code", Drawing.parts("Hi\n```swift\nlet s = 1\n```") == [.prose("Hi"), .code("let s = 1")])

        // While it comes in: never raw code on screen, and the same place in the answer from the first letters to the end.
        var flashes = 0, moved = 0
        for n in stride(from: 1, through: fenced.count, by: 1) {
            let parts = Drawing.parts(String(fenced.prefix(n)), streaming: true)
            if parts.contains(where: { if case .code = $0 { return true }; return false }) { flashes += 1 }
            if let i = parts.firstIndex(where: { if case .picture = $0 { return true }; return false }), i != 1 { moved += 1 }
        }
        check("picture: no code flashes while it is written (\(flashes)), and it stays in place (\(moved))", flashes == 0 && moved == 0)
        let half = "Here:\n```svg\n" + cat.prefix(200)
        check("picture: still being written", { if case .picture(_, false) = Drawing.parts(half, streaming: true).last { return true }; return false }())
        check("picture: finished, though the answer ended before the block did", Drawing.parts("```svg\n\(cat)") == [.picture(svg: cat, done: true)])
        check("picture: an empty new block doesn't undo the one before it", Drawing.parts("```svg\n\(cat)\n```\n```", streaming: true) == [.picture(svg: cat, done: true)])
        var wrong = 0
        for code in ["```swift\nlet s = 1\n```", "```sql\nselect 1\n```", "```html\n<!-- hi -->\n<p>x</p>\n```", "```html\n<section>x</section>\n```"] {
            for n in 1...code.count where Drawing.parts(String(code.prefix(n)), streaming: true).contains(where: { if case .picture = $0 { return true }; return false }) { wrong += 1 }
        }
        check("picture: other code never looks like one while it comes in", wrong == 0)
        let began = Date()
        _ = Drawing.parts("```html\n" + String(repeating: "<!-- a --> ", count: 400) + "<p>x</p>\n```")
        check("picture: many comments don't hold the app up", Date().timeIntervalSince(began) < 0.5)
        check("picture: a comment and an XML line before it", Drawing.parts("```xml\n<?xml version=\"1.0\"?>\n<!-- a cat -->\n\(cat)\n```") == [.picture(svg: cat, done: true)])
        check("picture: the bubble keeps its width from the first tag to the end",
              [half, "Here:\n```svg\n" + cat.prefix(600)].allSatisfy { Drawing.isMostlyPicture($0, streaming: true) } && Drawing.isMostlyPicture(fenced, streaming: false)
              && !Drawing.isMostlyPicture(talk, streaming: false) && !Drawing.isMostlyPicture(fenced + String(repeating: " word", count: 100), streaming: false))
        check("picture: an answer stopped half way shows what there is", { if case .code = Drawing.parts(half).last { return true }; return false }())

        check("picture: its shape is known from the first tag", Drawing.aspect(cat) == 1.2 && Drawing.aspect(String(cat.prefix(70))) == 1.2
              && Drawing.aspect("<svg width='300px' height=\"100\">") == 3 && Drawing.aspect("<svg>") == 1 && Drawing.aspect("<svg viewBox=\"0 0 9000 1\">") == 4)
        check("picture: its name", Drawing.title(cat) == "A cat with a heart" && Drawing.title("<svg><title>Supply &amp; demand</title></svg>") == "Supply & demand" && Drawing.title("<svg/>") == nil)
        check("picture: a safe file name", Drawing.fileName("a/b: c") == "a b  c.png" && Drawing.fileName(nil) == "Askling picture.png" && Drawing.fileName("../..") == "Askling picture.png")

        // Cleaning.
        let good = Drawing.clean(cat) ?? ""
        check("picture: a good one keeps its shapes", good.contains("<ellipse") && good.contains("viewBox=\"0 0 240 200\"") && good.contains("#f2808f"))
        let bad = """
        <?xml version="1.0"?><!DOCTYPE svg [<!ENTITY x SYSTEM "file:///etc/passwd">]><svg xmlns="http://www.w3.org/2000/svg" width="10" height="20" onload="go()">\
        <script>go()</script><style>@import 'https://evil.example/a.css';</style><image href="https://evil.example/i.png"/>\
        <foreignObject><iframe src="https://evil.example"/></foreignObject><a xlink:href="https://evil.example"><rect fill="url(https://evil.example/f)" width="4"/></a>\
        <rect style="fill:u\\72l(https://evil.example/g)" height="5"/><rect fill="url(#g)" onclick="go()"/><use href="#g"/></svg>
        """
        let safe = Drawing.clean(bad) ?? "none"
        check("picture: nothing in it can run or reach out", safe != "none" && !["evil", "go()", "script", "foreignObject", "iframe", "ENTITY", "passwd", "<image", "@import"].contains { safe.contains($0) })
        let page2 = "<svg viewBox=\"0 0 9 9\"><title><![CDATA[x><meta http-equiv=\"refresh\" content=\"0;url=https://evil.example\">]]></title>"
            + "<meta http-equiv=\"refresh\" content=\"9;url=https://evil.example\"/><h:base xmlns:h=\"http://www.w3.org/1999/xhtml\" href=\"https://evil.example\"/>"
            + "<g><form action=\"https://evil.example\"/><text>a<![CDATA[><meta>]]></text></g><style><![CDATA[.a{fill:red}]]></style><rect class=\"a\" width=\"3\"/></svg>"
        let safe2 = Drawing.clean(page2) ?? "none"
        check("picture: no HTML gets through that could send the page away", safe2.contains("<rect") && safe2.contains("fill:red")
              && !["evil", "<meta", "base", "form", "CDATA", "title"].contains { safe2.contains($0) })
        check("picture: links inside itself stay, and it gets a viewBox", safe.contains("url(#g)") && safe.contains("href=\"#g\"") && safe.contains("viewBox=\"0 0 10.0 20.0\""))
        check("picture: a loose & is mended, broken code is not drawn", Drawing.clean("<svg viewBox=\"0 0 1 1\"><text>Q&A&nbsp;</text></svg>") != nil
              && Drawing.clean("<svg><rect></svg>") == nil && Drawing.clean("<html/>") == nil)
        let loose = Drawing.clean("<svg viewBox=\"0 0 9 9\"><!-- --- Roof --- --><text>x < 5 &rarr; 90&deg;</text><text><tspan>a</tspan> <tspan>b</tspan></text></svg>") ?? "none"
        check("picture: loose comments, signs and spaces are kept right", loose.contains("x &lt; 5 → 90°") && loose.contains("</tspan> <tspan>") && !loose.contains("Roof"))
        check("picture: the page it is drawn on lets nothing load", Drawing.page(good).contains("default-src 'none'"))

        // Everywhere the answer is used as words.
        check("picture: a few words in prompts, search and copies", Answer.plainText(fenced) == "Here it is.\n\n[Picture: A cat with a heart]\n\nIt holds a heart.")
        let kept = Answer.plainText(fenced, keepPictures: true)
        check("picture: a kept answer still has it", Drawing.parts(kept) == Drawing.parts(fenced))
        check("picture: an answer without one reads as before", Answer.plainText("Just **words**.", keepPictures: true) == Answer.plainText("Just **words**."))
        check("picture: the chat's hidden name line is still found after one", Answer.meta(in: fenced + "\n<meta title=\"Cat drawing\" sector=\"Art\"/>")?.title == "Cat drawing")
        check("picture: every chat knows it can draw", [true, false].allSatisfy { Prompts.system(webSearch: $0, features: []).contains(Prompts.drawRule) })

        let model = AskModel(selection: Selection(text: "", appName: "Safari", context: ContextBox(resolved: nil), pid: 0, mouse: .zero), footnote: "")
        model.turns = [fenced, fenced, "Fine."].map { AskModel.Turn(question: "Draw a cat", answer: $0, done: true) }
        let past = model.earlierExchanges(excludingNewest: false).map(\.answer)
        check("picture: a chat that starts again takes only its newest picture along as code", !past[0].contains("<svg") && past[1].contains(cat) && past[2] == "Fine.")

        // The Library's window.
        let old = NSRect(x: 178, y: 89, width: 1120, height: 780), tight = LibraryPanel.tightened(old)
        check("library: the old window size is tightened around its middle", tight.size == LibraryPanel.usual && tight.midX == old.midX && tight.midY == old.midY)
        let small = NSRect(x: 5, y: 5, width: 930, height: 540)
        check("library: a smaller window is left alone", LibraryPanel.tightened(small) == small)
        check("library: at its usual size three cards fit, and the settings fill the page",
              LibGrid.columns(width: LibraryPanel.usual.width - 209 - 32, minimum: 200) == 3 && LibraryPanel.usual.width - 209 - 64 <= LibrarySettingsView.columnWidth)
    }
}
