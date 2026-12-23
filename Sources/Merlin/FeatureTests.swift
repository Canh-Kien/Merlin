import AppKit
import SwiftUI

/// Unit checks for the library, notebook, quiz and (later) the other newer features. Run by `Merlin --unittest`.
enum FeatureTests {
    static func run(_ check: (String, Bool) -> Void) {
        library(check)
        answers(check)
        voiceUnitChecks(check)
        oneShotChecks(check)
        routerChecks(check)
        uiFixChecks(check)
        keptChecks(check)
        DrawingTests.run(check)
        binChecks(check)
        MainActor.assumeIsolated { headerPressChecks(check) }
        closeDeleteChecks(check)
        starChecks(check)
        libraryPageChecks(check)
        mathChecks(check)
        migrationChecks(check)
        keybindChecks(check)
        selectionKindChecks(check)
        askBoxChecks(check)
        oldBlockChecks(check)
        keptAfterCutChecks(check)
        tokenChecks(check)
        namingChecks(check)
        tableChecks(check)
        chatStarChecks(check)
        MainActor.assumeIsolated { chatSizeChecks(check) }
        MainActor.assumeIsolated { toolChecks(check) }
        MainActor.assumeIsolated { filmChecks(check) }
        themeChecks(check)
        sectorChecks(check)
        librarySettings(check)
        personalAndLearn(check)
        highlightChecks(check)
        quickMathsAndLists(check)
        cleanSpawnsAndMaths(check)
    }

    // MARK: - Maths questions, and list continuation lines

    private static func quickMathsAndLists(_ check: (String, Bool) -> Void) {
        let maths = Prompts.features(question: "What is the quadratic formula, and how would I use it on 2x^2 + 3x - 2 = 0?", selection: "the quadratic formula")
        let plain = Prompts.features(question: "Explain this more simply.", selection: "A closure captures the variables around it by reference, so a later change is visible inside it.")
        check("quick maths: the test questions are read as maths / not maths", maths.contains(.maths) && !plain.contains(.maths))

        // A step's indented continuation lines line up with the step's text (an empty marker), wrapped lines included.
        let step = MarkdownText.lines("3. **Factor the quadratic**\n   Find two numbers. Those are −1 and −3, so:\n   (x − 1)(x − 3) = 0")
        check("lists: indented lines under a step get an empty marker and lose their leading spaces",
              step.count == 3 && step[0].marker == "3." && step[1].marker == "" && step[1].text == "Find two numbers. Those are −1 and −3, so:"
              && step[2].marker == "" && step[2].text == "(x − 1)(x − 3) = 0")
        let alone = MarkdownText.lines("   Dividing both sides by 3 leaves:\n   x² − 4x + 3 = 0")
        check("lists: an indented paragraph after a step (its own paragraph) is aligned the same way",
              alone.map(\.marker) == ["", ""] && alone[0].text == "Dividing both sides by 3 leaves:")
        let prose = MarkdownText.lines("Plain line\nnext line\n- item\n\tTabbed on")
        check("lists: plain lines still join, bullets still get •, a tab-indented line is aligned too",
              prose.count == 3 && prose[0].marker == nil && prose[0].text == "Plain line\nnext line"
              && prose[1].marker == "•" && prose[2].marker == "" && prose[2].text == "Tabbed on")
        check("lists: one leading space is not an indent", MarkdownText.lines(" x").first?.marker == nil)
    }

    // MARK: - A clean environment for `claude`, LaTeX SwiftMath lacks, bold around maths, quick-chat maths follow-ups

    /// LaTeX that models like to write. Each must typeset (some through `MathRender.substitutes`), and its fallback text
    /// must never show a raw \command. Also drawn by `--livecheck <dir> only=symbols`.
    static let symbolSamples = [
        #"x = 1 \checkmark"#, #"a > b \implies a + 1 > b"#, #"a = b \iff b = a"#, #"\therefore x = 2"#, #"\because x > 0"#,
        #"v = 3\text{ m/s}"#, #"\boxed{x = 3}"#, #"\dfrac{1}{2}"#, #"\tfrac{1}{2}"#, #"a \cdot b"#, #"a \times b"#,
        #"\pi \approx 3.14"#, #"x \neq 0"#, #"x \leq 1"#, #"x \geq 1"#, #"90\degree"#, #"90^\circ"#, #"\mathrm{kg}"#,
        #"x = 1 \quad y = 2"#, #"x\,\mathrm{m}"#, #"\left( \frac{a}{b} \right)"#,
        #"\begin{aligned} x &= 1 \\ y &= 2 \end{aligned}"#, #"f(x) = \begin{cases} 1 & x > 0 \\ 0 & x \le 0 \end{cases}"#,
    ]

