import AppKit
import SwiftUI

/// `Merlin --chromeshots <dir>`: headless pictures of the popup chrome at its natural height (chat states),
/// light and dark. Nothing is ever shown on screen.
enum ChromeShots {
    @MainActor static func run(directory: String) -> Never {
        _ = NSApplication.shared
        Motion.still = true
        let out = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for (name, scheme, appearance) in [("dark", ColorScheme.dark, NSAppearance(named: .darkAqua)!), ("light", .light, NSAppearance(named: .aqua)!)] {
            NSApp.appearance = appearance
            func save<V: View>(_ file: String, width: CGFloat, _ view: V) {
                let framed = view.frame(width: width).padding(24)
                    .background(LinearGradient(colors: scheme == .dark ? [Color(white: 0.22), Color(white: 0.30)] : [Color(white: 0.74), Color(white: 0.84)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .environment(\.colorScheme, scheme)
                let host = NSHostingView(rootView: framed)
                host.appearance = appearance
                host.frame = NSRect(x: 0, y: 0, width: width + 48, height: 900)
                host.settleLayout(passes: 4, interval: 0.12)
                let fit = host.fittingSize
                host.frame = NSRect(origin: .zero, size: CGSize(width: width + 48, height: max(60, fit.height)))
                host.settleLayout(passes: 2, interval: 0.1)
                guard let rep = host.snapshotRep() else { return }
                try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("\(file)-\(name).png"))
            }
            func panel<V: View>(_ v: V) -> some View {
                v.background(Color(white: 0.16)) // the card is dark in both appearances
                    .clipShape(RoundedRectangle(cornerRadius: AskPanelController.cornerRadius, style: .continuous))
            }
            func model(_ turns: [AskModel.Turn], streaming: Bool = false) -> AskModel {
                let sel = Selection(text: "A closure captures the variables around it by reference, so a later change is visible inside it.",
                                    appName: "Safari", context: ContextBox(resolved: nil), pid: 0, mouse: .zero)
                let m = AskModel(selection: sel, footnote: "Sonnet · web search on · sees your screen")
                m.turns = turns; m.isStreaming = streaming
                if streaming { m.status = "Searching “swift closures capture list”" }
                return m
            }
            save("c-empty", width: 420, panel(AskView(model: model([]))))
            save("c-thinking", width: 420, panel(AskView(model: model([AskModel.Turn(question: "Can you give me an example?")], streaming: true))))
            save("c-answer", width: 420, panel(AskView(model: model([AskModel.Turn(question: "Can you give me an example?", answer: "A closure **keeps the variable alive** and sees later changes.\n\n- Captured variables are shared\n- Use `[weak self]`\n\nSources: [Swift book](https://docs.swift.org/x), [Apple](https://developer.apple.com/y)", done: true)]))))
            let learn = model([AskModel.Turn(question: "Why does it see later changes?", answer: "The closure holds a ==reference to the variable==, not a copy of its value, so a later change is visible inside it.", done: true)])
            learn.learnMode = true
            save("c-learn-answer", width: 420, panel(AskView(model: learn)))
            let blank = Selection(text: "", appName: "Safari", context: ContextBox(resolved: nil), pid: 0, mouse: .zero)
            save("c-learn-blank-off", width: 420, panel(AskView(model: AskModel(selection: blank, footnote: "Sonnet · web search on"))))
            let blankOn = AskModel(selection: blank, footnote: "Sonnet · web search on"); blankOn.learnMode = true
            save("c-learn-blank-on", width: 420, panel(AskView(model: blankOn)))
        }
        exit(0)
    }
}
