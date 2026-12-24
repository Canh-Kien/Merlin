import AppKit

extension SelfTest {
    /// Highlights words in a chat's own answer with real mouse events (the pointer itself stays still) and asks about them.
    /// A chat is on the screen for some seconds; nothing is sent to Claude and nothing is saved.
    static func partTest() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        AskPanelController.demoMode = true
        UserDefaults.standard.setVolatileDomain(["chatsStayOpen": true, "saveHistory": false, "askStyle": "box"], forName: UserDefaults.argumentDomain)
        let dock = AgentDock(), box = AskBox()
        var failures = 0
        func check(_ name: String, _ ok: Bool) { print((ok ? "ok   " : "FAIL ") + name); if !ok { failures += 1 } }
        func after(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }

        dock.onHighlight = { chat, part, start, end in
            let words = Selection(text: part, appName: AppName.shown, context: ContextBox(resolved: nil), pid: 0, mouse: end)
            box.show(words, from: start, to: end, in: chat) { [weak chat] in chat?.ask(about: part, $0) ?? true }
        }
        dock.onPutAway = { if box.chat === $0 { box.hide() } }
        dock.isAskedAbout = { box.chat === $0 }

        let screen = NSScreen.main ?? NSScreen.screens[0], mouse = TestSpot.mouse(on: screen)
        let chat = dock.open(Selection(text: "terminal velocity", appName: "Safari", context: ContextBox(resolved: nil), pid: 0, mouse: mouse),
                             iconFrame: NSRect(x: mouse.x, y: mouse.y, width: 26, height: 26))
        chat.debugInject(question: "Why does it stop speeding up?", answer: "Drag grows with speed until it balances the weight.\n\nThen $F = 0$ and the speed stays at $v = \\sqrt{\\frac{2mg}{\\rho A C}}$ for good.\n\n1. $2x = 4$\n2. $x = 2$")
        var sent: [String] = []
        chat.debugModel.onAsk = { sent.append($0) }

        func window() -> NSWindow? { app.windows.first { $0 is ChatPanel && $0.isVisible } }
        /// The selectable lines of the answers, from the top.
        func lines(_ v: NSView) -> [NSView] {
            String(describing: type(of: v)).contains("SelectionTextField") ? [v] : v.subviews.flatMap(lines)
        }
        func line(_ i: Int) -> NSRect? {
            guard let c = window()?.contentView else { return nil }
            let all = lines(c).map { $0.convert($0.bounds, to: nil) }.sorted { $0.maxY > $1.maxY }
            return all.indices.contains(i) ? all[i] : nil
        }
        /// The lines that are only an equation, from the top.
        func bare(_ i: Int) -> NSRect? {
            guard let c = window()?.contentView else { return nil }
            let all = lines(c).filter { ($0 as? NSTextField)?.stringValue == "\u{FFFC}" }.map { $0.convert($0.bounds, to: nil) }.sorted { $0.maxY > $1.maxY }
            return all.indices.contains(i) ? all[i] : nil
        }
        func post(_ type: NSEvent.EventType, _ p: NSPoint, _ clicks: Int = 1) {
            guard let w = window(), let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                                              context: nil, eventNumber: 0, clickCount: clicks, pressure: 1) else { return }
            app.postEvent(e, atStart: false)
        }
        func drag(_ a: NSPoint, _ b: NSPoint) {
            post(.leftMouseDown, a)
            for i in 1...6 { post(.leftMouseDragged, NSPoint(x: a.x + (b.x - a.x) * CGFloat(i) / 6, y: a.y + (b.y - a.y) * CGFloat(i) / 6)) }
            post(.leftMouseUp, b)
        }

        after(1.2) {
            check("the answer's lines can be highlighted", line(0) != nil && line(1) != nil)
            if let r = line(0) { drag(NSPoint(x: r.minX + 3, y: r.maxY - 8), NSPoint(x: r.minX + 150, y: r.maxY - 8)) }
        }
        after(2.0) {
            print("     words: \(box.debugWords ?? "none")")
            check("a drag over an answer opens the question box with those words", box.debugPanel.isVisible && box.debugWords?.hasPrefix("Drag grows") == true)
            check("the box is near the words and on the screen", screen.frame.contains(box.debugPanel.frame) && box.debugPanel.frame.size == AskBox.size)
            check("…and it belongs to that chat", box.chat === chat)
            box.model.draft = "why?"
            box.submit()
        }
        after(2.6) {
            let turn = chat.debugTurns.last
            check("the question goes to the same chat, with the part", chat.debugTurns.count == 2 && turn?.part?.hasPrefix("Drag grows") == true && turn?.asked == "why?")
            check("Claude is told which part", sent.count == 1 && sent[0].contains("this part of your answer") && sent[0].contains("Drag grows") && sent[0].hasSuffix("why?"))
            check("the saved words hold the part too", turn?.question.hasPrefix("“Drag grows") == true)
            check("the box is gone", !box.debugPanel.isVisible && box.chat == nil)
            if let r = line(0) { drag(NSPoint(x: r.minX + 3, y: r.maxY - 8), NSPoint(x: r.minX + 150, y: r.maxY - 8)) }
        }
        after(3.2) {
            check("while an answer is on its way, no box opens", !box.debugPanel.isVisible)
            chat.debugModel.append("Because the forces balance.")
            chat.debugModel.finishTurn()
        }
        after(4.4) {
            UserDefaults.standard.setVolatileDomain(["chatsStayOpen": true, "saveHistory": false, "askStyle": "logo"], forName: UserDefaults.argumentDomain)
            if let r = line(1) { drag(NSPoint(x: r.minX + 3, y: r.maxY - 12), NSPoint(x: r.maxX - 3, y: r.minY + 8)) }
        }
        after(5.2) {
            print("     words: \(box.debugWords ?? "none")")
            check("equations come along as LaTeX", box.debugWords?.contains("$F = 0$") == true && box.debugWords?.contains("\\sqrt") == true)
            check("the small logo opens when you chose it", box.debugPanel.isVisible && box.debugPanel.frame.size == AskBox.logoSize)
            let p = box.debugPanel, middle = NSPoint(x: 16, y: 16)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let e = NSEvent.mouseEvent(with: type, location: middle, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: p.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { app.postEvent(e, atStart: false) }
            }
        }
        after(6.0) {
            check("a click on the logo opens the box in its place", box.debugPanel.isVisible && box.debugPanel.frame.size == AskBox.size && box.isHolding)
            check("…ready to type", box.debugPanel.firstResponder is NSTextView)
            box.hide()
            if let r = bare(1) { drag(NSPoint(x: r.minX + 2, y: r.midY), NSPoint(x: r.maxX + 4, y: r.midY)) }
        }
        after(6.8) {
            print("     words: \(box.debugWords ?? "none")")
            check("of two lines that look alike, the one you highlighted", box.debugWords == "$x = 2$")
            box.hide()
            if let r = bare(0) { drag(NSPoint(x: r.minX + 2, y: r.midY), NSPoint(x: r.maxX + 4, y: r.midY)) }
        }
        after(7.6) {
            print("     words: \(box.debugWords ?? "none")")
            check("…and the other one", box.debugWords == "$2x = 4$")
            chat.dismissGesture()
        }
        after(8.4) {
            check("the box goes away with its chat", !box.debugPanel.isVisible)
            print(failures == 0 ? "PARTTEST PASS" : "PARTTEST FAIL (\(failures))")
            exit(failures == 0 ? 0 : 1)
        }
        app.run()
        exit(1)
    }
}