    private static func cleanSpawnsAndMaths(_ check: (String, Bool) -> Void) {
        // 1. What a launching Claude app leaves in the environment never reaches `claude`.
        let inherited = ["CLAUDE_CODE_ENTRYPOINT": "claude-desktop", "CLAUDE_EFFORT": "high", "CLAUDECODE": "1",
                         "CLAUDE_CODE_SESSION_ID": "s", "AI_AGENT": "1", "BAGGAGE": "b", "COMPACT_PLUS_PRIMARY_BACKEND": "c",
                         "ANTHROPIC_BASE_URL": "http://127.0.0.1:1", "ANTHROPIC_API_KEY": "k", "PATH": "/usr/bin:/bin",
                         "HOME": "/Users/test", "LANG": "en_GB.UTF-8", "LC_ALL": "en_GB.UTF-8", "MY_CLAUDE_NOTE": "x"]
        let kept = ClaudeSession.childEnvironment(inherited)
        check("spawn: CLAUDE*, AI_AGENT, BAGGAGE and COMPACT_PLUS* are dropped; ANTHROPIC_*, PATH, HOME, locale stay",
              Set(kept.keys) == ["ANTHROPIC_BASE_URL", "ANTHROPIC_API_KEY", "PATH", "HOME", "LANG", "LC_ALL", "MY_CLAUDE_NOTE"]
              && kept["PATH"] == "/usr/bin:/bin" && kept["ANTHROPIC_BASE_URL"] == "http://127.0.0.1:1")
        let testCopy = ClaudeSession.childEnvironment(["HOME": "/Users/test", "CFFIXED_USER_HOME": "/tmp/fake", "MERLIN_UI_TEST": "1", "PATH": "/usr/bin"])
        check("spawn: a UI-test copy's claude gets the real HOME and neither CFFIXED_USER_HOME nor MERLIN_UI_TEST",
              testCopy == ["HOME": "/Users/test", "PATH": "/usr/bin"])
        check("spawn: realHome is HOME only when CFFIXED_USER_HOME is set, else NSHomeDirectory()",
              ClaudeSession.realHome(["HOME": "/Users/test", "CFFIXED_USER_HOME": "/tmp/fake"]) == "/Users/test"
              && ClaudeSession.realHome(["HOME": "/Users/other"]) == NSHomeDirectory()
              && ClaudeSession.realHome(["CFFIXED_USER_HOME": "/tmp/fake"]) == NSHomeDirectory())
        check("uitest: the Test menu lists the three windows", MerlinUITest.menuTitles == ["Open Library", "Open Ask", "Open Settings"])
        check("uitest: the switch is on only for MERLIN_UI_TEST=1",
              MerlinUITest.isOn(["MERLIN_UI_TEST": "1"]) && !MerlinUITest.isOn([:]) && !MerlinUITest.isOn(["MERLIN_UI_TEST": "0"]))
        let spawned = ClaudeSession.cliProcess("/usr/bin/true", arguments: []).environment ?? [:]
        check("spawn: a real cliProcess carries none of this process's CLAUDE* variables",
              !spawned.keys.contains { $0.hasPrefix("CLAUDE") || $0 == "AI_AGENT" || $0 == "BAGGAGE" } && spawned["PATH"] != nil)

        // 2. LaTeX SwiftMath lacks: mapped, and a fallback is always readable.
        let failing = symbolSamples.filter { MathRender.render($0, size: 18, display: true, dark: false).image == nil }
        check("symbols: every common command typesets (\(failing.isEmpty ? "all" : "failing: " + failing.joined(separator: " | ")))", failing.isEmpty)
        check("symbols: \\checkmark comes out of the equation and shows as a ✓ after it",
              MathRender.prepared(#"3 - 12 + 9 = 0 \checkmark"#) == ("3 - 12 + 9 = 0", " ✓")
              && MathRender.render(#"3 - 12 + 9 = 0 \checkmark"#, size: 15, display: false, dark: false).after == " ✓")
        check("symbols: \\dfrac, \\tfrac, \\implies, \\therefore, \\because and \\boxed are rewritten",
              MathRender.prepared(#"\dfrac{1}{2} \tfrac{1}{3} \implies \boxed{x}"#).latex == #"\frac{1}{2} \frac{1}{3} \Longrightarrow x"#
              && MathRender.prepared(#"\therefore x"#).latex == #"\text{therefore }x"#
              && MathRender.prepared(#"\because x"#).latex == #"\text{because }x"#)
        check("symbols: plain maths without a backslash is left alone", MathRender.prepared("x^2 + 1") == ("x^2 + 1", ""))
        func shown(_ latex: String) -> String { String(MarkdownText.inline(MathRender.fallbackText(latex)).characters) }
        let broken = [#"\frac{"#, #"x = \unknowncmd{y} + \surd"#, #"3(1)^2 - 12 = 0 \checkmark"#, #"\begin{array}{cc} a & b \end{array}"#]
        let raw = (symbolSamples + broken).filter { shown($0).range(of: #"\\[A-Za-z]"#, options: .regularExpression) != nil }
        check("symbols: no fallback ever shows a raw \\command (\(raw.isEmpty ? "none" : raw.joined(separator: " | ")))", raw.isEmpty)
        check("symbols: fallbacks read as maths", shown(#"3(1)^2 - 12 = 0 \checkmark"#).hasSuffix("✓") && shown(#"90^\circ"#) == "90°"
              && shown(#"a = b \iff b = a"#) == "a = b ⇔ b = a" && shown(#"\begin{aligned} x &= 1 \\ y &= 2 \end{aligned}"#) == "x = 1; y = 2")

        // 3. Bold around inline maths: the ** go round the words, so none is left on screen.
        func noStrayStars(_ pieces: [MathRender.Piece]) -> Bool {
            pieces.allSatisfy { piece in
                guard case .text(let t) = piece else { return true }
                return !String(MarkdownText.inline(t).characters).contains("*")
            }
        }
        let check1 = MathRender.inlinePieces("6. **Check $x = 1$**")
        check("bold maths: **Check $x = 1$** keeps its bold and its equation", check1.last == .inline("x = 1") && noStrayStars(check1)
              && check1.dropLast().map { if case .text(let t) = $0 { return t }; return "?" }.joined() == "6. **Check** ")
        let final = MathRender.inlinePieces("**Final answer: $x = 1$ or $x = 3$**, both checked.")
        check("bold maths: several equations in one bold span", noStrayStars(final)
              && final.filter { if case .inline = $0 { return true }; return false }.count == 2)
        check("bold maths: bold without maths and maths without bold are unchanged",
              MathRender.inlinePieces("**Note** and $x$") == [.text("**Note** and "), .inline("x")]
              && MathRender.inlinePieces("**Note:** plain") == [.text("**Note:** plain")])


    }

    // MARK: - Context, Rules and Learn mode

    private static func personalAndLearn(_ check: (String, Bool) -> Void) {
        // A fixed name, so repeat runs can't pile up settings files. Cleared first in case a crash left anything in it.
        let suite = "com.kien.merlin.tests.personal"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let realSource = Prompts.personalSource
        defer {
            Prompts.personalSource = realSource
            defaults.removePersistentDomain(forName: suite)
        }
        let settings = Settings(defaults: defaults)
        Prompts.personalSource = settings
        func occurrences(_ needle: String, in text: String) -> Int { text.components(separatedBy: needle).count - 1 }

        // Empty boxes add nothing, on every kind of chat.
        check("personal: Context, Rules and Learn mode start empty and off",
              settings.personalContext.isEmpty && settings.personalRules.isEmpty && !settings.learnMode)
        let claudeBase = Prompts.system(webSearch: true, sectors: ["Math"], features: [])
        check("personal: empty boxes leave Claude's prompt untouched", Prompts.personalized(claudeBase) == claudeBase)
        settings.personalContext = "  \n "
        settings.personalRules = "\n\n"
        check("personal: boxes holding only spaces count as empty", Prompts.personalized(claudeBase) == claudeBase)

        // Filled boxes reach the prompt of every chat that talks to a model.
        settings.personalContext = "I study economics"
        settings.personalRules = "Straight forward answer"
        check("personal: the boxes are remembered", Settings(defaults: defaults).personalContext == "I study economics"
              && Settings(defaults: defaults).personalRules == "Straight forward answer")
        func reaches(_ prompt: String) -> Bool {
            occurrences("I study economics", in: prompt) == 1 && occurrences("Straight forward answer", in: prompt) == 1
        }
        check("personal: both reach a Claude chat, once", reaches(ClaudeSession(model: .sonnet, webSearch: true, features: []).startingSystemPrompt))
        check("personal: both reach a lean Claude chat, once", reaches(ClaudeSession(model: .sonnet, webSearch: false, features: []).startingSystemPrompt))
        // A started Claude chat keeps reporting the prompt it really started with, even after the boxes change.
        let started = ClaudeSession(model: .sonnet, webSearch: false, features: [])
        let sent = started.fixSystemPrompt()
        settings.personalRules = "Changed after the chat started"
        check("personal: a started chat keeps reporting the prompt it started with",
              started.startingSystemPrompt == sent && reaches(sent) && !started.startingSystemPrompt.contains("Changed after"))
        check("personal: a chat not started yet shows the boxes as they are now",
              ClaudeSession(model: .sonnet, webSearch: false, features: []).startingSystemPrompt.contains("Changed after the chat started"))
        settings.personalRules = "Straight forward answer"
        let firstMessage = Prompts.first(app: "Safari", selection: "x", context: nil, question: "why?")
        check("personal: they stay out of the messages, so follow-ups don't resend them",
              !firstMessage.contains("I study economics") && !firstMessage.contains("Straight forward answer"))
        settings.personalRules = ""
        let contextOnly = Prompts.personalized(claudeBase)
        check("personal: one empty box adds nothing of its own", contextOnly.contains("I study economics") && !contextOnly.contains("The user's rules"))
        settings.personalContext = String(repeating: "x", count: Prompts.maxPersonal + 500)
        check("personal: a huge paste is cut to the limit",
              Prompts.personalized(claudeBase).count <= claudeBase.count + Prompts.maxPersonal + 200)

        // Learn mode: the key-word rule, and only with Learn on.
        let maths = Prompts.features(question: "Solve 2x^2 + 3x - 2 = 0", selection: "")
        check("learn rule: asks for 2-5 ==marks==, concept names first, with an example, and says where marks never go",
              Prompts.learnRule.contains("==like this==") && Prompts.learnRule.contains("2-5") && Prompts.learnRule.contains("concept names first")
                && Prompts.learnRule.contains("Example:") && Prompts.learnRule.contains("==collision theory==")
                && Prompts.learnRule.contains("not sentences") && Prompts.learnRule.contains("never inside code") && !Prompts.learnRule.contains("<say>")
                && Prompts.learnRule.contains("mark its name beside it"))
        check("learn rule: the example is itself well-formed marks, and the rule is one line",
              Highlights.split(Prompts.learnRule).filter { $0.marked }.map(\.text).contains("collision theory")
                && !Prompts.learnRule.contains("\n") && Prompts.learnRule.count < 2100
                && Prompts.learnRule.contains("replaces the 2-4 sentence limit") && Prompts.learnRule.contains("everyday words")
                && Prompts.learnRule.contains("one sentence and nothing more") && Prompts.learnRule.contains("as long as it takes")
                && Prompts.learnRule.contains("Never drop a useful detail") && Prompts.learnRule.contains("**In short:**")
                && Prompts.learnRule.contains("**Remember:**")
                && Prompts.learnRule.contains("never # headings; use a table when the content is terms with definitions, or a comparison across the same fields")
                && !Prompts.learnRule.contains("or tables"))
        check("learn rule: never part of .all and never guessed from a question",
              !Prompts.Features.all.contains(.learn)
                && ["Solve 2x^2 + 3x - 2 = 0", "How do I say this?", "Plot y = x^2", "Explain this more simply."].allSatisfy {
                    !Prompts.features(question: $0, selection: "Newton's second law").contains(.learn) })
        for web in [false, true] {
            for f in [Prompts.Features([]), .all, maths] {
                let off = Prompts.system(webSearch: web, sectors: ["Math"], features: f)
                let on = Prompts.system(webSearch: web, sectors: ["Math"], features: f.union(.learn))
                check("learn full chat (web \(web), features \(f.rawValue)): Learn off has no rule, on has it once",
                      !off.contains("==") && occurrences(Prompts.learnRule, in: on) == 1 && on.count > off.count)
                check("learn full chat (web \(web), features \(f.rawValue)): the rest is exactly the same",
                      on.replacingOccurrences(of: "\n- " + Prompts.learnRule, with: "") == off)
            }
        }
        check("learn full chat: Learn off is the prompt it always was", Prompts.system(webSearch: true, sectors: ["Math"]) == Prompts.system(webSearch: true, sectors: ["Math"], features: .all)
              && !Prompts.system(webSearch: true, sectors: ["Math"]).contains(Prompts.learnRule))
        check("learn session: a chat started with Learn on carries the rule in the prompt it will start with",
              ClaudeSession(model: .sonnet, webSearch: false, features: [.learn]).fixSystemPrompt().contains(Prompts.learnRule)
                && !ClaudeSession(model: .sonnet, webSearch: false, features: []).fixSystemPrompt().contains(Prompts.learnRule))
        // A later question in a chat that started with Learn off: the rule rides along once.
        let late = Prompts.extraInstructions(for: "why?", have: [], learn: true)
        check("learn follow-up: sent with the question under one heading", late?.added == [.learn] && late?.text.hasPrefix("Extra instructions for this answer:\n" + Prompts.learnRule) == true)
        check("learn follow-up: not sent again once it has gone", Prompts.extraInstructions(for: "why?", have: [.learn], learn: true) == nil)
        check("learn follow-up: nothing with Learn off", Prompts.extraInstructions(for: "why?", have: [], learn: false) == nil)
        let both = Prompts.extraInstructions(for: "Solve 2x^2 + 3x - 2 = 0", have: [], learn: true)
        check("learn follow-up: with a maths question, one heading and both rules",
              both.map { occurrences("Extra instructions for this answer:", in: $0.text) == 1 && $0.text.contains(Prompts.mathsRule) && $0.text.contains(Prompts.learnRule) } == true
                && both?.added.contains(.learn) == true && both?.added.contains(.maths) == true)
        let session = ClaudeSession(model: .sonnet, webSearch: false, features: [])
        session.didSendExtra(late!.added)
        check("learn follow-up: the session remembers it was sent", Prompts.extraInstructions(for: "why?", have: session.features, learn: true) == nil)
        // The popup, Learn mode off and on: no hint levels any more, a chat answers straight away either way.
        func chat(text: String = "Why is 2 + 2 four?", learn: Bool) -> (AskModel, () -> [String]) {
            let selection = Selection(text: text, appName: "Safari", context: ContextBox(resolved: nil), pid: 0, mouse: .zero)
            let model = AskModel(selection: selection, footnote: "")
            model.learnMode = learn
            let box = SentBox()
            model.onAsk = { box.prompts.append($0) }
            return (model, { box.prompts })
        }
        func finish(_ model: AskModel) {
            model.turns[model.turns.count - 1].answer = "An answer."
            model.turns[model.turns.count - 1].done = true
            model.isStreaming = false
        }
        check("learn: no hint-level wording is left in any prompt",
              [Prompts.learnRule, Prompts.system(webSearch: true, features: [.all, .learn]), Prompts.deeper, Prompts.emptySubmit].allSatisfy { !$0.lowercased().contains("hint") })
        for learn in [false, true] {
            let (m, sent) = chat(learn: learn)
            m.draft = "why?"
            m.submit()
            check("learn \(learn ? "on" : "off"): a typed question goes straight out, unchanged", sent() == ["why?"] && m.turns.first?.question == "why?" && m.draft.isEmpty)
            // Typed words in a blank chat go only to the chat: no command runs on the way.
            let (plain, plainSent) = chat(text: "", learn: learn)
            plain.draft = "open microeconomics note"
            plain.submit()
            check("typed, learn \(learn ? "on" : "off"): in a blank chat a command-like line goes only to the chat",
                  plainSent() == ["open microeconomics note"] && plain.turns.count == 1 && plain.draft.isEmpty)
            finish(m)
            check("learn \(learn ? "on" : "off"): Go deeper is there", m.canGoDeeper)
            let (e, eSent) = chat(learn: learn)
            e.submit()
            check("learn \(learn ? "on" : "off"): Return with nothing typed explains simply", eSent() == [Prompts.emptySubmit])
            let (blank, blankSent) = chat(text: "", learn: learn)
            blank.draft = "explain derivatives"
            blank.submit()
            check("learn \(learn ? "on" : "off"): a typed question in a blank chat goes straight out", blankSent() == ["explain derivatives"])
        }
        let (on, _) = chat(learn: true)
        check("learn on: a chat applies the rule", on.learnApplies)
        check("learn off: a chat doesn't", !chat(learn: false).0.learnApplies)

        // The toggle in the chat's footer.
        let (toggled, _) = chat(learn: false)
        let memory = LearnMemory()
        toggled.onLearnChange = { memory.values.append($0); settings.learnMode = $0 }
        check("learn toggle: offered on a new chat", toggled.canToggleLearn)
        toggled.toggleLearn()
        check("learn toggle: on is remembered for the next chat", toggled.learnMode && toggled.learnApplies && memory.values == [true] && Settings(defaults: defaults).learnMode)
        toggled.toggleLearn()
        check("learn toggle: off is remembered", !toggled.learnMode && memory.values == [true, false] && !Settings(defaults: defaults).learnMode)
        toggled.draft = "my question"
        toggled.submit()
        finish(toggled)
        check("learn toggle: still there once a chat has started", toggled.canToggleLearn)
        toggled.toggleLearn()
        check("learn toggle: switching it on mid-chat applies from the next question", toggled.learnApplies && memory.values == [true, false, true])
        let (other, _) = chat(learn: true)
        let (second, _) = chat(learn: true)
        other.onLearnChange = { settings.learnMode = $0 }
        other.toggleLearn()
        check("learn toggle: another open chat keeps the mode it started in", second.learnMode && !other.learnMode)
    }

    private final class SentBox { var prompts: [String] = [] }
    private final class LearnMemory { var values: [Bool] = [] }

    // MARK: - Meta tag, sectors, library

    private static func answers(_ check: (String, Bool) -> Void) {
        let raw = "Parabolas open up when a is positive.\n\n<meta title=\"Parabola direction\" sector=\"Maths\"/>"
        let meta = Answer.meta(in: raw)
        check("meta: title read", meta?.title == "Parabola direction")
        check("meta: sector read", meta?.sector == "Maths")
        check("meta: stripped from the answer", Answer.withoutMeta(raw) == "Parabolas open up when a is positive.")
        check("meta: never shown as text",
              Answer.pieces(raw) == [.text("Parabolas open up when a is positive.")])
        check("meta: half-written tag hidden while streaming",
              Answer.pieces("Short answer.\n\n<meta title=\"Par", hidePartial: true) == [.text("Short answer.\n\n")])
        check("meta: a lone < hidden while streaming", Answer.pieces("a <", hidePartial: true) == [.text("a ")])
        let htmlAnswer = "Use this:\n```html\n<meta charset=\"utf-8\">\n<meta name=\"viewport\" content=\"width=device-width\">\n```\n<meta title=\"HTML head basics\" sector=\"Code\"/>"
        check("meta: an HTML <meta> in the answer stays; only Merlin's own line is read and removed",
              Answer.meta(in: htmlAnswer)?.title == "HTML head basics" && Answer.withoutMeta(htmlAnswer).contains("<meta charset=\"utf-8\">")
              && Answer.withoutMeta(htmlAnswer).contains("viewport") && !Answer.withoutMeta(htmlAnswer).contains("HTML head basics"))
        check("meta: Merlin's line is hidden in any quote style, or with only a sector",
              Answer.withoutMeta("Done.\n<meta title='Entropy' sector='Physics'/>") == "Done." && Answer.withoutMeta("Done.\n<meta sector=\"Physics\"/>") == "Done.")
        check("errors: only real login and limit errors get the friendly text",
              !ClaudeSession.friendly("could not generate an accurate answer").contains("usage limit")
              && !ClaudeSession.friendly("the author field is missing").contains("logged in")
              && ClaudeSession.friendly("API Error: 429 rate_limit_error").contains("usage limit")
              && ClaudeSession.friendly("Claude usage limit reached").contains("usage limit")
              && ClaudeSession.friendly("authentication_error: invalid x-api-key").contains("logged in")
              && ClaudeSession.friendly("Please run /login").contains("logged in"))
        check("meta: absent is nil", Answer.meta(in: "no tag here") == nil)
        check("meta: long title is cut", (Answer.meta(in: "<meta title=\"\(String(repeating: "word ", count: 30))\" sector=\"x\"/>")?.title.count ?? 99) <= 61)
        check("meta: plain text for prompts ignores it", Answer.plainText(raw) == "Parabolas open up when a is positive.")

        check("sector: alias folds in", Sector.normalize("Maths") == "Math" && Sector.normalize("programming") == "Computer Science")
        check("sector: known name keeps its spelling", Sector.normalize("physics") == "Physics")
        check("sector: new sector is title-cased", Sector.normalize("art history of rome") == "Art History Of")
        check("sector: empty is Other", Sector.normalize("  ") == "Other")
        check("sector: guess math", Sector.guess(from: "How do I factor this quadratic equation and find its derivative?") == "Math")
        check("sector: guess economics", Sector.guess(from: "supply and demand shift raises equilibrium price, elasticity") == "Economics")
        check("sector: Russian text is Language", Sector.guess(from: "Я закрыл дверь на замок") == "Language")
        check("sector: unclear is nil", Sector.guess(from: "what does this mean") == nil)
        check("prompt: the meta rule lists the sectors", Prompts.metaRule(["Math", "Language"]).contains("Math, Language"))
        check("prompt: the system prompt carries the meta rule", Prompts.system(webSearch: false).contains("<meta title="))
        check("prompt: every chat works a number out first and aims under the word limit", [Prompts.Features.all, [], [.learn], [.table]].allSatisfy { f in
            [true, false].allSatisfy { web in
                let system = Prompts.system(webSearch: web, features: f)
                return system.contains(Prompts.calculateRule) && system.contains(Prompts.lengthRule)
            }
        })
    }

    private static func library(_ check: (String, Bool) -> Void) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-library-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let lib = Library(directory: dir)
        func chat(_ title: String, _ sector: String, _ q: String, _ a: String) -> ChatRecord {
            ChatRecord(title: title, sector: sector, app: "Safari", quote: "quote about \(title)", turns: [.init(question: q, answer: a)])
        }
        let math = chat("Parabola direction", "Math", "Why does it open up?", "Because **a** is positive.")
        let lang = chat("Russian lock vs castle", "Language", "Which замок?", "Stress decides it.")
        lib.save(math)
        lib.save(lang)
        lib.save(ChatRecord(title: "Empty", sector: "Other", app: "x", quote: "", turns: [.init(question: "q", answer: "")]))
        check("library: saves chats, not empty ones", lib.chats.count == 2)
        check("library: sectors in use", lib.usedSectors.map(\.name).sorted() == ["Language", "Math"])
        check("library: search by word in the answer", lib.search(chats: "positive").map(\.title) == ["Parabola direction"])
        check("library: search by title and sector filter", lib.search(chats: "russian", sector: "Language").count == 1
              && lib.search(chats: "russian", sector: "Math").isEmpty)
        check("library: search needs every word", lib.search(chats: "positive castle").isEmpty)
        lib.rename(math.id, to: "My parabola note")
        check("library: rename locks the title", lib.chat(math.id)?.title == "My parabola note" && lib.chat(math.id)?.titleLocked == true)
        lib.move(math.id, toSector: "physics")
        check("library: move to a sector", lib.chat(math.id)?.sector == "Physics")
        lib.move(math.id, toSector: "Optics Lab")
        check("library: a new sector appears in the list", lib.allSectors.contains("Optics Lab"))
        check("library: prompt lists used sectors first", Array(lib.sectorsForPrompt.prefix(3)).contains("Optics Lab"))

        let note = Note(title: "Parabola", sector: "Math", app: "Safari", quote: "q", question: "Why up?", body: "Because a > 0.", chatID: math.id)
        lib.add(note)
        check("library: notes are kept", lib.notes.count == 1 && lib.note(forChat: math.id, question: "Why up?") != nil)
        check("library: search notes", lib.search(notes: "because").count == 1 && lib.search(notes: "zzz").isEmpty)

        lib.flush()
        let reopened = Library(directory: dir)
        check("library: survives a restart", reopened.chats.count == 2 && reopened.notes.count == 1
              && reopened.chat(math.id)?.title == "My parabola note")
        reopened.delete(chat: lang.id)
        reopened.delete(note: note.id)
        reopened.flush()
        let again = Library(directory: dir)
        check("library: deletes stay deleted", again.chats.count == 1 && again.notes.isEmpty)
        check("library: ...in the Bin, not gone", again.binned.count == 2 && again.binItem(lang.id)?.kind == .chat && again.binItem(note.id)?.kind == .note)
        again.deleteAllChats()
        again.flush()
        check("library: clear all", Library(directory: dir).chats.isEmpty)

        // The Markdown notebook, in a temporary folder (never the real Documents).
        let saved = Notebook.folder
        Notebook.folder = dir.appendingPathComponent("notes-md")
        let md = Notebook.markdown(note)
        check("notebook: markdown has title, quote and body", md.contains("## Parabola") && md.contains("> q") && md.contains("Because a > 0."))
        check("notebook: export writes the sector file", Notebook.export(note)
              && FileManager.default.fileExists(atPath: Notebook.folder.appendingPathComponent("Math.md").path))
        _ = Notebook.export(note)
        let file = (try? String(contentsOf: Notebook.folder.appendingPathComponent("Math.md"), encoding: .utf8)) ?? ""
        check("notebook: a second note is appended", file.components(separatedBy: "## Parabola").count == 3 && file.hasPrefix("# Math"))
        Notebook.folder = saved
    }

    /// Closing a chat names it, and what you named or filed yourself is never touched.
    static func namingChecks(_ check: (String, Bool) -> Void) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-naming-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let library = Library(directory: dir)
        func chat(_ title: String, turns: Int = 3) -> ChatRecord {
            ChatRecord(title: title, sector: "Other", app: "Safari", quote: "The quadratic formula gives both roots.",
                       turns: (0..<turns).map { .init(question: "Question \($0)", answer: "Answer \($0) about parabolas.") })
        }
        var a = chat("Chat from Safari")
        library.save(a)
        check("naming: Claude's name and sector are applied to an unlocked chat",
              library.applyAutoName(a.id, title: "Solving quadratic equations", sector: "math")
              && library.chat(a.id)?.title == "Solving quadratic equations" && library.chat(a.id)?.sector == "Math")
        let before = library.chat(a.id)?.updated
        _ = library.applyAutoName(a.id, title: "Parabola roots", sector: nil)
        check("naming: renaming isn't new activity (it keeps its place in the list)", library.chat(a.id)?.updated == before)

        library.rename(a.id, to: "My own title")
        check("naming: a name you typed locks the title", library.chat(a.id)?.titleLocked == true)
        _ = library.applyAutoName(a.id, title: "Something Claude likes", sector: "Physics")
        check("naming: Claude doesn't rename a chat you named", library.chat(a.id)?.title == "My own title")
        check("naming: …but still files it (you didn't pick a sector)", library.chat(a.id)?.sector == "Physics")
        library.move(a.id, toSector: "Economics")
        _ = library.applyAutoName(a.id, title: "x", sector: "Math")
        check("naming: a sector you chose locks too", library.chat(a.id)?.sector == "Economics" && library.chat(a.id)?.sectorLocked == true)
        check("naming: nothing left for Claude to do on a fully-named chat", !ChatNaming.shouldRename(library.chat(a.id), hadClaudeTitle: true))
        library.unlockTitle(a.id)
        _ = library.applyAutoName(a.id, title: "Back to Claude's name", sector: nil)
        check("naming: unlocking lets Merlin name it again", library.chat(a.id)?.title == "Back to Claude's name")

        a = chat("One question", turns: 1)
        check("naming: a one-question chat that Claude already titled isn't renamed again", !ChatNaming.shouldRename(a, hadClaudeTitle: true))
        check("naming: …unless it never got a title", ChatNaming.shouldRename(a, hadClaudeTitle: false))
        check("naming: a longer chat is renamed", ChatNaming.shouldRename(chat("Long", turns: 3), hadClaudeTitle: true))
        check("naming: an unsaved chat isn't", !ChatNaming.shouldRename(nil, hadClaudeTitle: false))

        check("naming: titles lose quotes and full stops", ChatNaming.cleanTitle("  “Russian verb stress.”  ") == "Russian verb stress")
        check("naming: empty or one-letter titles are rejected", ChatNaming.cleanTitle("  ") == nil && ChatNaming.cleanTitle("x") == nil && ChatNaming.cleanTitle(nil) == nil)
        let long = ChatNaming.cleanTitle(String(repeating: "word ", count: 30))
        check("naming: long titles are cut at a word (\(long?.count ?? 0) characters)", (long?.count ?? 99) <= 60 && long?.hasSuffix("word") == true)
        check("naming: Claude's JSON is read, even in a code fence",
              ChatNaming.parse("```json\n{\"title\": \"Opportunity cost basics\", \"sector\": \"Economics\"}\n```")?.title == "Opportunity cost basics")
        check("naming: junk isn't", ChatNaming.parse("I think this chat is about math.") == nil)
        let digest = ChatNaming.digest(chat("Big", turns: 8))
        check("naming: what Claude reads is small (\(digest.count) characters)", digest.count <= 1800 && digest.contains("Question 0"))

        // Chats saved before sectors could be locked still open.
        let old = """
        {"id":"\(UUID().uuidString)","created":"2026-10-01T10:00:00Z","updated":"2026-10-01T10:00:00Z","title":"Old chat","sector":"Math",
         "titleLocked":true,"app":"Safari","quote":"","turns":[{"question":"q","answer":"a"}]}
        """
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        let decoded = try? d.decode(ChatRecord.self, from: Data(old.utf8))
        check("naming: a chat saved by an older Merlin still opens", decoded?.title == "Old chat" && decoded?.titleLocked == true && decoded?.sectorLocked == false)

        check("hotkey: ⌘⇧L opens the history", Hotkeys.action(keyCode: 37, flags: [.maskCommand, .maskShift], tabHeld: false) == .history
              && Hotkeys.action(keyCode: 37, flags: .maskCommand, tabHeld: false) == nil
              && Hotkeys.action(keyCode: 37, flags: [], tabHeld: false) == nil
              && Hotkeys.action(keyCode: 37, flags: [.maskCommand, .maskShift, .maskAlternate], tabHeld: false) == nil)
    }

    /// Merlin --tokenbench: what the slimmer prompts save, measured on real Haiku calls (3 small ones).
    static func tokenBench() -> Never {
        let question = "What does \"adjourned\" mean here?\n\nThe committee adjourned until further notice."
        let configs: [(String, String)] = [
            ("before: every rule in every chat", Prompts.system(webSearch: false, features: .all)),
            ("now: plain question (no voice/graph rules)", Prompts.system(webSearch: false, features: [])),
        ]
        DispatchQueue.global().async {
            var base = 0
            for (i, (name, system)) in configs.enumerated() {
                let r = ClaudeOneShot.runSync(question, system: system, model: .haiku)
                switch r {
                case .success(let reply):
                    let input = reply.usage.inputTokens + reply.usage.cacheCreationTokens + reply.usage.cacheReadTokens
                    if i == 0 { base = input }
                    let delta = i == 0 || base == 0 ? "" : "  (\(base - input) fewer, \((base - input) * 100 / base)% less)"
                    print("\(name): \(system.count) characters of rules, \(input) input tokens\(delta)")
                case .failure(let f):
                    print("\(name): failed \(f.localizedDescription)")
                }
            }
            exit(0)
        }
        dispatchMain()
    }

    /// Tokens: instructions are only sent when a question can use them, and Smart mode keeps the screenshot out unless it's needed.
    static func tokenChecks(_ check: (String, Bool) -> Void) {
        let plain = Prompts.features(question: "What does this mean?", selection: "The committee adjourned until further notice.")
        check("tokens: a plain question needs neither voice nor graph rules", plain.isEmpty)
        let lean = Prompts.system(webSearch: false, features: [])
        let full = Prompts.system(webSearch: false, features: .all)
        check("tokens: the slim system prompt is clearly shorter (\(lean.count) vs \(full.count) characters)", lean.count + Prompts.mathsRule.count <= full.count) // maths is the one rule in .all
        check("tokens: the slim prompt has no graph or say instructions", !lean.contains("<graph>") && !lean.contains("<say>"))
        check("tokens: the full prompt has no graph or say instructions", !full.contains("<graph>") && !full.contains("<say>"))
        check("tokens: every prompt still asks for the title/sector line", lean.contains("<meta"))
        check("tokens: nothing extra when the chat already has it", Prompts.extraInstructions(for: "Solve x^2 = 4", have: [.all]) == nil)
        check("tokens: nothing extra for a plain follow-up", Prompts.extraInstructions(for: "why?", have: []) == nil)
        let smart = Router.Input(prompt: "Why does this happen?", selection: "Demand curves slope down.", smart: true)
        check("smart: a highlighted question needs no screenshot or web", Router.plan(smart).lean)
        var off = smart; off.smart = false
        check("smart: off keeps the old full call", !Router.plan(off).lean)
        var onScreen = smart; onScreen.prompt = "What is this chart on my screen showing?"
        check("smart: asking about the screen keeps the screenshot", !Router.plan(onScreen).lean)
        var web = smart; web.prompt = "What's the latest version?"
        check("smart: asking for current facts keeps web search", !Router.plan(web).lean)
        var blank = smart; blank.selection = ""; blank.isBlank = true
        check("smart: nothing highlighted still gets the screenshot", !Router.plan(blank).lean)
        check("smart: a lean chat moves to a full one for a screen question", Router.needsEscalation("what's on my screen?", from: Router.plan(smart)))
    }
}

// MARK: - Live checks and pictures

extension FeatureTests {
    private static var liveSession: ClaudeSession?

    /// Merlin --libtest: a real Claude round trip. The first answer must carry a title and sector (no extra call).
    static func liveLibraryTest() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "ok   " : "FAIL ") + name)
            if !ok { failures += 1 }
        }
        let session = ClaudeSession(model: Settings.shared.model, webSearch: false)
        liveSession = session
        var answer = ""
        var usage = ClaudeSession.Usage()
        session.onUsage = { usage = $0 }
        session.onEvent = { event in
            switch event {
            case .delta(let t): answer += t
            case .activity: answer = ""
            case .error(let m):
                print("LIBTEST FAIL: \(m)")
                exit(1)
            case .turnDone:
                print("--- first answer (\(usage.inputTokens + usage.cacheCreationTokens + usage.cacheReadTokens) in, \(usage.outputTokens) out)\n\(answer)")
                let meta = Answer.meta(in: answer)
                check("the first answer carries a title", !(meta?.title.isEmpty ?? true))
                check("…and a sector that is Math (got \(meta.map { Sector.normalize($0.sector, known: Library.shared.allSectors) } ?? "none"))",
                      meta.map { Sector.normalize($0.sector, known: Library.shared.allSectors) } == "Math")
                check("…and nothing of it shows in the chat", !Answer.pieces(answer).contains {
                    if case .text(let t) = $0 { return t.contains("<meta") } else { return false }
                })
                session.stop()
                print(failures == 0 ? "LIBTEST PASS" : "LIBTEST FAIL (\(failures))")
                exit(failures == 0 ? 0 : 1)
            }
        }
        do { try session.start() } catch { print("LIBTEST FAIL: \(error.localizedDescription)"); exit(1) }
        session.send(Prompts.first(app: "Safari",
                                   selection: "y = a(x − h)² + k: the vertex is at (h, k), and a controls how wide it is and which way it opens.",
                                   context: nil, question: "Explain this more simply."))
        DispatchQueue.main.asyncAfter(deadline: .now() + 150) { print("LIBTEST FAIL: timed out"); exit(2) }
        app.run()
        exit(0)
    }

    /// Merlin --libdemo <dir>: pictures of the History, Screenshots & Notebook window, filled with
    /// sample chats in a temporary library (nothing of yours is touched or shown).
    @MainActor
    static func libraryDemo(directory: String) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let out = URL(fileURLWithPath: directory)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        func render(_ name: String, _ view: some View, width: CGFloat = 340, height: CGFloat? = nil) {
            let renderer = ImageRenderer(content: view.frame(width: width, height: height).padding(16)
                .background(Color(nsColor: .windowBackgroundColor)))
            renderer.scale = 2
            guard let image = renderer.cgImage else { return print("  (no image for \(name))") }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name))
            print("  saved \(name)")
        }
        // A temporary library, so the window shows sample chats and never yours.
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-libdemo-\(UUID().uuidString)")
        let real = Library.shared.directory
        Library.shared.directory = tmp
        defer { Library.shared.directory = real; try? FileManager.default.removeItem(at: tmp) }
        let samples: [(String, String, String, String, String)] = [
            ("Parabola direction and width", "Math", "Why does a negative a flip it?", "Because **a** sets the direction: negative values reflect it over the x-axis.", "y = a(x − h)² + k"),
            ("Supply shift effects", "Economics", "What happens when supply shifts right?", "The equilibrium price falls and the quantity rises.", "supply shifts right"),
            ("Stress in замок", "Language", "How do I pronounce this?", "замо́к (lock) is stressed on the second syllable; за́мок (castle) on the first.", "замок"),
            ("Newton's third law", "Physics", "Simpler?", "Every force has an equal and opposite partner force.", "action and reaction"),
            ("Closures capture by reference", "Computer Science", "Example?", "The closure sees later changes to the variable.", "closures capture variables"),
            ("Opportunity cost", "Economics", "Define terms", "The value of the next best thing you give up.", "opportunity cost"),
        ]
        for (i, s) in samples.enumerated() {
            var c = ChatRecord(title: s.0, sector: s.1, app: i % 2 == 0 ? "Safari" : "Preview", quote: s.4,
                               turns: [.init(question: s.2, answer: s.3)])
            c.updated = Date().addingTimeInterval(-Double(i) * 5400)
            if i == 0 { c.quizzes = [QuizResult(title: "Parabolas", correct: 2, total: 3)] }
            Library.shared.save(c)
        }
        Library.shared.add(Note(title: "Parabola direction", sector: "Math", app: "Safari", quote: "y = a(x − h)² + k",
                                question: "Why does a negative a flip it?", body: "Negative a reflects it over the x-axis."))
        Library.shared.add(Note(kind: .missed, title: "Parabolas", sector: "Math", app: "Safari", quote: "",
                                question: "Which way does y = 2x² open?", body: "Up, because a = 2 is positive."))

        // A few screenshots, as the inbox would have kept them.
        let shots: [(title: String, sector: String, app: String, window: String, words: String, source: ScreenshotRecord.Source)] = [
            ("BIDV transaction history", "Business", "Safari", "BIDV SmartBanking", "Transaction History October", .system),
            ("AL1 ESL 03 cover work", "Language", "Microsoft Teams", "AL1 ESL 03 | Files", "Cover Work Week Six", .system),
            ("Parabola homework, question 4", "Math", "Preview", "Algebra worksheet.pdf", "Find the vertex of y = x squared", .snip),
            ("Swift error: cannot find type", "Computer Science", "Xcode", "Connected.swift", "error: cannot find type in scope", .system),
        ]
        for (i, s) in shots.enumerated() {
            var r = ScreenshotRecord(created: Date().addingTimeInterval(-Double(i) * 7200 - 600), title: s.title)
            r.sector = s.sector
            r.app = s.app
            r.windowTitle = s.window
            r.source = s.source
            r.text = s.words
            if let jpeg = Snipper.downscaledJPEG(wordsPNG(s.words, width: 1000, height: 560)), let rep = NSBitmapImageRep(data: jpeg) {
                r.width = rep.pixelsWide
                r.height = rep.pixelsHigh
                _ = Library.shared.writeScreenshotImage(jpeg, for: r)
            }
            Library.shared.add(r)
        }

        // Things you deleted, so the Bin has something in it: a chat, a note and a screenshot.
        var old = ChatRecord(title: "Draft of the ESL cover plan", sector: "Language", app: "Microsoft Teams", quote: "Cover work, week six",
                             turns: [.init(question: "Summarize this plan", answer: "Three activities: warm-up, reading, discussion.")])
        old.updated = Date().addingTimeInterval(-3 * 86_400)
        Library.shared.save(old, touch: false)
        Library.shared.delete(chat: old.id)
        let oldNote = Note(title: "Elasticity", sector: "Economics", app: "Safari", quote: "price elasticity", question: "What is elasticity?",
                           body: "How much the quantity demanded moves when the price moves.")
        Library.shared.add(oldNote)
        Library.shared.delete(note: oldNote.id)
        if let first = Library.shared.screenshots.last { Library.shared.delete(screenshot: first.id) }

        // The real window as ⌘⇧L shows it (a floating panel, sample library), photographed off the screen, in each of its views.
        let live = LibraryWindow.shared
        let state = live.debugState
        live.show(mode: .all, takeKeyboard: false) // never takes your typing
        live.debugClickThrough(true) // ...or your clicks
        if let w = live.debugWindow, let vf = NSScreen.main?.visibleFrame { // bottom-right, out of the way
            w.setFrameOrigin(NSPoint(x: max(vf.minX, vf.maxX - w.frame.width - 20), y: vf.minY + 20))
        }
        func snap(_ name: String) {
            guard let id = live.debugWindow?.windowNumber else { return }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-l", String(id), "-o", "-x", out.appendingPathComponent(name).path]
            try? p.run()
            p.waitUntilExit()
            print("  saved \(name)")
        }
        let steps: [(String, () -> Void)] = [
            ("dashboard-chats.png", { state.selectedChat = Library.shared.chats.first?.id }),
            ("dashboard-notebook.png", { state.mode = .notebook; state.selectedNote = Library.shared.notes.first?.id }),
            ("dashboard-screenshots.png", { state.mode = .screenshots; state.selectedScreenshot = Library.shared.screenshots.first?.id }),
            ("dashboard-all.png", { state.mode = .all; state.selection = nil }),
            ("dashboard-bin.png", { state.mode = .bin; state.selection = Library.shared.binned.first.map { ItemRef(kind: $0.kind, id: $0.id) } }),
            ("dashboard-cleared.png", {
                state.mode = .notebook
                if state.toast == nil, let n = Library.shared.notes.first { state.clear(ItemRef(kind: .note, id: n.id)) }
            }),
        ]
        func run(_ i: Int) {
            guard i < steps.count else {
                live.toggle()
                print("LIBDEMO DONE")
                exit(0)
            }
            steps[i].1()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                steps[i].1() // again, in case a click on the demo window moved it
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    snap(steps[i].0)
                    run(i + 1)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { run(0) }
        app.run()
        exit(0)
    }
}



extension FeatureTests {
}

extension FeatureTests {
    static func voiceUnitChecks(_ check: (String, Bool) -> Void) {
        let flags: CGEventFlags = [.maskAlternate, .maskShift]
        let cmdShift: CGEventFlags = [.maskCommand, .maskShift]
        check("voice: Cmd+Shift+V is free again", Hotkeys.action(keyCode: 9, flags: cmdShift, tabHeld: false) == nil)
        check("voice: plain V and Cmd+V (paste) are left alone", Hotkeys.action(keyCode: 9, flags: [], tabHeld: false) == nil
              && Hotkeys.action(keyCode: 9, flags: .maskCommand, tabHeld: false) == nil)
        check("voice: Cmd+Option+Shift+V isn't ours", Hotkeys.action(keyCode: 9, flags: [.maskAlternate, .maskShift, .maskCommand], tabHeld: false) == nil)
        check("voice: Option+Shift+Space is free again", Hotkeys.action(keyCode: 49, flags: [.maskAlternate, .maskShift], tabHeld: false) == nil)
        check("voice: Cmd+Shift+A and Cmd+Shift+C aren't Merlin's", Hotkeys.action(keyCode: 0, flags: cmdShift, tabHeld: false) == nil
              && Hotkeys.action(keyCode: 8, flags: cmdShift, tabHeld: false) == nil)
        check("voice: the chat chord still works", Hotkeys.action(keyCode: 48, flags: flags, tabHeld: false) == .chat)
    }
}

// MARK: - Video requests typed in a chat

extension FeatureTests {
}

// MARK: - Naming a closed chat (live)

extension FeatureTests {
    /// Merlin --namingtest: real Claude names a made-up chat (in a temporary library, never yours) when it's "closed", and
    /// a chat you rename while Claude is still thinking keeps your name.
    static func liveNamingTest() -> Never {
        setvbuf(stdout, nil, _IONBF, 0)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-namingtest-\(UUID().uuidString)")
        let library = Library(directory: dir)
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "ok   " : "FAIL ") + name)
            if !ok { failures += 1 }
        }
        func chat(_ turns: [(String, String)], quote: String) -> ChatRecord {
            ChatRecord(title: "Chat from Preview", sector: "Other", app: "Preview", quote: quote,
                       turns: turns.map { .init(question: $0.0, answer: $0.1) })
        }
        let econ = chat([("What is opportunity cost?", "It's the value of the best alternative you give up when you choose something."),
                         ("Give an example", "Spending Saturday studying costs you the money you'd have earned working a shift."),
                         ("How does it relate to a production possibility frontier?", "Moving along the curve shows the trade-off: more of one good means less of the other.")],
                        quote: "Opportunity cost is the value of the next best alternative.")
        let russian = chat([("how do i stress this word", "Stress falls on the second syllable: замо́к (lock) vs за́мок (castle)."),
                            ("what about the plural", "Замки́ has end stress in the plural, for both meanings.")], quote: "замок")
        library.save(econ)
        library.save(russian)
        let t0 = Date()
        var tokens = 0
        var finished = 0
        func oneDone(_ used: Int) {
            tokens += used
            finished += 1
            guard finished == 2 else { return }
            let e = library.chat(econ.id), r = library.chat(russian.id)
            print("   \(Int(Date().timeIntervalSince(t0) * 1000)) ms, about \(tokens) tokens for two chats")
            print("   econ chat -> “\(e?.title ?? "")” in \(e?.sector ?? "")")
            print("   russian chat -> “\(r?.title ?? "")” in \(r?.sector ?? "")")
            check("a closed chat got a real name instead of 'Chat from Preview'", e?.title != "Chat from Preview" && (e?.title.count ?? 0) >= 6)
            check("economics was filed under Economics", e?.sector == "Economics")
            check("the Russian chat was filed under Language", r?.sector == "Language")
            check("the Russian chat kept the name you gave it while Claude was thinking", r?.title == "My Russian notes")
            check("…and it was marked as yours", r?.titleLocked == true)
            check("it cost under 2,000 tokens each", tokens < 4000)
            try? FileManager.default.removeItem(at: dir)
            print(failures == 0 ? "NAMINGTEST PASS" : "NAMINGTEST FAIL (\(failures))")
            exit(failures == 0 ? 0 : 1)
        }
        ChatNaming.rename(econ.id, in: library, done: oneDone)
        ChatNaming.rename(russian.id, in: library, done: oneDone)
        library.rename(russian.id, to: "My Russian notes") // you rename it right after closing, before Claude answers
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { print("NAMINGTEST FAIL: timed out"); exit(2) }
        app.run()
        exit(0)
    }
}

// MARK: - Dictation

// MARK: - Documents

extension FeatureTests {
}

extension FeatureTests {
}

// MARK: - Screenshot titles, one-shot Claude calls

extension FeatureTests {
    private static func oneShotChecks(_ check: (String, Bool) -> Void) {
        check("screenshots: titles from on-screen text", ScreenshotLabel.heuristicTitle("File Edit View\nSupply and Demand: Market Equilibrium\n12 34") == "Supply and Demand: Market Equilibrium".replacingOccurrences(of: ":", with: " ").replacingOccurrences(of: "  ", with: " ")
              && ScreenshotLabel.heuristicTitle("12 34 56") == nil)
        check("screenshots: names are safe for files", ScreenshotLabel.sanitize("a/b: c*d?  e") == "a b c d e" && ScreenshotLabel.sanitize(String(repeating: "word ", count: 30)).count <= 60)

        // Running Claude once: reading its JSON envelope
        let envelope = #"{"type":"result","subtype":"success","is_error":false,"result":"[\"A title\"]","usage":{"input_tokens":12,"cache_creation_input_tokens":3000,"cache_read_input_tokens":0,"output_tokens":9},"total_cost_usd":0.01,"duration_api_ms":1500}"#
        if case .success(let r) = ClaudeOneShot.parse(Data(envelope.utf8)) {
            check("oneshot: result, tokens and cost", r.text == "[\"A title\"]" && r.tokens == 3021 && r.usage.costUSD == 0.01)
        } else { check("oneshot: result, tokens and cost", false) }
        if case .success(let r) = ClaudeOneShot.parse(Data("[\(envelope)]".utf8)) { check("oneshot: array form", r.text == "[\"A title\"]") } else { check("oneshot: array form", false) }
        check("oneshot: an error result fails", { if case .failure = ClaudeOneShot.parse(Data(#"{"type":"result","subtype":"error_max_turns","is_error":true,"result":"nope"}"#.utf8)) { return true } else { return false } }())
        check("oneshot: JSON found inside chatter", (ClaudeOneShot.json(from: "Here: [\"a\", \"b\"] done") as? [String]) == ["a", "b"])
    }
}

/// Where the tests put the chats they open: the bottom-right corner of the main screen, so they never cover the middle of the
/// screen where you're working. (A chat there grows upward as its answer fills in. Test chats are click-through anyway: they
/// can't take clicks or typing.)
enum TestSpot {
    static func mouse(on screen: NSScreen = NSScreen.main ?? NSScreen.screens[0]) -> NSPoint {
        NSPoint(x: screen.visibleFrame.maxX - 40, y: screen.visibleFrame.minY + 40)
    }
}

extension FeatureTests {
    /// Runs the main loop until `done()` or the time runs out.
    static func pump(_ seconds: TimeInterval = 8, until done: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }

    static func fakeReply(_ text: String, tokens: Int = 600) -> Result<ClaudeOneShot.Reply, ClaudeOneShot.Failure> {
        .success(ClaudeOneShot.Reply(text: text, usage: ClaudeSession.Usage(inputTokens: tokens - 100, outputTokens: 100)))
    }
}
