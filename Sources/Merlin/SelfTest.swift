import AppKit
import SwiftUI

/// Headless checks runnable from the terminal:
///   Merlin --selftest   real round trip through the claude CLI (question + follow-up)
///   Merlin --unittest   pure helpers + clipboard snapshot/restore
///   Merlin --capturetest  Screen Recording permission + one screenshot
enum SelfTest {
    static func claudeRoundTrip() -> Never {
        // A fake "screenshot" with a word that only the image contains.
        let screenshot = renderTestImage("Project codename: BLUE HERON")
        let selection = Selection(
            text: "the codename above",
            appName: "Claude",
            context: ContextBox(resolved: nil),
            pid: 0, mouse: .zero)
        let questions = [
            "What's the codename on my screen? Also, what is the latest stable Swift release? Check the web.",
            "Spell that codename backwards.",
        ]
        let session = ClaudeSession(model: Settings.shared.model, webSearch: true)
        var turn = 0
        var answer = ""
        var sawActivity = false
        var sentAt = Date()

        print("claude: \(ClaudeSession.claudePath ?? "NOT FOUND")  model: \(Settings.shared.model.rawValue)")
        session.onEvent = { (event: ClaudeSession.Event) in
            switch event {
            case .delta(let text):
                answer += text
                print(text, terminator: "")
                fflush(stdout)
            case .activity(let label):
                sawActivity = true
                answer = ""
                print(String(format: "\n[%.1fs] %@", Date().timeIntervalSince(sentAt), label))
            case .turnDone:
                print(String(format: "\n--- turn %d done (%.1fs) ---", turn + 1, Date().timeIntervalSince(sentAt)))
                if turn == 0 {
                    guard answer.uppercased().contains("BLUE HERON") else {
                        print("SELFTEST FAIL: screenshot wasn't read")
                        exit(1)
                    }
                    guard sawActivity else {
                        print("SELFTEST FAIL: no web search happened")
                        exit(1)
                    }
                }
                turn += 1
                if turn < questions.count {
                    answer = ""
                    sentAt = Date()
                    session.send(questions[turn])
                } else {
                    session.stop()
                    print("SELFTEST PASS")
                    exit(0)
                }
            case .error(let message):
                print("\nSELFTEST FAIL: \(message)")
                exit(1)
            }
        }
        do { try session.start() } catch {
            print("SELFTEST FAIL: \(error.localizedDescription)")
            exit(1)
        }
        sentAt = Date()
        session.send(Prompts.first(app: selection.appName, selection: selection.text, context: nil,
                                   question: questions[0], hasScreenshot: true),
                     images: [screenshot])
        DispatchQueue.main.asyncAfter(deadline: .now() + 180) {
            print("\nSELFTEST FAIL: timed out")
            exit(2)
        }
        dispatchMain()
    }

    /// Merlin --youtubetest [id]: reads a real video's transcript and has Claude summarize it.
    private static var liveSession: ClaudeSession?

