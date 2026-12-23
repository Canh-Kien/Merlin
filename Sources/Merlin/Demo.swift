import AppKit
import SwiftUI

/// `Merlin --demo <dir>`: drives one real agent through open → ask → stream → minimize →
/// done → expand → close, saving snapshots of Merlin's own windows (no screen permission needed).
/// Never takes keyboard focus.
enum Demo {
    /// `Merlin --summarydemo <dir>`: a chat on a passage → the Summarize button → its two choices → each summary
    /// (real Claude calls), saving a snapshot at every step.
    static func summaries(outputDirectory: String) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        AskPanelController.demoMode = true
        let dir = URL(fileURLWithPath: outputDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func save(_ name: String, _ image: CGImage?) {
            guard let image else { return print("  (no image for \(name))") }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                .write(to: dir.appendingPathComponent(name))
            print("  saved \(name) \(image.width)x\(image.height)")
        }
        func after(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }
        let passage = """
        Opportunity cost is the value of the next-best alternative you give up when you make a choice. Because \
        resources such as time, money and labor are scarce, every decision involves a trade-off: spending an evening \
        studying means not spending it working a paid shift, so the forgone wages are part of the real cost of \
        studying. Economists argue that rational decision-makers weigh marginal benefits against marginal costs, \
        including these hidden opportunity costs, rather than looking only at explicit, out-of-pocket expenses. This \
        is why a "free" concert ticket still has a cost (the time you could have used elsewhere) and why firms \
        compare a project's return with what the same money could earn in the next-best project.
        """
        let dock = AgentDock()
        let screen = NSScreen.screens.first { $0.isBuiltIn } ?? NSScreen.main!
        let point = NSPoint(x: screen.visibleFrame.maxX - 560, y: screen.visibleFrame.maxY - 140)
        func open() -> AskPanelController? {
            dock.open(Selection(text: passage, appName: "Safari", context: ContextBox(resolved: nil), pid: 0, mouse: point),
                      iconFrame: NSRect(x: point.x, y: point.y - 26, width: 26, height: 26))
            return dock.debugAgents.last
        }
        func waitDone(_ agent: AskPanelController, _ tries: Int = 240, then: @escaping () -> Void) {
            if agent.phase == .done || agent.phase == .failed || tries == 0 { after(1.2, then) }
            else { after(0.5) { waitDone(agent, tries - 1, then: then) } }
        }
        guard let first = open() else { print("SUMMARYDEMO FAIL"); exit(1) }
        after(0.8) {
            save("summary-1-chips.png", first.debugSnapshot())
            first.debugChooseSummary()
            after(0.6) {
                save("summary-2-choices.png", first.debugSnapshot())
                first.debugSummarize(.keywords)
                waitDone(first) {
                    save("summary-3-keywords.png", first.debugSnapshot())
                    print("  keywords: \(first.phase)")
                    first.close()
                    after(0.6) {
                        guard let second = open() else { exit(1) }
                        after(0.8) {
                            second.debugSummarize(.meaning)
                            waitDone(second) {
                                save("summary-4-meaning.png", second.debugSnapshot())
                                print("  meaning: \(second.phase)")
                                second.close()
                                after(0.4) { print("SUMMARYDEMO DONE"); exit(0) }
                            }
                        }
                    }
                }
            }
        }
        app.run()
        exit(0)
    }

    static func run(outputDirectory: String) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        AskPanelController.demoMode = true
        let dir = URL(fileURLWithPath: outputDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let dock = AgentDock()
        let screen = NSScreen.screens.first { $0.isBuiltIn } ?? NSScreen.main!
        let point = NSPoint(x: screen.visibleFrame.maxX - 560, y: screen.visibleFrame.maxY - 140)
        let selection = Selection(text: "closures capture variables by reference, not by value",
                                  appName: "Claude", context: ContextBox(resolved: nil), pid: 0, mouse: point)
        dock.open(selection, iconFrame: NSRect(x: point.x, y: point.y - 26, width: 26, height: 26))
        guard let agent = dock.debugAgents.first else { fail("no agent opened") }
        if ProcessInfo.processInfo.environment["MERLIN_LIGHT"] != nil { for w in NSApp.windows { w.appearance = NSAppearance(named: .aqua) } }

        func save(_ name: String, _ image: CGImage?) {
            guard let image else { return print("  (no image for \(name))") }
            let url = dir.appendingPathComponent(name)
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
            print("  saved \(name) \(image.width)x\(image.height)")
        }
        func after(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }
        func fail(_ m: String) -> Never { print("DEMO FAIL: \(m)"); exit(1) }

        func savePNG(_ name: String, _ rep: NSBitmapImageRep?) {
            guard let rep, let png = rep.representation(using: .png, properties: [:]) else { return print("  (no \(name))") }
            try? png.write(to: dir.appendingPathComponent(name))
            print("  saved \(name) \(rep.pixelsWide)x\(rep.pixelsHigh)")
        }
        /// Several moments of an animation, side by side.
        func strip(_ frames: [NSBitmapImageRep]) -> NSBitmapImageRep? {
            guard let first = frames.first,
                  let out = NSBitmapImageRep.rgba(pixelsWide: first.pixelsWide * frames.count, pixelsHigh: first.pixelsHigh),
                  let ctx = NSGraphicsContext(bitmapImageRep: out) else { return nil }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ctx
            for (i, f) in frames.enumerated() {
                f.draw(in: NSRect(x: i * first.pixelsWide, y: 0, width: first.pixelsWide, height: first.pixelsHigh))
            }
            NSGraphicsContext.restoreGraphicsState()
            return out
        }

        // (The painted check of the old sidebar's circles is gone with them: the edge panel marks a done chat with a dot.)
        print("1 open"); after(0.8) {
            save("1-open.png", agent.debugSnapshot())
            print("2 ask"); agent.debugAsk("What does 'by reference' mean here? Check the web.")
            after(0.9) {
                save("2-thinking.png", agent.debugSnapshot())
                print("3 minimize (phase: \(agent.phase))"); dock.debugMinimize(agent)
                after(1.0) {
                    var frames: [NSBitmapImageRep] = []
                    func grab(_ n: Int, then next: @escaping () -> Void) {
                        if n > 1 { after(0.8) { grab(n - 1, then: next) } } else { next() }
                    }
                    func waitDone(_ tries: Int) {
                        if agent.phase == .done || agent.phase == .failed || tries == 0 {
                            after(1.0) {
                                // (The old sidebar's landing flash is gone: the edge panel is hidden while a chat lands.)
                            }
                            after(2.6) {
                                print("5 expand"); dock.debugExpand(agent)
                                after(1.2) {
                                    save("5-expanded.png", agent.debugSnapshot())
                                    print("frame after expand: \(agent.debugFrame)")
                                    print("6 fill the screen"); agent.debugToggleSize()
                                    after(1.0) {
                                        save("6-filled.png", agent.debugSnapshot())
                                        print("frame when filled: \(agent.debugFrame)")
                                        agent.debugToggleSize()
                                        after(1.0) {
                                            print("frame back to its size: \(agent.debugFrame)")
                                            agent.close()
                                            after(0.5) { print("DEMO DONE"); exit(0) }
                                        }
                                    }
                                }
                            }
                        } else { after(0.5) { waitDone(tries - 1) } }
                    }
                    grab(4) {
                        savePNG("3b-working-frames.png", strip(frames))
                        waitDone(80)
                    }
                }
            }
        }
        app.run()
        exit(0)
    }
}
