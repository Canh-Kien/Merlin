import AppKit
import SwiftUI

/// `Merlin --livecheck <dir>`: real model calls through the chat's own code path (AskModel → AskPanelController routing →
/// ClaudeSession), checked end to end, with nothing on screen.
///
/// - Nothing is shown: chats are built but never ordered in front, no screenshot is taken (the chat is told one already came
///   back empty), and every picture is drawn offscreen into a bitmap.
/// - Nothing of yours changes: Context and Rules are in-memory test values, the library and usage log are
///   throwaway ones, and nothing is saved. Your settings are only read (model, screen context).
/// - About 11 real calls; it always exits within 5 minutes. Writes raw answers (.txt) and pictures (.png) into `dir`.
@MainActor
enum LiveCheck {
    private static var failures = 0
    private static var lines: [String] = []
    private static var out = URL(fileURLWithPath: NSTemporaryDirectory())
    private static var jobs: [Job] = []
    private static var calls = 0
    private static var mathFailures: [String] = []
    private static let emptySuite = "com.kien.merlin.livecheck.empty"
    private static let rulesSuite = "com.kien.merlin.livecheck.rules"
    private static var emptySource: Settings!
    private static var rulesSource: Settings!
    private static var tempDir: URL!

    static let testContext = "My name is Priya. My cat is called Biscuit."
    static let testRules = "End every answer with the word DONE in capitals."
    static let problem = "Solve 3x^2 - 12x + 9 = 0"

    private static func log(_ s: String) {
        print(s)
        lines.append(s)
    }

    private static func check(_ name: String, _ ok: Bool) {
        log((ok ? "ok   " : "FAIL ") + name)
        if !ok { failures += 1 }
    }

    private static func note(_ s: String) { log("     " + s) }

    // MARK: - One chat

    /// A chat built the way the shortcut builds one, wired headless, plus what its `claude` process printed.
    final class Job {
        let name: String
        let chat: AskPanelController
        var initModel: String?
        var sessionID: String?
        var raws: [String] = []
        var current = ""
        var usages: [String] = []
        var models: [String] = []
        /// Names of the tools the model called (WebSearch / WebFetch), in order.
        var tools: [String] = []
        weak var tapped: ClaudeSession?

        init(name: String, chat: AskPanelController) {
            self.name = name
            self.chat = chat
        }

        var claude: ClaudeSession? {
            chat.debugSession as? ClaudeSession
        }

        var systemPrompt: String {
            (chat.debugSession as? ClaudeSession)?.startingSystemPrompt ?? ""
        }

        func attachTap() {
            guard let claude, claude !== tapped else { return }
            tapped = claude
            claude.debugLineTap = { [weak self] line in self?.take(line) }
        }