    /// Merlin --glowtest [dir]: opens a chat with Option+Shift+Tab's code path and checks its glow follows it
    /// through pop-up, resize, minimize, expand and close. With a folder, saves a picture of the glow.
    static func glowTest(outputDirectory: String?) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        AskPanelController.demoMode = true
        let dock = AgentDock()
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "ok   " : "FAIL ") + name)
            if !ok { failures += 1 }
        }
        func after(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }
        func aligned(_ agent: AskPanelController) -> Bool {
            let want = agent.debugPanelFrame.insetBy(dx: -PanelGlow.reach, dy: -PanelGlow.reach)
            let got = agent.debugGlow.debugFrame
            return abs(want.minX - got.minX) < 1 && abs(want.minY - got.minY) < 1
                && abs(want.width - got.width) < 1 && abs(want.height - got.height) < 1
        }
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let mouse = TestSpot.mouse(on: screen)
        func newChat() -> AskPanelController? {
            dock.chatShortcut {
                Selection(text: "", appName: "Safari", context: ContextBox(resolved: nil), pid: 0, mouse: mouse)
            }
            return dock.debugAgents.last
        }
        // Only weak references to the chats are kept here: like in the app, the dock is their only owner,
        // so closing one really frees it, and its glow must not be left behind on screen.
        weak var first = newChat()
        check("shortcut opened a blank chat", first?.title == "Chat from Safari")

        after(1.4) { // after the pop-up bloom has settled
            guard let agent = first else { print("GLOWTEST FAIL: chat vanished"); exit(1) }
            check("glow is showing once the chat pops up", agent.debugGlow.debugIsVisible)
            check("glow surrounds the chat", aligned(agent))
            check("glow fades with the chat", abs(agent.debugGlow.debugAlpha - agent.debugPanelAlpha) < 0.02)
            if let outputDirectory {
                let out = URL(fileURLWithPath: outputDirectory).appendingPathComponent("chat-glow.png")
                try? agent.debugGlow.debugImage(chat: agent.debugSnapshot())?
                    .representation(using: .png, properties: [:])?.write(to: out)
                print("saved \(out.path)")
            }
            dock.debugMinimize(agent)
        }
        after(2.2) {
            guard let agent = first else { return }
            check("glow leaves when the chat minimizes", !agent.debugGlow.debugIsVisible)
            dock.debugExpand(agent)
        }
        after(3.1) {
            guard let agent = first else { return }
            check("glow comes back when the chat expands", agent.debugGlow.debugIsVisible && aligned(agent))
            agent.debugToggleSize()
        }
        after(4.0) {
            guard let agent = first else { return }
            check("glow follows the chat when it grows", aligned(agent))
            agent.close() // the dock lets go of it right away
        }
        after(4.8) {
            check("the closed chat was freed", first == nil)
            check("no glow is left on screen after closing", PanelGlow.visibleWindowCount == 0)
            // The shortcut again while typing in a chat puts it away (here: it closes, since it's idle).
            weak var second = newChat()
            after(1.0) {
                second?.debugDismissFromShortcut()
                after(0.8) {
                    check("pressing the shortcut again put the chat away", second == nil)
                    check("still no glow left on screen", PanelGlow.visibleWindowCount == 0)
                    print(failures == 0 ? "GLOWTEST PASS" : "GLOWTEST FAIL (\(failures))")
                    exit(failures == 0 ? 0 : 1)
                }
            }
        }
        app.run()
        exit(0)
    }

    /// Merlin --sidebartest [dir]: runs the chat dock's rules on your real screen with test chats (no Claude questions are
    /// asked): clicking away keeps a chat, a sidebar row reopens it, dragging places it, only × deletes, the sidebar folds
    /// and fits 10 chats, chats stay open side by side.
    static func sidebarTest(outputDirectory: String?) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        AskPanelController.demoMode = true
        let wasStay = Settings.shared.chatsStayOpen
        Settings.shared.chatsStayOpen = true
        let wasOpen = Settings.shared.sidebarOpen
        Settings.shared.sidebarOpen = true
        let dock = AgentDock()
        let sidebar = dock.debugSidebar
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "ok   " : "FAIL ") + name)
            if !ok { failures += 1 }
        }
        func after(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }
        func finish() -> Never {
            Settings.shared.chatsStayOpen = wasStay
            Settings.shared.sidebarOpen = wasOpen
            print(failures == 0 ? "SIDEBARTEST PASS" : "SIDEBARTEST FAIL (\(failures))")
            exit(failures == 0 ? 0 : 1)
        }
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let mouse = TestSpot.mouse(on: screen)
        let icon = NSRect(x: mouse.x, y: mouse.y, width: 26, height: 26)
        func selection(_ text: String) -> Selection {
            Selection(text: text, appName: "Safari", context: ContextBox(resolved: nil), pid: 0, mouse: mouse)
        }
        func sameCorner(_ a: NSRect, _ b: NSRect) -> Bool { abs(a.minX - b.minX) < 1.5 && abs(a.maxY - b.maxY) < 1.5 }

        // Only weak references to the chats are kept: like in the app, the dock is their only owner.
        dock.open(selection("closures capture variables by reference"), iconFrame: icon)
        weak var first = dock.debugAgents.last
        first?.debugInject(question: "What does by reference mean here?", answer: "It means the closure sees later changes.")

        after(1.0) {
            check("the sidebar appears with the chat's row", sidebar.debugIsVisible && sidebar.debugTitles.count == 1)
            check("the new chat starts open", first?.debugIsMinimized == false)
            first?.dismissGesture() // what clicking anywhere else does
        }
        after(1.9) {
            check("clicking away keeps the chat (it is not deleted)", first != nil && dock.count == 1)
            check("…it goes to the sidebar", first?.debugIsMinimized == true && sidebar.debugTitles.count == 1)
            sidebar.debugClickRow(0)
        }
        after(2.9) {
            guard let agent = first else { finish() }
            check("clicking its row opens it again", !agent.debugIsMinimized && agent.debugPanelAlpha > 0.9)
            let before = agent.debugPanelFrame
            check("the chat's header is a drag handle", agent.debugDragHeader(by: NSSize(width: -260, height: -110)))
            let moved = agent.debugPanelFrame
            check("the chat moves when dragged", abs(moved.minX - (before.minX - 260)) < 1.5 && abs(moved.minY - (before.minY - 110)) < 1.5)
            check("…and is remembered as placed", agent.debugIsPlaced)
            agent.debugToggleSize()
            after(1.0) {
                check("⤢ fills the screen's visible area", agent.debugPanelFrame.equalTo(agent.debugVisibleArea))
                agent.debugToggleSize()
                after(0.6) {
                check("⤢ again puts it back where you put it, at its width",
                      sameCorner(agent.debugPanelFrame, moved) && abs(agent.debugPanelFrame.width - moved.width) < 1.5)
                agent.debugDragRightEdge(by: 80) // a size set by hand
                let handSized = agent.debugPanelFrame
                check("a drag on the right edge resizes the chat by hand",
                      abs(handSized.width - moved.width - 80) < 1.5 && sameCorner(handSized, moved) && agent.debugIsManualSize)
                dock.debugMinimize(agent)
                after(1.0) {
                    check("it minimizes into the sidebar", agent.debugIsMinimized)
                    sidebar.debugClickRow(0)
                    after(1.0) {
                        check("it reopens right where you left it", sameCorner(agent.debugPanelFrame, moved))
                        check("…at the size you set by hand", agent.debugPanelFrame.size == handSized.size)
                        sidebar.debugClickDelete(0) // the × on its row
                    }
                }
                }
            }
        }
        after(7.2) {
            check("× on the row deletes the chat", first == nil && dock.count == 0)
            check("no row is left", sidebar.debugTitles.isEmpty)
        }
        after(8.0) {
            check("an empty sidebar goes away", !sidebar.debugIsVisible)
            // A chat with nothing in it has nothing to keep: clicking away just removes it.
            dock.chatShortcut { Selection(text: "", appName: "Safari", context: ContextBox(resolved: nil), pid: 0, mouse: mouse) }
            weak var blank = dock.debugAgents.last
            check("a blank chat opens", blank != nil)
            after(0.8) {
                blank?.dismissGesture()
                after(0.8) {
                    check("clicking away from a blank chat removes it", blank == nil && dock.count == 0)
                    folded()
                }
            }
        }
        /// Folded, the sidebar is a slim strip, and a chat still minimizes into it.
        func folded() {
            dock.open(selection("one"), iconFrame: icon)
            weak var agent = dock.debugAgents.last
            after(0.8) {
                sidebar.toggle()
                after(0.6) {
                    check("folding shrinks the sidebar to a strip", sidebar.debugPanelFrame.width < 40 && !Settings.shared.sidebarOpen)
                    if let agent { dock.debugMinimize(agent) }
                    after(0.8) {
                        check("a chat still minimizes while the sidebar is folded", agent?.debugIsMinimized == true)
                        sidebar.toggle()
                        after(0.6) {
                            check("unfolding brings the rows back", sidebar.debugPanelFrame.width > 200 && Settings.shared.sidebarOpen)
                            agent?.close()
                            after(0.5) { ten() }
                        }
                    }
                }
            }
        }
        /// Ten chats fit, all open at once and not on top of each other; an eleventh is refused; a snip hides them for a moment.
        func ten() {
            let questions = (1...10).map { "Question number \($0) about supply and demand" }
            for q in questions {
                dock.open(selection(q), iconFrame: icon)
                dock.debugAgents.last?.debugInject(question: q, answer: "Answer.")
            }
            after(1.5) {
                check("ten chats fit", dock.count == 10 && sidebar.debugTitles.count == 10)
                let visible = AgentSidebar.dockScreen?.visibleFrame ?? screen.visibleFrame
                check("the sidebar fits on screen with ten rows", visible.insetBy(dx: -0.5, dy: -0.5).contains(sidebar.debugPanelFrame))
                let open = dock.debugOpenAgents
                check("all ten chats are open at once", dock.debugAgents.filter { !$0.debugIsMinimized }.count == 10 && open.count == 10)
                check("none of them is hidden or faded", dock.debugAgents.allSatisfy { $0.debugPanelAlpha > 0.9 })
                var distinct = true
                for (i, a) in open.enumerated() {
                    for b in open[(i + 1)...] where abs(a.frame.minX - b.frame.minX) < 20 && abs(a.frame.maxY - b.frame.maxY) < 20 { distinct = false }
                }
                check("they don't sit exactly on top of each other", distinct)
                check("a chat has no timer to fade or tuck itself away", dock.debugAgents.allSatisfy { !$0.debugDecayActive })
                dock.open(selection("an eleventh"), iconFrame: icon)
                check("an eleventh chat is refused", dock.count == 10)
                check("…and the open chats are left alone", dock.debugAgents.filter { !$0.debugIsMinimized }.count == 10)
                dock.prepareForSnip()
                check("a snip hides every open chat for a moment", dock.debugAgents.allSatisfy { $0.debugHiddenForCapture && $0.debugPanelAlpha < 0.01 })
                dock.finishSnip()
                check("…and brings them all back", dock.debugAgents.allSatisfy { !$0.debugHiddenForCapture && $0.debugPanelAlpha > 0.9 })
                dock.debugAgents.forEach { $0.close() }
                after(0.8) {
                    check("deleting them all empties the dock", dock.count == 0)
                    oldWay()
                }
            }
        }
        /// With "Chats stay open" off, it works the old way: one chat open at a time, the rest in the sidebar.
        func oldWay() {
            Settings.shared.chatsStayOpen = false
            dock.open(selection("first"), iconFrame: icon)
            dock.debugAgents.last?.debugInject(question: "first", answer: "Answer.")
            dock.open(selection("second"), iconFrame: icon)
            dock.debugAgents.last?.debugInject(question: "second", answer: "Answer.")
            after(1.2) {
                check("old way: only the newest chat is open", dock.debugAgents.filter { !$0.debugIsMinimized }.count == 1)
                check("old way: a chat has its fade timer back", dock.debugAgents.last?.debugDecayActive == true)
                Settings.shared.chatsStayOpen = true
                dock.debugAgents.forEach { $0.close() }
                after(0.8) {
                    check("deleting them all empties the dock", dock.count == 0)
                    finish()
                }
            }
        }
        app.run()
        exit(0)
    }

    /// Merlin --capturetest: checks Screen Recording permission and grabs one frame.
    static func captureTest() -> Never {
        print("screen recording permission: \(ScreenCapture.hasPermission)")
        ScreenCapture.capture(.screen, at: NSEvent.mouseLocation, pid: 0) { data in
            if let data, let rep = NSBitmapImageRep(data: data) {
                print("CAPTURE PASS: \(rep.pixelsWide)x\(rep.pixelsHigh) JPEG, \(data.count / 1024) KB")
                exit(0)
            }
            print("CAPTURE FAIL (no permission for this process, or capture error)")
            exit(1)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { print("CAPTURE FAIL: timed out"); exit(2) }
        dispatchMain()
    }

    private static func renderTestImage(_ text: String) -> Data {
        let image = NSImage(size: NSSize(width: 520, height: 140), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            (text as NSString).draw(at: NSPoint(x: 24, y: 56), withAttributes: [
                .font: NSFont.boldSystemFont(ofSize: 28), .foregroundColor: NSColor.black,
            ])
            return true
        }
        let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])!
    }

    static func unitTests() -> Never {
        setvbuf(stdout, nil, _IOLBF, 0) // line by line, so a run that hangs shows where it stopped
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "ok   " : "FAIL ") + name)
            if !ok { failures += 1 }
        }

        // The checks must never write into the real Application Support folder: a stray "Merlin" folder there would
        // look like "already migrated" and stop the one-time copy of the old "Margin" data.
        UsageLog.url = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-unittest-usage-\(UUID().uuidString).jsonl")
        GlowTests.run(check)
        OrbTests.run(check)

        // Context window trimming
        let doc = "Para one is about setup.\nPara two says closures capture variables by reference here.\nPara three wraps up."
        check("context: whole doc when small",
              SelectionReader.contextWindow(in: doc, around: "capture variables", radius: 800) == doc)
        let cut = SelectionReader.contextWindow(in: doc, around: "capture variables", radius: 30)
        check("context: trims partial paragraphs at cut edges",
              cut == "Para two says closures capture variables by reference here.")
        check("context: nil when it adds nothing",
              SelectionReader.contextWindow(in: "just this", around: "just this", radius: 800) == nil)
        check("context: nil when selection not found",
              SelectionReader.contextWindow(in: doc, around: "missing", radius: 800) == nil)

        check("markdown: list items get bullets, bold still works",
              String(MarkdownText.inline("- **term**: meaning\n* other").characters) == "• term: meaning\n• other")

        // Summaries
        let longPassage = String(repeating: "Opportunity cost is the value of the next-best choice. ", count: 160)
        check("summary: long passages are kept whole for summaries (cut at 4000 characters otherwise)",
              Prompts.first(app: "Safari", selection: longPassage, context: nil, question: Prompts.Summary.meaning.prompt,
                            selectionLimit: Prompts.maxSummarySelection).contains(longPassage)
              && !Prompts.first(app: "Safari", selection: longPassage, context: nil, question: "What?").contains(longPassage))
        check("summary: two choices, recognized as summaries",
              Prompts.Summary.allCases.count == 2 && Prompts.Summary.allCases.allSatisfy { Prompts.isSummary($0.prompt) }
              && !Prompts.isSummary(Prompts.emptySubmit))

        // Keyboard shortcuts
        let optShift: CGEventFlags = [.maskAlternate, .maskShift]
        check("hotkey: Option+Shift+Tab opens a chat", Hotkeys.action(keyCode: 48, flags: optShift, tabHeld: true) == .chat)
        check("hotkey: plain Tab and Shift+Tab pass through",
              Hotkeys.action(keyCode: 48, flags: [], tabHeld: true) == nil
              && Hotkeys.action(keyCode: 48, flags: .maskShift, tabHeld: true) == nil)
        check("hotkey: Cmd+Option+Shift+Tab and Ctrl+Option+Shift+Tab pass through",
              Hotkeys.action(keyCode: 48, flags: optShift.union(.maskCommand), tabHeld: true) == nil
              && Hotkeys.action(keyCode: 48, flags: optShift.union(.maskControl), tabHeld: true) == nil)
        check("hotkey: Tab+\\ snips, \\ alone types", Hotkeys.action(keyCode: 42, flags: [], tabHeld: true) == .snip
              && Hotkeys.action(keyCode: 42, flags: [], tabHeld: false) == nil)
        let blank = Prompts.first(app: "Safari", selection: "", context: nil, question: "What is this chart?", hasScreenshot: true)
        check("prompt: a blank chat says nothing is highlighted",
              blank.contains("Nothing is highlighted") && blank.contains("screenshot") && !blank.contains("Highlighted: «"))

        // Markdown segments
        let segs = MarkdownText.segments("Intro text\n```js\nconst a = 1;\n```\nAfter")
        check("markdown: 3 segments", segs.count == 3)
        check("markdown: code body strips language tag", segs.count == 3 && segs[1].isCode && segs[1].text == "const a = 1;")
        check("markdown: unclosed fence while streaming is code",
              MarkdownText.segments("Hi\n```\nlet x").last?.isCode == true)

        // Prompt building
        let p = Prompts.first(app: "Claude", selection: "foo", context: nil, question: "why?")
        check("prompt: omits empty context", !p.contains("Surrounding"))
        check("prompt: includes question", p.hasSuffix("Question: why?"))

        let shot = Prompts.first(app: "Claude", selection: "foo", context: nil, question: "why?", hasScreenshot: true)
        check("prompt: mentions screenshot", shot.contains("screenshot"))
        check("prompt: web rules only when search is on",
              Prompts.system(webSearch: true).contains("web search") && !Prompts.system(webSearch: false).contains("web search"))

        let snipPrompt = Prompts.first(app: "Preview", selection: "", context: nil, question: "what is this?",
                                       hasScreenshot: true, hasSnip: true)
        check("prompt: snip explains both images",
              snipPrompt.contains("first attached image") && snipPrompt.contains("second image") && !snipPrompt.contains("Highlighted"))

        // Streaming markdown never flashes raw symbols
        check("soften: closes open bold", MarkdownText.softenPartial("this is **imp") == "this is **imp**")
        check("soften: drops a half-typed marker", MarkdownText.softenPartial("this is *") == "this is ")
        check("soften: closes open code", MarkdownText.softenPartial("use `let x") == "use `let x`")
        check("soften: hides a link's half-typed URL",
              MarkdownText.softenPartial("see [swift.org](https://www.sw") == "see swift.org")
        check("soften: leaves finished text alone",
              MarkdownText.softenPartial("**done** and [a](b)") == "**done** and [a](b)")

        // Snip downscaling
        let big = NSImage(size: NSSize(width: 3000, height: 1000), flipped: false) { r in
            NSColor.systemPurple.setFill(); r.fill(); return true
        }
        let bigPNG = NSBitmapImageRep(data: big.tiffRepresentation!)!.representation(using: .png, properties: [:])!
        let snipJPEG = Snipper.downscaledJPEG(bigPNG).flatMap { NSBitmapImageRep(data: $0) }
        check("snip: downscaled to Claude's 1568px edge, aspect kept",
              snipJPEG?.pixelsWide == 1568 && abs((snipJPEG?.pixelsHigh ?? 0) - 523) <= 1)

        // Tool activity labels
        check("activity: search query",
              ClaudeSession.activityLabel(tool: "WebSearch", input: ["query": "swift 6.4"]) == "Searching “swift 6.4”")
        check("activity: fetch host without www",
              ClaudeSession.activityLabel(tool: "WebFetch", input: ["url": "https://www.swift.org/install/"]) == "Reading swift.org")
        check("activity: placeholder before input arrives",
              ClaudeSession.activityLabel(tool: "WebSearch", input: nil) == "Searching the web…")


        FeatureTests.run(check)

        // Clipboard snapshot/restore (restores the user's real clipboard afterwards too)
        let pb = NSPasteboard.general
        let userClipboard = PasteboardSnapshot.take(pb)
        pb.clearContents()
        let item = NSPasteboardItem()
        item.setString("MERLIN-ORIGINAL", forType: .string)
        item.setData(Data("{\\rtf1 MERLIN}".utf8), forType: .rtf)
        pb.writeObjects([item])
        let snap = PasteboardSnapshot.take(pb)
        pb.clearContents()
        pb.setString("SOMETHING-COPIED", forType: .string)
        snap.restore(to: pb)
        check("pasteboard: string restored", pb.string(forType: .string) == "MERLIN-ORIGINAL")
        check("pasteboard: rtf restored", pb.data(forType: .rtf) == Data("{\\rtf1 MERLIN}".utf8))
        userClipboard.restore(to: pb)

        print(failures == 0 ? "UNITTEST PASS" : "UNITTEST FAIL (\(failures))")
        exit(failures == 0 ? 0 : 1)
    }
}
