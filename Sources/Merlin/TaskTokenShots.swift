import AppKit
import SwiftUI

// Round 22 (R22-L): pictures of the task token and the work window's ends, written by `--taskshots <dir>` beside the
// R20 pictures. Fixture tasks only (made-up words, a fresh tray with no source): nothing reads or writes Merlin's data.
// Motion.still: every token at its end state. The strip floats over the desktop: the pictures put the real strip
// circles (the token on its dock plate) on a flat stand-in for a desktop, light and dark.

extension TaskWorkView {
    /// The seven phases in strip order, for the pictures and the tests.
    static let tokenPhases: [TaskTray.Phase] = [.queued, .running, .asking, .done, .failed, .declined, .stopped]

    /// A fixture job in a phase (made-up words; the times give "Done in 2 min 14 s").
    static func fixtureJob(_ phase: TaskTray.Phase, task: String = "Price ceilings sources", now: Date = Date()) -> AgentJobView {
        let started = now.addingTimeInterval(-134)
        var job = AgentJobView(id: UUID(), name: AgentPool.name(for: task), task: task, state: .working, step: "Reading the sources",
                               started: started, ended: nil, tokens: 0, costUSD: nil, resultNote: nil, result: nil, botID: nil)
        job.steps = ["Searching the web for price ceiling sources", "Reading two economics pages", "Comparing the examples"]
        switch phase {
        case .queued: job.state = .queued; job.started = nil; job.steps = nil
        case .running: break
        case .asking:
            job.state = .stopped; job.needsAnswer = true; job.ended = now
            job.result = "Which course should the note go in: microeconomics or policy?"
            job.choices = ["Microeconomics", "Policy"]
        case .done:
            job.state = .done; job.ended = now
            job.result = "Done: Three sources on price ceilings are in the note, with one example each."
        case .failed:
            job.state = .failed; job.ended = now
            job.result = "The web search returned no results (timeout after 30 s)"
        case .declined:
            job.state = .stopped; job.declined = true; job.ended = now
            job.result = "No email was sent: you said no to the send."
        case .stopped:
            job.state = .stopped; job.ended = now
            job.result = "Stopped: it took over 10 min."
        }
        job.step = job.result.map(AgentPool.firstLine) ?? job.step
        return job
    }

    /// Writes app-tokens-light.png, app-tokens-dark.png and the four app-window pictures into `dir`.
    @MainActor static func renderTokenShots(to dir: URL) {
        for dark in [false, true] {
            let out = dir.appendingPathComponent("app-tokens-\(dark ? "dark" : "light").png")
            snapshot(TaskTokenSheet(dark: dark), size: TaskTokenSheet.size, dark: dark, to: out)
        }
        let tray = TaskTray(source: nil)
        let task = "Find three sources on price ceilings and put them in my economics note"
        let jobs: [(String, AgentJobView)] = [("done", fixtureJob(.done, task: task)), ("fault", fixtureJob(.failed, task: task)),
                                              ("stopped", fixtureJob(.stopped, task: task)), ("needs-you", fixtureJob(.asking, task: task))]
        tray.sync(jobs: jobs.map(\.1), history: [])
        for (name, job) in jobs {
            let view = TaskWorkView(id: job.id, tray: tray, bots: nil)
            layerSnapshot(view, size: TaskWorkWindow.size, dark: false, to: dir.appendingPathComponent("app-window-\(name).png"))
        }
    }

    /// The token sheet: SwiftUI's own renderer (ImageRenderer, 2x), which keeps the greyscale filter that a
    /// layer snapshot (`cacheDisplay`) drops. The work window uses the layer snapshot (ImageRenderer leaves a ScrollView empty).
    @MainActor private static func snapshot<V: View>(_ view: V, size: CGSize, dark: Bool, to out: URL) {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, dark ? .dark : .light)
            .frame(width: size.width, height: size.height))
        renderer.scale = 2
        var image: CGImage?
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance { image = renderer.cgImage }
        if let image {
            let rep = NSBitmapImageRep(cgImage: image)
            try? rep.representation(using: .png, properties: [:])?.write(to: out)
        }
        print("TASKSHOT \(out.path)")
    }

    @MainActor private static func layerSnapshot<V: View>(_ view: V, size: CGSize, dark: Bool, to out: URL) {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, dark ? .dark : .light)
            .frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = host.appearance
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: out)
        }
        print("TASKSHOT \(out.path)")
    }
}

/// The token sheet: the real strip circles (token on its plate, 48 pt slots) at real size, at 3x, and at 3x in
/// greyscale, on a flat desktop stand-in.
private struct TaskTokenSheet: View {
    let dark: Bool
    static let size = CGSize(width: 1300, height: 600)
    private let cell: CGFloat = 156

    var body: some View {
        let ink = dark ? Color(white: 0.92) : Color(white: 0.12)
        VStack(alignment: .leading, spacing: 18) {
            Text(dark ? "Task tokens, dark (R22-L, the real TaskCircle on its plate)" : "Task tokens, light (R22-L, the real TaskCircle on its plate)")
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(ink)
            row("real size", ink) {
                HStack(spacing: AgentArcStyle.stripSpacing) { ForEach(TaskWorkView.tokenPhases, id: \.self) { circle($0) } }
            }
            row("3x", ink) { big(grey: false, ink) }
            row("3x greyscale", ink) { big(grey: true, ink) }
        }
        .padding(24)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(dark ? Color(white: 0.24) : Color(white: 0.84))
    }

    private func row<C: View>(_ label: String, _ ink: Color, @ViewBuilder _ content: () -> C) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(ink.opacity(0.7)).frame(width: 96, alignment: .leading)
            content()
        }
    }

    private func big(grey: Bool, _ ink: Color) -> some View {
        HStack(spacing: 0) {
            ForEach(TaskWorkView.tokenPhases, id: \.self) { phase in
                VStack(spacing: 4) {
                    circle(phase).scaleEffect(3).frame(width: cell, height: cell)
                    if !grey { Text(String(describing: phase)).font(.system(size: 11)).foregroundStyle(ink.opacity(0.7)) }
                }
                .grayscale(grey ? 1 : 0)
            }
        }
    }

    private func circle(_ phase: TaskTray.Phase) -> some View {
        TaskCircle(item: TaskTray.Item(job: TaskWorkView.fixtureJob(phase), source: .run), palette: .standard, live: false) {}
    }
}