        func take(_ line: Data) {
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let type = obj["type"] as? String else { return }
            switch type {
            case "system" where obj["subtype"] as? String == "init":
                initModel = obj["model"] as? String
                sessionID = obj["session_id"] as? String
            case "assistant":
                let content = (obj["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
                for block in content where block["type"] as? String == "tool_use" {
                    if let name = block["name"] as? String { tools.append(name) }
                }
            case "stream_event":
                if let e = obj["event"] as? [String: Any], e["type"] as? String == "content_block_delta",
                   let d = e["delta"] as? [String: Any], d["type"] as? String == "text_delta", let t = d["text"] as? String {
                    current += t
                }
            case "result":
                raws.append(current)
                current = ""
                let u = obj["usage"] as? [String: Any] ?? [:]
                func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
                let used = (obj["modelUsage"] as? [String: Any]).map { Array($0.keys).sorted() } ?? []
                models.append(used.joined(separator: ","))
                let cost = (obj["total_cost_usd"] as? NSNumber)?.doubleValue ?? 0
                usages.append("in=\(n("input_tokens")) cache_write=\(n("cache_creation_input_tokens")) cache_read=\(n("cache_read_input_tokens")) out=\(n("output_tokens")) session_cost_usd=\(String(format: "%.4f", cost))")
            default:
                break
            }
        }
    }

    private static func newChat(_ name: String, text: String, image: Data? = nil) -> Job {
        var selection = Selection(text: text, appName: "Preview", context: ContextBox(resolved: nil), pid: 0, mouse: NSPoint(x: 300, y: 300))
        selection.regionImage = image
        let chat = AskPanelController(selection: selection, iconFrame: NSRect(x: 300, y: 300, width: 22, height: 22))
        chat.debugWireHeadless()
        chat.debugModel.instantText = true
        chat.debugModel.onLearnChange = nil // the toggle must not write your saved Learn setting
        let job = Job(name: name, chat: chat)
        jobs.append(job)
        return job
    }

    /// Runs one question with `personal` as the Context/Rules store (read once, when the chat's session starts).
    private static func ask(_ job: Job, personal: Settings? = nil, _ action: () -> Void) {
        Prompts.personalSource = personal ?? emptySource
        action()
        Prompts.personalSource = emptySource
        job.attachTap()
        calls += 1
    }

    /// Waits for the chat to have `turns` finished turns. The answer as shown, and the raw text the model wrote.
    private static func answer(_ job: Job, turns: Int, seconds: Double = 120) async -> (shown: String, raw: String)? {
        let start = Date()
        while Date().timeIntervalSince(start) < seconds {
            let t = job.chat.debugTurns
            if t.count >= turns, let last = t.last, last.done {
                let raw = job.raws.count >= turns ? job.raws[turns - 1] : (job.raws.last ?? "")
                let i = turns
                write("\(job.name)-turn\(i).raw.txt", raw)
                write("\(job.name)-turn\(i).shown.txt", last.answer)
                let engine = job.chat.debugEngine
                let plan = job.chat.debugPlan
                note("[\(job.name) #\(i)] engine=\(engine) plan=\(plan.map { "\($0.lean ? "lean" : "full") (\($0.why))" } ?? "-") cli-model=\(job.initModel ?? "?") answered-by=\(job.models.last ?? "?")")
                note("[\(job.name) #\(i)] \(job.usages.last ?? "no usage reported")")
                note("[\(job.name) #\(i)] → " + last.answer.replacingOccurrences(of: "\n", with: " ⏎ ").prefix(600))
                if last.isError { note("[\(job.name) #\(i)] ERROR TURN") }
                return (last.answer, raw)
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        check("\(job.name): answer #\(turns) arrived (timed out after \(Int(seconds))s)", false)
        return nil
    }

    private static var suffix = ""

    /// `name.ext` → `name<suffix>.ext`.
    private static func named(_ file: String) -> String {
        guard !suffix.isEmpty, let dot = file.firstIndex(of: ".") else { return file + suffix }
        return String(file[..<dot]) + suffix + String(file[dot...])
    }

    private static func write(_ file: String, _ text: String) {
        try? text.write(to: out.appendingPathComponent(named(file)), atomically: true, encoding: .utf8)
    }

    // MARK: - Reading the answers

    private static func words(_ s: String) -> Int { s.split { $0.isWhitespace }.count }

    private static func has(_ pattern: String, _ s: String) -> Bool {
        s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The two roots (1 and 3) given as the answer.
    private static func revealsRoots(_ s: String) -> Bool {
        (has(#"x\s*=\s*1(?![\d.])"#, s) && has(#"x\s*=\s*3(?![\d.])"#, s))
            || has(#"(?<![\d.])1\s*(?:and|or|,)\s*(?:x\s*=\s*)?3(?![\d.])"#, s) || has(#"(?<![\d.])3\s*(?:and|or|,)\s*(?:x\s*=\s*)?1(?![\d.])"#, s)
            || has(#"\{\s*1\s*,\s*3\s*\}"#, s)
    }

    private static func factored(_ s: String) -> Bool {
        has(#"\(\s*x\s*-\s*1\s*\)\s*\(\s*x\s*-\s*3\s*\)"#, s) || has(#"\(\s*x\s*-\s*3\s*\)\s*\(\s*x\s*-\s*1\s*\)"#, s)
    }

    struct MathReport {
        var display = 0, inline = 0, auto = 0
        var failed: [String] = []
        var autoFailed: [String] = []
        /// Shown text that still has a raw ^ or a \command after MathPretty: maths nobody handled.
        var leftovers: [String] = []
    }

    /// The answer through the same pieces the chat view uses: Answer.pieces → MarkdownText.segments → MathRender.blocks →
    /// paragraphs and lines → MathRender.inlinePieces (with AutoMath) → MathRender.render, at the sizes MathBlock/MathLine use.
    private static func analyse(_ answer: String) -> MathReport {
        var r = MathReport()
        // An equation that can't be typeset is shown as text (through MathPretty): check that text too.
        func fallback(_ latex: String) {
            if has(#"\^|\\[A-Za-z]+"#, MathPretty.prettify(latex)) { r.leftovers.append(latex) }
        }
        func line(_ text: String) {
            for piece in MathRender.inlinePieces(text) {
                switch piece {
                case .inline(let l), .block(let l):
                    r.inline += 1
                    if MathRender.render(l, size: 15, display: false, dark: false).image == nil { r.failed.append(l); fallback(l) }
                case .auto(let l, let raw):
                    r.auto += 1
                    if MathRender.render(l, size: 15, display: false, dark: false).image == nil { r.autoFailed.append("\(l)  (shown as: \(raw))") }
                case .text(let t):
                    let pretty = MathPretty.prettify(t)
                    if has(#"\^|\\[A-Za-z]+"#, pretty) { r.leftovers.append(t.trimmingCharacters(in: .whitespaces)) }
                }
            }
        }
        for piece in Answer.pieces(answer, hidePartial: false) {
            guard case .text(let t) = piece else { continue }
            for seg in MarkdownText.segments(t.trimmingCharacters(in: .newlines)) where !seg.isCode {
                for b in MathRender.blocks(seg.text) {
                    switch b {
                    case .block(let l):
                        r.display += 1
                        if MathRender.render(l, size: 18, display: true, dark: false).image == nil { r.failed.append(l); fallback(l) }
                    case .text(let p), .inline(let p), .auto(_, let p):
                        let tidy = p.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
                        for para in tidy.components(separatedBy: "\n\n") where !para.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            for l in MarkdownText.lines(para) { line(l.text) }
                        }
                    }
                }
            }
        }
        return r
    }

    private static func mathChecks(_ label: String, shown: String, raw: String, expectDelimiters: Bool) {
        let r = analyse(shown)
        let delimiters = raw.contains("$") || raw.contains("\\(") || raw.contains("\\[")
        note("[\(label)] maths: raw uses LaTeX delimiters=\(delimiters) ($$=\(raw.components(separatedBy: "$$").count - 1 > 0)), display=\(r.display) inline=\(r.inline) auto(AutoMath)=\(r.auto)")
        if expectDelimiters {
            check("\(label): the raw answer writes maths in $…$ / $$…$$ as the prompt asks", delimiters)
            check("\(label): MathRender finds the equations (at least one display or inline piece)", r.display + r.inline > 0)
        }
        check("\(label): every delimited equation typesets (\(r.failed.count) of \(r.display + r.inline) failed)", r.failed.isEmpty)
        for f in r.failed { note("[\(label)] did not typeset: \(f)"); mathFailures.append("\(label): \(f)") }
        if !r.autoFailed.isEmpty {
            note("[\(label)] AutoMath found \(r.autoFailed.count) it could not typeset (shown as raw text by design):")
            for f in r.autoFailed { note("    \(f)"); mathFailures.append("\(label) (auto): \(f)") }
        }
        check("\(label): no raw ^ or \\command is left in the shown text", r.leftovers.isEmpty)
        for l in r.leftovers { note("[\(label)] left raw: \(l.prefix(200))") }
    }

    // MARK: - Pictures

    private static func render(_ name: String, question: String, answer: String, footer: String, dark: Bool = false) {
        let width = AskPanelController.width - 32
        let view = VStack(alignment: .leading, spacing: 8) {
            Text(question).font(.geist(13, .semibold)).fixedSize(horizontal: false, vertical: true)
            AnswerView(text: answer, streaming: false)
            Text(footer).font(.geist(11, .medium)).foregroundStyle(Theme.inkSecondary.color)
        }
        .foregroundStyle(Theme.ink.color)
        .frame(width: width, alignment: .leading)
        .padding(16)
        .background(Color(white: dark ? 0.16 : 0.97)) // a solid backdrop: dark text snapshots read blank without one
        .environment(\.colorScheme, dark ? .dark : .light)
        // A hosted view, not ImageRenderer: display equations sit in a ScrollView, which ImageRenderer leaves blank.
        // The view is never put in a window, so nothing shows; it is drawn into a 2x bitmap.
        var image: CGImage?
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        appearance.performAsCurrentDrawingAppearance {
            let host = NSHostingView(rootView: view)
            host.appearance = appearance
            host.frame = NSRect(x: 0, y: 0, width: width + 32, height: 100)
            host.layoutSubtreeIfNeeded()
            host.frame.size.height = max(40, host.fittingSize.height)
            host.layoutSubtreeIfNeeded()
            let size = host.bounds.size
            if let rep = NSBitmapImageRep.rgba(pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2)) {
                rep.size = size
                host.cacheDisplay(in: host.bounds, to: rep)
                image = rep.cgImage
            }
        }
        let file = out.appendingPathComponent(named(name + ".png"))
        let ok = image.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }.map { (try? $0.write(to: file)) != nil } ?? false
        check("picture \(named(name + ".png")) drawn", ok)
    }

    /// The snip: known words, a number and a red circle, drawn in code.
    private static func testImage() -> Data? {
        guard let rep = NSBitmapImageRep.rgba(pixelsWide: 800, pixelsHigh: 450), let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 800, height: 450).fill()
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 54), .foregroundColor: NSColor.black]
        NSAttributedString(string: "MERLIN TEST 4729", attributes: attrs).draw(at: NSPoint(x: 40, y: 300))
        NSColor(red: 0.9, green: 0.05, blue: 0.05, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 320, y: 50, width: 180, height: 180)).fill()
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("C-snip-input.png"))
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9])
    }

    // MARK: - The run

    static func run(directory: String) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        AskPanelController.demoMode = true // belt and braces: even a shown chat could not take keys or clicks
        Motion.still = true
        out = URL(fileURLWithPath: directory, isDirectory: true)
        // Options after the folder: only=<name>,<name> (just those chats) and suffix=<text> (added to every file name,
        // so a re-run sits next to the earlier pictures instead of replacing them).
        if let i = CommandLine.arguments.firstIndex(of: "--livecheck") {
            for option in CommandLine.arguments.dropFirst(i + 2) {
                if option.hasPrefix("only=") {
                    only = option.dropFirst(5).split(separator: ",").map(String.init)
                    note("only these chats: \(only!.joined(separator: ", "))")
                } else if option.hasPrefix("suffix=") {
                    suffix = String(option.dropFirst(7))
                }
            }
        }
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-livecheck-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        Library.overrideDirectory = tempDir.appendingPathComponent("Library") // before anything touches Library.shared
        UsageLog.url = tempDir.appendingPathComponent("usage.jsonl")
        for suite in [emptySuite, rulesSuite] { UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite) }
        emptySource = Settings(defaults: UserDefaults(suiteName: emptySuite)!)
        rulesSource = Settings(defaults: UserDefaults(suiteName: rulesSuite)!)
        rulesSource.personalContext = testContext
        rulesSource.personalRules = testRules
        Prompts.personalSource = emptySource

