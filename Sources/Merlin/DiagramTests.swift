import AppKit
import Foundation

/// The list of diagrams: the right recipe for a question, and none when it isn't about one.
enum DiagramTests {
    static func run(_ check: (String, Bool) -> Void) {
        let all = DiagramKind.all
        check("diagrams: every kind has its own name and a short recipe (\(all.count))",
              all.count >= 70 && Set(all.map(\.name)).count == all.count && all.allSatisfy { (60...460).contains($0.how.count) })
        let lost = all.filter { kind in !DiagramKind.matching(kind.example).contains { $0.name == kind.name } }.map(\.name)
        check("diagrams: each example question gets its own recipe \(lost)", lost.isEmpty)
        let plain = ["Hi", "Thanks!", "What is the capital of Peru?", "What does \"ephemeral\" mean?", "What is 15% of 240?", "Is a tomato a fruit?",
                     "How do you say thank you in Russian?", "Write a short email to my teacher saying I am ill.", "Explain this more simply.",
                     "What does this mean?", "Is my answer right?", "Fix the grammar in this sentence.", "Who wrote Hamlet?", "Go deeper on that."]
        let noisy = plain.filter { DiagramKind.note(for: $0) != nil }
        check("diagrams: other questions get no recipe \(noisy)", noisy.isEmpty)
        check("diagrams: two recipes at most", DiagramKind.matching(all.map(\.example).joined(separator: " ")).count == DiagramKind.most)
        check("diagrams: the highlight counts when the question names nothing",
              DiagramKind.matching("Explain this.", selection: "Demand-pull inflation happens when aggregate demand rises.").map(\.name) == ["Aggregate demand and supply"]
              && DiagramKind.matching("Draw a pie chart of this.", selection: "Demand-pull inflation happens when aggregate demand rises.").first?.name == "Pie chart")
        let first = Prompts.first(app: "Safari", selection: "", context: nil, question: "Draw a food web of a pond.")
        check("diagrams: the recipe goes with the question, which stays last", first.contains("(Food web)") && first.hasSuffix("Question: Draw a food web of a pond."))
        check("diagrams: a message without recipes stays without", !Prompts.first(app: "Safari", selection: "", context: nil, question: "Draw a food web of a pond.", diagrams: false).contains("(Food web)"))
        check("diagrams: a question without one is sent as before", Prompts.first(app: "Safari", selection: "", context: nil, question: "Hi").components(separatedBy: "\n\n").count == 3)
        check("diagrams: every chat knows the textbook look, and that a picture is explained part by part",
              Prompts.drawRule.contains(Prompts.drawLook) && Prompts.drawRule.contains(Prompts.drawParts) && Prompts.drawLook.contains("textbook") && Prompts.drawLook.contains("One thing keeps one colour")
              && Prompts.drawLook.contains(Prompts.drawSolid) && StudyTool.video.rule(level: 1).contains("isometric view"))
        let near = ["How does inheritance work in Python?", "Which guitar chord comes after G?", "What is the structure of a PEEL paragraph?", "How big is the workforce of Spain?",
                    "What does leverage mean?", "What is the heart of this poem?", "Can I get an extension for my essay?", "What was the best moment in history?",
                    "Do flu injections hurt?", "What is a dominant strategy in chess?", "Explain dynamic equilibrium in chemistry."]
        let wrong = near.filter { DiagramKind.note(for: $0) != nil }
        check("diagrams: words that only look like one get no recipe \(wrong)", wrong.isEmpty)
        check("diagrams: one passing word in a highlight is not enough", DiagramKind.note(for: "Explain this.", selection: "The class hierarchy lets a Dog inherit from Animal.") == nil)
        let began = Date()
        for _ in 0..<20 { _ = DiagramKind.matching("Why?", selection: String(repeating: "price of a wave in the cell ", count: 400)) }
        check("diagrams: a long highlight doesn't hold the app up", Date().timeIntervalSince(began) < 1)
    }

    /// `--diagramlist <file.json> [cases.json]`: the exact prompt and first message for every example question, or for your own cases
    /// (name, question, and if you like selection, context, rules, learn, style, tool, shot), to try with a real model.
    @MainActor static func list(to file: String, cases: String?) {
        let own = cases.flatMap { FileManager.default.contents(atPath: $0) }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: String]] }
        let sent = (own ?? DiagramKind.all.map { ["name": $0.name, "question": $0.example] }).map { c -> [String: String] in
            let question = c["question"] ?? "", selection = c["selection"] ?? "", tool = c["tool"].flatMap(StudyTool.init(rawValue:))
            var features = Prompts.features(question: question, selection: selection)
            let style = c["style"].map { id in TeachingStyle.starters.first { $0.id == id } ?? TeachingStyle(id: "own", name: "Own", rule: id, line: "") }
            if c["learn"] != nil || style != nil { features.insert(.learn) }
            if let tool { features.formUnion(tool.features) }
            let block = Prompts.personalBlock(context: c["context"] ?? "", rules: c["rules"] ?? "")
            let system = [Prompts.system(webSearch: true, features: features, blank: selection.isEmpty && c["snip"] == nil, look: c["look"] != nil, teach: style?.sent ?? Prompts.learnRule), block, tool?.rule(level: 1) ?? ""].filter { !$0.isEmpty }.joined(separator: "\n\n")
            let message = Prompts.first(app: "Safari", selection: selection, context: nil, question: question, hasScreenshot: c["shot"] != nil, hasSnip: c["snip"] != nil,
                                        diagrams: style?.id != TeachingStyle.hintsID && (tool == nil || tool == .practice || tool == .video)) + Prompts.languageNote(rules: c["rules"] ?? "")
            return ["name": c["name"] ?? question, "message": message, "system": system,
                    "kinds": DiagramKind.matching(question, selection: selection).map(\.name).joined(separator: ", ")]
        }
        try? JSONEncoder().encode(sent).write(to: URL(fileURLWithPath: file))
    }

    /// `--diagramshots <pictures.json> <dir>`: a list of SVGs, drawn as the chat draws them. No window, no model call.
    @MainActor static func render(_ file: String, to dir: String) {
        guard let data = FileManager.default.contents(atPath: file), let svgs = try? JSONDecoder().decode([String].self, from: data) else { return print("no pictures in \(file)") }
        let out = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var done = false, failed: [Int] = []
        Task {
            for (i, svg) in svgs.enumerated() {
                if let image = await DrawingRenderer.shared.image(for: svg), let png = Drawing.png(image) {
                    try? png.write(to: out.appendingPathComponent(String(format: "%03d.png", i)))
                } else { failed.append(i) }
            }
            done = true
        }
        while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        print("drawn \(svgs.count - failed.count) of \(svgs.count), failed \(failed)")
    }
}
