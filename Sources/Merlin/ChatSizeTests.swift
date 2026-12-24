import AppKit
import SwiftUI

extension FeatureTests {
    /// The four chat sizes, the full screen and back, what a new chat starts at, a question that failed and is asked again,
    /// and (windowed) real clicks and drags on a real chat window.
    @MainActor
    static func chatSizeChecks(_ check: (String, Bool) -> Void) {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 875)
        check("size: four of them, and each is wider than the one before", ChatSize.allCases.count == 4
              && ChatSize.small.width < ChatSize.regular.width && ChatSize.regular.width < ChatSize.large.width)
        for screen in [CGRect(x: 0, y: 0, width: 1440, height: 875), CGRect(x: 0, y: 40, width: 1280, height: 720), CGRect(x: 1440, y: -200, width: 2560, height: 1400)] {
            let big = ChatFrame.big(in: screen), side = SideSpace(width: big.width)
            check("size: on a \(Int(screen.width)) pt screen the big window is on it, in the middle", screen.contains(big)
                  && abs(big.midX - screen.midX) < 1 && abs(big.midY - screen.midY) < 1 && big.width >= 1200 && big.height >= 680)
            // Edge, messages, gap, panel, edge: that is all of it.
            check("size: …with no empty side", side.map { abs($0.column + $0.panel + SideSpace.gap + 2 * HeaderSpace(width: big.width).edge - big.width) < 1 } == true)
        }
        check("size: a larger chat shows more of the answer before it scrolls",
              ChatSize.small.threadHeight(screen: 875) < ChatSize.regular.threadHeight(screen: 875)
              && ChatSize.regular.threadHeight(screen: 875) < ChatSize.large.threadHeight(screen: 875))
        check("size: a large chat leaves room for its header and question on a small screen", ChatSize.large.threadHeight(screen: 640) == 400
              && ChatSize.large.threadHeight(screen: 200) == 160)
        check("size: a double-click opens the big window, and leaving it is always the default size",
              ChatSize.small.toggled == .full && ChatSize.large.toggled == .full && ChatSize.full.toggled == .regular)
        check("size: a new chat starts at the size picked last, but never at the big window",
              ChatSize.start(saved: "large") == .large && ChatSize.start(saved: "small") == .small
              && ChatSize.start(saved: "full") == .regular && ChatSize.start(saved: nil) == .regular && ChatSize.start(saved: "huge") == .regular)

        let fitted = ChatFrame.fit(CGRect(x: 1300, y: -40, width: 2000, height: 2000), into: screen, margin: 8)
        check("frame: bigger than the screen is trimmed to it and put inside", fitted == screen)
        let inside = ChatFrame.fit(CGRect(x: 1200, y: 200, width: 400, height: 300), into: screen, margin: 8)
        check("frame: off the screen's side comes back inside, 8 pt from the edge", inside == CGRect(x: 1032, y: 200, width: 400, height: 300))

        // What is saved, and what an older build saved.
        do {
            let d = MemoryDefaults()
            d.set(700.0, forKey: "chatWidth"); d.set(450.0, forKey: "chatHeight"); d.set(true, forKey: "largePopup")
            let s = Settings(defaults: d)
            check("size saved: a dragged size from an older build changes nothing", ChatSize.start(saved: s.chatSizeName) == .regular)
            s.chatSizeName = ChatSize.large.rawValue
            check("size saved: a second reader of the same store sees it", ChatSize.start(saved: Settings(defaults: d).chatSizeName) == .large)
            check("size saved: the older build's values stay on disk", d.double(forKey: "chatWidth") == 700 && d.bool(forKey: "largePopup"))
        }
        retryChecks(check)