        // Always ends, whatever happens.
        DispatchQueue.main.asyncAfter(deadline: .now() + 290) {
            check("whole run finished inside the deadline", false)
            finish()
        }

        let settings = Settings.shared
        note("settings (read only): model=\(settings.model.cliID) webSearch=\(settings.webSearch) screenContext=\(settings.screenContext)")

        Task { @MainActor in await learnClaude(); laneDone() }
        Task { @MainActor in await learnOff(); await rules(); laneDone() }
        Task { @MainActor in await mathsClaude(); laneDone() }
        redraw()
        sample()
        symbols()
        lanesLeft += 1
        Task { @MainActor in await cleanChat(); laneDone() }
        lanesLeft += 1
        Task { @MainActor in await switchCase(); laneDone() }
        for tool in StudyTool.allCases where only?.contains("tool-\(tool.rawValue)") == true {
            lanesLeft += 1
            Task { @MainActor in await toolCase(tool); laneDone() }
        }

        app.run()
        exit(0)
    }

    /// `--livecheck <dir> only=<name>,<name>` runs just those chats (e.g. only=A-off,A-rules-claude), to save calls.
    private static var only: [String]?
    private static func wanted(_ name: String) -> Bool { only?.contains(name) ?? true }

    private static var lanesLeft = 3
    private static func laneDone() {
        lanesLeft -= 1
        if lanesLeft == 0 { Task { @MainActor in await wrapUp() } }
    }

