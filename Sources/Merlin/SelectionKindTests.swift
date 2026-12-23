import Foundation

extension FeatureTests {
    /// The icon beside the highlighted quote, and the popup's status line.
    static func selectionKindChecks(_ check: (String, Bool) -> Void) {
        func all(_ kind: SelectionKind, _ samples: [String]) -> Bool {
            let wrong = samples.filter { SelectionKind.of($0) != kind }
            if !wrong.isEmpty { print("  not \(kind.title): \(wrong)") }
            return wrong.isEmpty
        }
        check("kind: links", all(.link, ["https://docs.swift.org/swift-book", "www.example.com", "github.com/apple/swift",
                                         "mailto:someone@example.com", "  HTTPS://Example.org/a?b=1  "]))
        check("kind: code", all(.code, ["let total = items.reduce(0, +)", "def area(r):", "print(\"hi\")", "array.map(double)",
                                        "if (a != b && c) {", "for i in range(3):\n    total += i", "git push origin main",
                                        "import SwiftUI", "<div class=\"card\">"]))
        check("kind: maths", all(.maths, ["x^2 + 3x = 4", "E = mc²", "∫ x dx", "\\frac{1}{2}mv^2", "3x + 4 = 10"]))
        check("kind: ordinary text", all(.text, ["A closure captures the variables around it by reference.", "main.swift",
                                                 "e.g. the price of bread", "In 2026 = the year we ship, everyone agreed on the plan.",
                                                 "Return to the main menu; then press start.", "See (figure 2) for details.",
                                                 "Germany lost territory and agreed to pay reparations.", ""]))

        check("kind: two-word terms and prose punctuation stay text", all(.text, [
            "public goods", "private sector", "import tariffs", "class interval", "class struggle",
            "The causes were threefold: taxes, war and famine;", "The area is 5 km².", "Settings → Appearance",
            "UK GDP grew 0.6% (Q1), up ≈ £4bn", "for example in this case:", "While some argue the opposite:", "The treaty was signed in 1919;"]))
        check("kind: common Python", all(.code, [
            "print(x)", "for i in range(10):", "if x > 0:", "else:", "total = total + 1", "max_value = 0",
            "for item in items:\n    print(item)", "while count < 10:", "x = 5;", "struct Point {"]))
        check("kind: formulas with letters only", all(.maths, [
            "F = ma", "V = IR", "PV = nRT", "y = mx + c", "λ = v/f", "GDP = C + I + G + (X - M)",
            "A = {1, 2, 3}", "x^{2}", "{\\displaystyle E=mc^{2}}"]))

        // A highlight comes from any web page: a crafted line must not stall the popup.
        let started = Date()
        for hostile in ["if " + String(repeating: "(", count: 2000), "a(" + String(repeating: "\"", count: 2000),
                        "while " + String(repeating: "==", count: 1000), "x" + String(repeating: " x", count: 1000) + " {"] {
            _ = SelectionKind.of(hostile)
        }
        check("kind: a hostile long line is judged quickly", Date().timeIntervalSince(started) < 0.5)

        let selection = Selection(text: "github.com/apple/swift", appName: "Safari", context: ContextBox(resolved: nil), pid: 0, mouse: .zero)
        let model = AskModel(selection: selection, footnote: "")
        check("kind: the popup knows its own selection's kind", model.selectionKind == .link)
        check("status: a new chat has nothing to say", model.statusLine.isEmpty)
        model.turns = [AskModel.Turn(question: "q")]
        model.isStreaming = true
        check("status: thinking before the first word", model.statusLine == "Thinking…")
        model.status = "Searching the web"
        check("status: live activity, with its dots", model.statusLine == "Searching the web…")
        model.status = nil
        model.turns[0].answer = "Because"
        check("status: answering once words arrive", model.statusLine == "Answering…")
        model.isStreaming = false
        model.turns[0].done = true
        check("status: nothing again once it is done", model.statusLine.isEmpty && model.beings == .ready)
        model.turns[0].failure = "x"
        check("status: the beings show an error", model.beings == .failed)
    }
}
