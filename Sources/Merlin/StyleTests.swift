import Foundation

/// Teaching styles: what a chat is told, when it is told again, and your own ones.
enum StyleTests {
    @MainActor static func run(_ check: (String, Bool) -> Void) {
        let suite = "merlin.styles.test.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { return check("styles: a store for the test", false) }
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = Settings(defaults: defaults)

        let all = TeachingStyle.starters
        check("styles: five come with the app, Key points is the Learn mode of before",
              all.map(\.name) == ["Why first", "Your turn", "Picture it", "Hints only", "Key points"] && all.last?.sent == Prompts.learnRule && Set(all.map(\.id)).count == 5)
        check("styles: each is one paragraph, replaces the length limit, and has its own sign and line",
              all.allSatisfy { !$0.sent.contains("\n") && $0.sent.contains("replaces the 2-4 sentence limit") && !$0.detail.isEmpty } && Set(all.map(\.symbol)).count == 5)
        defaults.set(true, forKey: Settings.learnModeKey)
        check("styles: whoever had Learn on has Key points on", settings.learnMode && settings.styleID == TeachingStyle.points.id)

        let selection = Selection(text: "", appName: "Safari", context: ContextBox(resolved: nil), pid: 0, mouse: .zero)
        let model = AskModel(selection: selection, footnote: "")
        var on: [Bool] = [], picked: [String] = [], asked: [String] = []
        model.onLearnChange = { on.append($0) }
        model.onStyleChange = { picked.append($0) }
        model.onAsk = { asked.append($0) }
        check("styles: none is on at first", model.styleNow == nil)
        model.pickStyle("hints")
        check("styles: a pick is on now and remembered", model.styleNow?.name == "Hints only" && on == [true] && picked == ["hints"])
        model.debugInject(question: "Solve it", answer: "**Hint 0:** Look left.")
        model.goDeeper()
        check("styles: with Hints only the button asks for the next hint", asked == [TeachingStyle.biggerHint] && model.turns.last?.question == TeachingStyle.biggerHintLabel)
        model.pickStyle(nil)
        check("styles: Off turns it off and keeps the last one in mind", model.styleNow == nil && on == [true, false] && model.styleID == "hints")
        model.pickStyle("gone")
        check("styles: a deleted one falls back to Key points", model.styleNow == .points)
        model.pickStyle("why")
        model.pick(.practice)
        check("styles: a tool keeps its own way to teach", model.styleNow == nil)

        let why = all[0], started = ClaudeSession(model: .sonnet, webSearch: false, features: [.learn], style: why).fixSystemPrompt()
        check("styles: a chat starts with its own style only", started.contains(why.sent) && !started.contains(Prompts.learnRule))
        check("styles: a change says to forget the one before", TeachingStyle.change(to: all[1]).contains(all[1].sent) && TeachingStyle.change(to: all[1]).contains("Forget the earlier")
                && TeachingStyle.change(to: nil).contains("No teaching style"))

        let reply = "```json\n{\"name\": \"A very long name for a teaching style\", \"style\": \"Start with the reason.\\nThen ask one question back, and wait for the answer.\"}\n```"
        let own = TeachingStyle.parse(reply, line: "explain why first")
        check("styles: your line becomes a style that can be read", own?.name.count == TeachingStyle.longestName && own?.isOwn == true && own?.sent.contains("Then ask one question back") == true && own?.sent.contains("\n") == false)
        check("styles: nonsense is no style", TeachingStyle.parse("Sure!", line: "x") == nil && TeachingStyle.parse("{\"name\":\"a\",\"style\":\"\"}", line: "x") == nil)
        if let own { settings.ownStyles = [own] }
        check("styles: your own are kept and stand after the others", Settings(defaults: defaults).styles.last == own && settings.styles.count == 6)
        settings.ownStyles = []
        check("styles: and can be deleted", settings.styles == all)

        let saved = TeachingStyle.claudeRun
        defer { TeachingStyle.claudeRun = saved }
        var heard = "", got: Result<TeachingStyle, ClaudeOneShot.Failure>?
        TeachingStyle.claudeRun = { prompt, _, _, done in heard = prompt; done(.failure(.timedOut)) }
        TeachingStyle.write(from: "  short and funny  ") { got = $0 }
        var failed = false
        if case .failure = got { failed = true }
        check("styles: your line goes to Claude, and a failure is said", heard.hasSuffix("short and funny") && failed)
    }
}