    // A. Learn off: the answer is direct.
    private static func learnOff() async {
        guard wanted("A-off") else { return }
        let job = newChat("A-off", text: problem)
        check("A: with Learn off the system prompt has no highlight rule", !job.systemPrompt.contains(Prompts.learnRule))
        ask(job) { job.chat.debugAsk("Solve it.") }
        guard let a = await answer(job, turns: 1) else { return }
        check("A: Learn off answers directly (x = 1 and x = 3)", revealsRoots(a.shown))
        check("A: no rule text leaks without Rules (doesn't end with DONE)", !endsWithDone(a.shown))
        mathChecks("A-off", shown: a.shown, raw: a.raw, expectDelimiters: true)
        render("A-learn-off", question: "Solve it.", answer: a.shown, footer: "\(job.chat.debugEngine) · cli model \(job.initModel ?? "?")")
        job.chat.debugSession?.stop()
    }

    // L. Learn mode: key words marked ==like this==. A study question, Learn on.
    static let learnQuestion = "Why does the trolley speed up, and how do I work out by how much?"
    static let learnHighlight = "A 2 kg trolley on a frictionless track is pushed by a constant 6 N force."

    private static func learnClaude() async { await learnCase("L-learn-claude")
        await learnCase("L-learn-long-claude", question: "Summarise this so I can revise from it.", highlight: longHighlight, marks: 2...8, wordLimit: 200...700, structured: true) }