        guard ProcessInfo.processInfo.environment["MERLIN_HEADLESS_TESTS"] == nil else { return }
        windowedSize(check)
    }

    /// A question that got no answer says why, keeps what had arrived, and can be asked again in its place.
    private static func retryChecks(_ check: (String, Bool) -> Void) {
        let blank = Selection(text: "", appName: "Safari", context: ContextBox(resolved: nil), pid: 0, mouse: .zero)
        let model = AskModel(selection: blank, footnote: "")
        model.turns = [AskModel.Turn(question: "one", answer: "1", done: true), AskModel.Turn(question: "two", answer: "Half of")]
        model.isStreaming = true
        model.fail(Internet.offMessage)
        check("fail: the reason stands apart from the words that had arrived", model.turns[1].answer == "Half of" && model.turns[1].failure == Internet.offMessage)
        check("fail: the chat can still be used", model.fatal == nil && model.canSubmit && model.beings == .failed)
        check("fail: a failed question is not told to the next session", model.earlierExchanges(excludingNewest: false).map(\.question) == ["one"])
        let id = model.turns[1].id
        check("retry: the same question works again, in its own place", model.beginRetry() && model.turns.count == 2 && model.turns[1].id == id
              && model.turns[1].answer.isEmpty && !model.turns[1].isError && model.isStreaming && model.beings == .thinking)
        check("retry: not while it works", !model.beginRetry())
        let good = AskModel(selection: blank, footnote: "")
        good.turns = [AskModel.Turn(question: "one", answer: "1", done: true)]
        check("retry: not after an answer that arrived", !good.beginRetry() && good.turns[0].answer == "1")
        let unused = AskModel(selection: blank, footnote: "")
        unused.fail("Claude isn't installed")
        check("fail: before any question, the chat says so and stops", unused.fatal == "Claude isn't installed" && !unused.canSubmit)

        check("offline: the command's network errors are said in plain words",
              ["API Error: Unable to connect to API (ENOTFOUND)", "TypeError: fetch failed", "API Error: Connection error."]
                .allSatisfy { ClaudeSession.friendly($0).hasPrefix(Internet.offMessage + "\n\n(") })
        check("offline: other errors keep their own words", ClaudeSession.friendly("Something odd") == "Something odd"
              && ClaudeSession.friendly("Usage limit reached").hasPrefix("You've hit"))
    }

    /// Real mouse events into a real chat window (transparent, click-through), as in `headerPressChecks`.
    @MainActor
    private static func windowedSize(_ check: (String, Bool) -> Void) {
        let blank = Selection(text: "", appName: "Safari", context: ContextBox(resolved: nil), pid: 0, mouse: .zero)
        let model = AskModel(selection: blank, footnote: "Sonnet")
        let panel = ChatPanel(size: NSSize(width: model.width, height: 320), canKey: false)
        var sizes = 0, fills = 0
        model.onSizeMenu = { sizes += 1 }
        model.onHeaderTap = { if panel.headerClickCount == 2 { fills += 1 } } // as AskPanelController wires it
        let host = NSHostingView(rootView: ThemedRoot { AskView(model: model) })
        host.frame = NSRect(origin: .zero, size: panel.frame.size)
        host.autoresizingMask = [.width, .height]
        let content = NSView(frame: host.frame)
        content.addSubview(host)
        panel.contentView = content
        let vf = panel.visibleArea
        panel.setFrame(NSRect(x: vf.minX + 200, y: vf.minY + 200, width: model.width, height: 320), display: false)
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))

        /// `screen` is a screen point; the event carries it in the window's current coordinates.
        func send(_ type: NSEvent.EventType, _ screen: NSPoint, clicks: Int = 1) {
            let at = NSPoint(x: screen.x - panel.frame.minX, y: screen.y - panel.frame.minY)
            panel.sendEvent(NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: clicks,
                                               pressure: type == .leftMouseUp ? 0 : 1)!)
        }
        func drag(from a: NSPoint, by d: NSPoint) {
            send(.leftMouseDown, a)
            for i in 1...5 {
                let f = CGFloat(i) / 5
                send(.leftMouseDragged, NSPoint(x: a.x + d.x * f, y: a.y + d.y * f))
            }
            send(.leftMouseUp, NSPoint(x: a.x + d.x, y: a.y + d.y))
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        func click(_ screen: NSPoint, clicks: Int) {
            send(.leftMouseDown, screen, clicks: clicks)
            send(.leftMouseUp, screen, clicks: clicks)
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }

        var f = panel.frame
        drag(from: NSPoint(x: f.maxX - 2, y: f.minY + 120), by: NSPoint(x: 60, y: 0))
        check("size (real events): a drag on the edge changes nothing", panel.frame == f)
        let empty = NSPoint(x: f.midX, y: f.maxY - 26)
        drag(from: empty, by: NSPoint(x: 10, y: -10))
        check("size (real events): the header moves the window, at the same size",
              abs(panel.frame.minX - f.minX - 10) < 0.5 && abs(panel.frame.minY - f.minY + 10) < 0.5 && panel.frame.size == f.size)
        f = panel.frame

        // A double-click on empty header space fills (once); a single click does nothing.
        let mid = NSPoint(x: f.minX + 80, y: f.maxY - 26) // the title side takes no clicks itself
        click(mid, clicks: 1)
        let afterSingle = fills
        click(mid, clicks: 2)
        check("double-click (real events): a single click on the header fills nothing", afterSingle == 0)
        check("double-click (real events): a double-click on empty header space fills the screen", fills == 1 && sizes == 0)

        // The size button: find it along the header row, then double-click it. Two button clicks, no extra fill.
        var sizeSpot: NSPoint?
        for x in stride(from: f.maxX - 8, through: f.midX, by: -4) {
            let at = NSPoint(x: x, y: f.maxY - 26)
            let before = sizes
            click(at, clicks: 1)
            if sizes != before { sizeSpot = at; break }
        }
        check("header click (real events): the size button gets its click", sizeSpot != nil)
        if let spot = sizeSpot {
            let (s0, f0) = (sizes, fills)
            RunLoop.current.run(until: Date().addingTimeInterval(0.6)) // past the double-click interval
            click(spot, clicks: 1)
            click(spot, clicks: 2)
            check("double-click (real events): a double-click on the size button is two button clicks and no header fill", sizes == s0 + 2 && fills == f0)
        }
        panel.orderOut(nil)
    }
}
