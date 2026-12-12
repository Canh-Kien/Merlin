import AppKit

/// Round 20 (B3): the focus probe. `Merlin --focusprobe <dir>` calls the front-taking tools once each through
/// `AgentTools` with a stand-in setup (a fixture app list, a temporary dock, no dialog says yes, a mail compose that
/// refuses a send) and reports, per tool, the front app before and after. `Merlin --focuswatch <dir> <seconds>` only
/// writes the front changes it sees (for a step run elsewhere). Nothing is sent; Merlin's own data and settings are
/// never read or written: the log and the dock live in <dir> and a temporary defaults suite.
enum FocusProbe {
    static let fixtureAddress = "probe@example.com"

    static func run(directory: URL) -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("accessibility trusted: \(AXIsProcessTrusted()) (false: the front is read from the system's frontmost app)")
        let suite = "merlin.focusprobe"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        d.set(Data("[]".utf8), forKey: DockAppStore.defaultsKey)
        let ws = FakeAgentWorkspace()
        let calculator = "com.apple.calculator"
        let wasRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: calculator).isEmpty
        let runner = ActionRunner(dock: DockAppStore(defaults: d, workspace: ws),
                                  installed: { [DockApp(bundleID: calculator, name: "Calculator")] },
                                  openApp: { ActionRunner.liveOpenApp($0) }, quitApp: { _ in false }, confirm: { _ in false },
                                  music: { _ in false }, currentTrack: { nil }, isStarred: { _ in false }, star: { _ in },
                                  timers: TimerStore(defaults: d, schedule: { _, _, _, _ in }, unschedule: { _ in }),
                                  routines: { [] }, songs: { [] })
        ActionRunner.wireLiveBehind(runner) // R20 B2: the agent route opens behind, as in the live runner
        let mail = MailBackend(read: { _, _ in AgentToolResult(text: "The probe reads no mail.", isError: true) },
                               compose: { draft, send in
                                   guard !send, draft.to == [fixtureAddress] else { return AgentToolResult(text: "The probe never sends.", isError: true) }
                                   return MailTools.liveCompose(draft, false)
                               },
                               confirmSend: { _, _ in false })
        let tools = AgentTools(runner: runner, confirmScript: { _, _ in false },
                               runScript: { _, _ in AgentToolResult(text: "The probe runs no script.", isError: true) },
                               trackTitle: { _ in nil }, mail: mail)
        var sys = SystemBackend.live
        sys.confirm = { _ in false }
        tools.system = sys
        tools.onHeldOpen = { open in print("held for the work window: \(open)") }
        tools.request = "focus probe: three steps, a draft to \(fixtureAddress)"
        let log = TaskFocusLog(url: directory.appendingPathComponent("task-focus.log"))
        tools.focusLog = log
        log.mark("start")

        func settle(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        var changes = 0
        func step(_ name: String, _ args: [String: Any]) {
            settle(0.5)
            let before = TaskFocusLog.liveFront() ?? "?"
            let r = tools.call(name, args)
            var seen: [String] = []
            let end = Date().addingTimeInterval(3)
            while Date() < end {
                settle(0.1)
                if let now = TaskFocusLog.liveFront(), now != (seen.last ?? before) { seen.append(now) }
            }
            let after = TaskFocusLog.liveFront() ?? "?"
            let changed = !seen.isEmpty || after != before
            if changed { changes += 1 }
            print("\(name)\tbefore=\(before)\tafter=\(after)\tfront changes=\(seen.count)\tresult=\(r.isError ? "error: " : "")\(AgentPool.firstLine(r.text))")
        }
        step("app_open", ["app": "Calculator"])
        step("mail_draft", ["to": fixtureAddress, "subject": "Merlin focus probe (fixture)", "body": "A fixture draft. Not sent.", "send": false])
        step("open_url", ["url": "https://example.com"])
        step("open_folder", ["folder": "downloads"])
        log.mark("end")
        let lines = ((try? String(contentsOf: log.url, encoding: .utf8)) ?? "").split(separator: "\n").count
        print("tools that changed the front: \(changes) of 4; focus log lines: \(lines)")
        if !wasRunning { NSRunningApplication.runningApplications(withBundleIdentifier: calculator).forEach { $0.terminate() } }
        exit(0)
    }

    /// Writes each front change for `seconds` (the time, the app before, the app after).
    static func watch(directory: URL, seconds: Double) -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        print("accessibility trusted: \(AXIsProcessTrusted())")
        let log = TaskFocusLog(url: directory.appendingPathComponent("task-focus-watch.log"))
        log.mark("start")
        print("front at start: \(TaskFocusLog.liveFront() ?? "?")")
        let end = Date().addingTimeInterval(seconds)
        var count = 0
        while Date() < end {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            if let line = log.mark("watch") { count += 1; print(line, terminator: "") }
        }
        print("front changes: \(count)")
        exit(0)
    }
}