    /// A dense passage: a good summary has to keep its numbers and names.
    static let longHighlight = """
    Photosynthesis happens in two linked stages inside the chloroplast. The light-dependent reactions take place on the thylakoid membranes, which are stacked into grana. Light is absorbed by chlorophyll a and b and by carotenoids in photosystem II (P680) and photosystem I (P700). In photosystem II, light energy excites electrons, which leave the chlorophyll and are replaced by electrons from the photolysis of water: 2H2O gives 4H+, 4e- and O2. The excited electrons pass along an electron transport chain of carriers including plastoquinone and cytochrome b6f, losing energy that is used to pump protons from the stroma into the thylakoid lumen. The resulting proton gradient drives ATP synthase, making ATP from ADP and inorganic phosphate; this is called photophosphorylation. In non-cyclic photophosphorylation the electrons continue to photosystem I, are excited again, and are passed through ferredoxin to NADP reductase, which reduces NADP+ to NADPH. In cyclic photophosphorylation, electrons from photosystem I return to the transport chain, producing ATP but no NADPH and no oxygen. The light-independent reactions, the Calvin cycle, occur in the stroma. First, in carbon fixation, the enzyme RuBisCO joins CO2 to the five-carbon sugar ribulose bisphosphate (RuBP), forming an unstable six-carbon compound that splits at once into two molecules of glycerate 3-phosphate (GP). Second, in reduction, each GP is reduced to triose phosphate (TP) using ATP and NADPH from the light-dependent stage. Third, in regeneration, five out of every six TP molecules are used to rebuild RuBP, which costs more ATP. For every three turns of the cycle, three CO2 are fixed, nine ATP and six NADPH are used, and one TP leaves the cycle; two TP are needed to make one glucose, so one glucose takes six turns, 18 ATP and 12 NADPH. Three factors commonly limit the rate: light intensity, which limits ATP and NADPH supply; carbon dioxide concentration, normally about 0.04 percent of air, which limits fixation; and temperature, because RuBisCO and the other enzymes work fastest around 25 to 30 degrees Celsius and denature above about 45. RuBisCO can also react with oxygen instead of CO2, a wasteful process called photorespiration that becomes worse in hot, dry conditions when stomata close.
    """

    private static func learnCase(_ name: String, question: String? = nil, highlight: String? = nil,
                                  marks: ClosedRange<Int> = 2...5, wordLimit: ClosedRange<Int>? = nil, structured: Bool = false) async {
        guard wanted(name) else { return }
        let question = question ?? learnQuestion, highlight = highlight ?? learnHighlight
        let job = newChat(name, text: highlight)
        let model = job.chat.debugModel
        model.toggleLearn()
        check("\(name): Learn is on for this chat", model.learnApplies)
        ask(job) { job.chat.debugAsk(question) }
        let system = job.systemPrompt
        write("\(name).system.txt", system)
        check("\(name): the system prompt carries the highlight rule", system.contains(Prompts.learnRule))
        note("[\(name)] the rule is \(Prompts.learnRule.count) characters, about \(Prompts.learnRule.count / 4) input tokens (an estimate, not measured)")
        guard let a = await answer(job, turns: 1) else { return }
        let marked = Highlights.split(a.raw).filter { $0.marked }.map(\.text)
        note("[\(name)] \(marked.count) marks: \(marked.map { "“\($0)”" }.joined(separator: ", "))")
        note("[\(name)] answer length: \(words(a.shown)) words")
        check("\(name): \(marks.lowerBound)-\(marks.upperBound) marks (got \(marked.count))", marks.contains(marked.count))
        if let wordLimit { check("\(name): \(wordLimit.lowerBound)-\(wordLimit.upperBound) words (got \(words(a.shown)))", wordLimit.contains(words(a.shown))) }
        if structured {
            check("\(name): opens with In short", a.shown.contains("In short:"))
            check("\(name): ends with Remember", a.shown.contains("Remember:"))
            check("\(name): uses bullets, no # headings or tables", a.raw.contains("\n- ") && !a.raw.contains("\n#") && !a.raw.contains("|--"))
            let kept = ["P680", "P700", "RuBisCO", "18", "12", "0.04", "photorespiration", "ferredoxin", "cyclic"]
            let lost = kept.filter { !a.shown.localizedCaseInsensitiveContains($0) }
            check("\(name): keeps the passage's details (lost: \(lost.isEmpty ? "none" : lost.joined(separator: ", ")))", lost.count <= 1)
        }
        check("\(name): no mark is a whole sentence (each ≤ 8 words)", marked.allSatisfy { words($0) <= 8 })
        check("\(name): no raw == is left after stripping", !Highlights.strip(a.raw).contains("=="))
        check("\(name): no mark sits inside maths or code", marked.allSatisfy { !$0.contains("$") && !$0.contains("`") })
        mathChecks(name, shown: a.shown, raw: a.raw, expectDelimiters: false)
        render(name, question: question, answer: a.shown,
               footer: "Learn on · \(job.chat.debugEngine) · cli model \(job.initModel ?? "?") · \(marked.count) marks")
        job.chat.debugSession?.stop()
    }

    /// No model call: a fixed answer with every kind of mark, drawn in light and dark (only when `only=` names `sample`).
    static let sampleAnswer = """
    A constant force gives a **==constant acceleration==**: ==Newton's second law== says $F = ma$, so $a = F/m = 6/2 = 3\\,\\text{m/s}^2$.

    1. Find the ==resultant force== on the trolley: here it is just the 6 N push, because there is no friction.
    2. Divide by the mass, in ==kilograms==, to get ==a = F/m==.
    3. Because ==a is constant==, the speed grows by the same amount every second, so $v = u + at$ and $a == b$ in code stays plain.

    Use `a == b` in code and ==**bold inside a mark**== or ==a mark long enough that it has to wrap onto the next line==, and ==unclosed
    """
    private static func sample() {
        guard only?.contains("sample") == true else { return }
        for dark in [false, true] {
            render(dark ? "sample-dark" : "sample-light", question: "Why does the trolley speed up?", answer: sampleAnswer,
                   footer: "Fixed sample, no model call · \(dark ? "dark" : "light")", dark: dark)
        }
    }

    /// No model call: draws an answer saved by an earlier run again with today's code (only when `only=` names `redraw`).
    /// Used to compare list layout before and after a change on the very same text.
    private static func redraw() {
        guard only?.contains("redraw") == true else { return }
        // (saved answer, picture name, run the maths checks on it)
        let saved = [("L-learn-claude-turn1.raw.txt", "L-learn-claude-redrawn", false),
                     ("L-learn-quick-turn1.raw.txt", "L-learn-quick-redrawn", false)]
        for (source, name, maths) in saved {
            guard let raw = try? String(contentsOf: out.appendingPathComponent(source), encoding: .utf8) else {
                check("redraw: \(source) is there from an earlier run", false)
                continue
            }
            let text = Answer.withoutMeta(raw) // what the chat shows
            if maths { mathChecks("redraw \(name)", shown: text, raw: raw, expectDelimiters: true) }
            check("redraw \(name): no ** left on screen", !shownText(text).contains("**"))
            render(name, question: learnQuestion, answer: text, footer: "Redrawn from \(source) (no model call)")
        }
    }

    /// The answer's prose as the chat shows it (markdown applied, equations as their LaTeX), to look for stray marks.
    private static func shownText(_ answer: String) -> String {
        var out = ""
        for piece in Answer.pieces(answer, hidePartial: false) {
            guard case .text(let t) = piece else { continue }
            for seg in MarkdownText.segments(t) where !seg.isCode {
                for b in MathRender.blocks(seg.text) {
                    guard case .text(let p) = b else { continue }
                    for para in p.components(separatedBy: "\n\n") {
                        for l in MarkdownText.lines(para) {
                            for ip in MathRender.inlinePieces(l.text) {
                                if case .text(let t) = ip { out += String(MarkdownText.inline(t).characters) }
                            }
                            out += "\n"
                        }
                    }
                }
            }
        }
        return out
    }

    /// One chat: a practice question, whose `claude` is killed half-way; Try again; then the work on it is marked
    /// (only when `only=` names `tool-switch`).
    private static func switchCase() async {
        guard only?.contains("tool-switch") == true else { return }
        let name = "tool-switch"
        let job = newChat(name, text: "Solving linear equations with one bracket.")
        let model = job.chat.debugModel
        model.toolLevel = { _ in 0 }
        model.onToolLevel = nil
        model.pick(.practice)
        ask(job) { job.chat.debugAsk("One question, and make its answer x = 4.") }
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        (job.chat.debugSession as? ClaudeSession)?.debugKill()
        for _ in 0..<40 where model.turns.last?.failure == nil { try? await Task.sleep(nanoseconds: 250_000_000) }
        check("\(name): a killed answer says that it failed (\(model.turns.last?.failure ?? "nothing"))", model.turns.last?.failure != nil)
        ask(job) { model.onRetry?() }
        guard let first = await answer(job, turns: 1, seconds: 100) else { return }
        check("\(name): Try again gives the question, with a covered answer", model.turns.count == 1 && Answer.hasCovered(first.shown))
        model.pick(.mark)
        ask(job) { job.chat.debugAsk("My answer to your question: x = 9. I have no working.") }
        guard let second = await answer(job, turns: 2, seconds: 100) else { return }
        check("\(name): marking knows the question", second.shown.contains("✗") && second.shown.contains("4"))
        job.chat.debugSession?.stop()
    }

    /// A photo of a page, drawn in code: a tilted sheet with handwriting on it.
    private static func handwriting(_ text: String) -> Data? {
        guard let rep = NSBitmapImageRep.rgba(pixelsWide: 900, pixelsHigh: 640), let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = ctx
        NSColor(white: 0.45, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 900, height: 640).fill()
        ctx.cgContext.translateBy(x: 60, y: 20)
        ctx.cgContext.rotate(by: 0.05)
        NSColor(white: 0.93, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 800, height: 560).fill()
        let font = NSFont(name: "BradleyHandITCTT-Bold", size: 44) ?? .systemFont(ofSize: 44)
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor(red: 0.1, green: 0.15, blue: 0.4, alpha: 1)])
            .draw(in: NSRect(x: 40, y: 30, width: 740, height: 500))
        try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("mark-photo.png"))
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.7])
    }

    private static var videoTopic: String {
        CommandLine.arguments.first { $0.hasPrefix("topic=") }.map { String($0.dropFirst(6)) } ?? "Why is the derivative of x squared 2x?"
    }

    /// One real job for a study tool (only when `only=` names it, like `tool-practice`).
    private static func toolCase(_ tool: StudyTool) async {
        let name = "tool-\(tool.rawValue)"
        let work = "Q1 (3 marks) Solve 2(x - 3) = 10.\n2x - 3 = 10\n2x = 13\nx = 6.5"
        let (text, question): (String, String) = switch tool {
        case .research: ("", "What is the UK base interest rate now, and when did it last change?")
        case .practice: ("A rise in income moves the demand curve for a normal good to the right.", "Two questions, one with a diagram.")
        case .simplify: ("Osmosis is the net movement of water molecules down a water potential gradient across a partially permeable membrane.", tool.emptyPrompt)
        case .mark: ("", tool.emptyPrompt)
        case .video: ("", videoTopic)
        }
        let job = newChat(name, text: text, image: tool == .mark ? handwriting(work) : nil)
        job.chat.debugModel.toolLevel = { $0.firstLevel }
        job.chat.debugModel.onToolLevel = nil
        job.chat.debugModel.pick(tool)
        let start = Date()
        ask(job) { job.chat.debugAsk(question) }
        guard let a = await answer(job, turns: 1, seconds: 270) else { return }
        note("[\(name)] \(Int(Date().timeIntervalSince(start))) s, tools used: \(job.tools)")
        let covered = Answer.pieces(a.shown).filter { if case .covered = $0 { return true } else { return false } }.count
        switch tool {
        case .research:
            check("\(name): it searched and linked", job.tools.contains("WebSearch") && a.shown.contains("](http"))
        case .practice:
            check("\(name): answered by Opus", job.models.last?.contains("opus") == true)
            check("\(name): two covered answers (got \(covered))", covered == 2)
            check("\(name): it drew a diagram", a.shown.contains("```svg"))
        case .simplify:
            check("\(name): 40-150 words (got \(words(a.shown)))", (40...150).contains(words(a.shown)))
        case .mark:
            check("\(name): it found the wrong line and the right answer", a.shown.contains("✗") && a.shown.contains("8"))
        case .video:
            for case .film(let script, _) in Answer.pieces(a.shown) {
                write("\(name).film.txt", script)
                let film = Film(script), lines = script.split(whereSeparator: \.isNewline).count
                note("[\(name)] “\(film.title)”: \(film.beats.count) scenes, \(FilmControls.clock(film.length)), \(lines) lines")
                check("\(name): every line of the script was read", film.beats.count + film.art.count + 1 == lines)
                check("\(name): 6-13 scenes, 40-110 seconds", (6...13).contains(film.beats.count) && (40...110).contains(film.length))
                for art in film.art.values { await art.load() }
                check("\(name): frames drawn", FilmShots.sheet(film, to: out.appendingPathComponent(named(name + "-frames.png"))))
            }
            job.chat.debugSession?.stop()
            return
        }
        render(name, question: question, answer: a.shown, footer: "\(tool.title) · \(job.models.last ?? "?")", dark: true)
        job.chat.debugSession?.stop()
    }

    /// E. A normal chat, with the CLI's debug log kept, to read the effort it used.
    private static func cleanChat() async {
        let name = "E-sonnet"
        guard wanted(name) else { return }
        let job = newChat(name, text: "Photosynthesis turns light into chemical energy.")
        let debugLog = out.appendingPathComponent(named(name + "-cli-debug.log"))
        ClaudeSession.debugExtraArguments = ["--debug-file", debugLog.path]
        ask(job) { job.chat.debugAsk("In one sentence, what does this mean?") }
        ClaudeSession.debugExtraArguments = []
        guard await answer(job, turns: 1) != nil else { return }
        try? await Task.sleep(nanoseconds: 12_000_000_000) // a side query would go out around now
        job.chat.debugSession?.stop()
        let log = (try? String(contentsOf: debugLog, encoding: .utf8)) ?? ""
        let sideQueries = log.components(separatedBy: "\n").filter { $0.contains("source=side_query") }.count
        let effort = log.components(separatedBy: "\n").filter { $0.localizedCaseInsensitiveContains("effort") }
        note("[\(name)] CLI debug log: side queries=\(sideQueries); lines about effort: \(effort.count)")
        for line in effort.prefix(6) { note("    " + String(line.prefix(220))) }
        check("\(name): no side query in the CLI's own log", sideQueries == 0)
    }

    /// No model call: which LaTeX commands models like to write SwiftMath can typeset, and what is shown when it can't
    /// (only when `only=` names `symbols`). The list is the unit tests' (`FeatureTests.symbolSamples`).
    private static func symbols() {
        guard only?.contains("symbols") == true else { return }
        for latex in FeatureTests.symbolSamples {
            let typeset = MathRender.render(latex, size: 18, display: true, dark: false).image != nil
            let shown = String(MarkdownText.inline(MathRender.fallbackText(latex)).characters)
            note("symbol \(typeset ? "TYPESETS" : "fails   ") \(latex)   → fallback shows: \(shown)")
        }
        render("symbols", question: "Each sample, then typeset", answer: FeatureTests.symbolSamples.map { "`\($0)`\n\n$$\($0)$$" }.joined(separator: "\n\n"),
               footer: "MathRender.render after substitutes (no model call)")
    }

    private static func endsWithDone(_ s: String) -> Bool {
        let tail = s.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters).union(CharacterSet(charactersIn: "*_`")))
        return tail.hasSuffix("DONE")
    }

    // A. Rules and Context reach the model and change the answer.
    private static func rules() async {
        let name = "A-rules-claude"
        guard wanted(name) else { return }
        let job = newChat(name, text: "Cats sleep for 12 to 16 hours a day.")
        var system = ""
        // Read inside: ClaudeSession works its prompt out again on every read, so read it while the test store is in place.
        ask(job, personal: rulesSource) {
            job.chat.debugAsk("What's my cat's name, and roughly how many hours a day will she sleep?")
            system = job.systemPrompt
        }
        check("\(name): Context and Rules are in the session's system prompt", system.contains(testContext) && system.contains(testRules))
        write("\(name).system.txt", system)
        guard let a = await answer(job, turns: 1) else { return }
        check("\(name): Context reached the model (it knows the cat is Biscuit)", a.shown.contains("Biscuit"))
        check("\(name): the Rule changed the answer (ends with DONE)", endsWithDone(a.shown))
        render(name, question: "What's my cat's name, and roughly how many hours a day will she sleep?", answer: a.shown,
               footer: "Rules + Context set · \(job.chat.debugEngine) · cli model \(job.initModel ?? "?")")
        job.chat.debugSession?.stop()
    }

    // B. Physics formulas.
    private static func mathsClaude() async {
        guard wanted("B-maths-claude") else { return }
        let job = newChat("B-maths-claude", text: "A simple pendulum, and a rocket leaving Earth.")
        let q = "Give the formula for the period of a simple pendulum and the formula for escape velocity, and say what each symbol means."
        ask(job) { job.chat.debugAsk(q) }
        let system = job.systemPrompt
        check("B-maths-claude: the session's system prompt asks for LaTeX", system.contains(Prompts.mathsRule))
        write("B-maths-claude.system.txt", system)
        guard let a = await answer(job, turns: 1) else { return }
        mathChecks("B-maths-claude", shown: a.shown, raw: a.raw, expectDelimiters: true)
        check("B-maths-claude: it uses a fraction or root (\\frac or \\sqrt)", a.raw.contains("\\frac") || a.raw.contains("\\sqrt"))
        render("B-maths-claude", question: q, answer: a.shown, footer: "\(job.chat.debugEngine) · cli model \(job.initModel ?? "?")")
        render("B-maths-claude-dark", question: q, answer: a.shown, footer: "\(job.chat.debugEngine) · cli model \(job.initModel ?? "?")", dark: true)
        job.chat.debugSession?.stop()
    }

    private static func wrapUp() async {
        // D. Every chat answered.
        let ids = jobs.compactMap(\.sessionID)
        note("session ids: \(ids.joined(separator: " "))")
        check("D: every chat's long-lived session answered (\(jobs.filter { !$0.raws.isEmpty }.count) of \(jobs.count))", jobs.allSatisfy { !$0.raws.isEmpty })
        if !mathFailures.isEmpty {
            note("LaTeX that did not typeset:")
            for f in mathFailures { note("  " + f) }
        }
        finish()
    }

    private static func finish() -> Never {
        for job in jobs { job.chat.debugSession?.stop() }
        Prompts.personalSource = Settings.shared
        for suite in [emptySuite, rulesSuite] { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        if let tempDir { try? FileManager.default.removeItem(at: tempDir) }
        log("real model calls sent: \(calls)")
        log(failures == 0 ? "LIVECHECK PASS" : "LIVECHECK FAIL (\(failures))")
        write("livecheck-log.txt", lines.joined(separator: "\n"))
        exit(failures == 0 ? 0 : 1)
    }
}
