import AppKit
import Foundation

/// Rows about kept code that lived in the test files of removed features. Names unchanged.
extension FeatureTests {
    static func keptChecks(_ check: (String, Bool) -> Void) {
        // Chats saved by older versions still load, and keep the old review fields when saved again.
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("merlin-review-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: dir) }
        let library = Library(directory: dir)
        let marked = Date().addingTimeInterval(-600).timeIntervalSinceReferenceDate
        let oldJSON = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964AA","created":0,"updated":0,"title":"Bookmarked once","sector":"Math","app":"","quote":"","turns":[{"question":"Why?","answer":"Because."}],"reviewMarked":"#
            + "\(marked),\"reviewCleared\":\(marked)}"
        let old = try? JSONDecoder().decode(ChatRecord.self, from: Data(oldJSON.utf8))
        check("review: an old bookmarked chat still loads", old?.title == "Bookmarked once" && old?.reviewMarked != nil && old?.reviewCleared != nil)
        if let old { library.save(old, touch: false) }
        library.flush()
        let reread = Library(directory: dir).chat(old?.id ?? UUID())
        check("review: the old review fields survive a re-save (the file isn't stripped)", reread?.reviewMarked != nil && reread?.reviewCleared != nil)

        // Shortcuts by words.
        func chord(_ s: String) -> Chord? { Chord.parse(s) }
        check("shortcuts: words and symbols read as chords",
              chord("option+cmd+j") == Chord(keyCode: 38, command: true, option: true)
              && chord("⌘⇧H") == Chord(keyCode: 4, command: true, shift: true)
              && chord("Control + Shift + L") == Chord(keyCode: 37, shift: true, control: true)
              && chord("tab+\\") == Chord(keyCode: 42, holdTab: true))
        check("shortcuts: nonsense isn't a chord", chord("nonsense") == nil && chord("cmd+") == nil && chord("") == nil && chord("cmd+banana") == nil)

        // The done mark.
        let mark = BeingsShape().path(in: CGRect(x: 0, y: 0, width: 20, height: 20)).boundingRect
        check("done: the mark is the two beings, centred", mark.width > 12 && abs(mark.midX - 10) < 0.5 && abs(mark.midY - 10) < 0.5)

        // A stalled one-shot call: its process is ended before `end` returns; one that ignores SIGTERM gets SIGKILL.
        func ended(_ args: [String]) -> Bool {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c"] + args
            let exited = DispatchSemaphore(value: 0)
            guard (try? p.run()) != nil else { return false }
            DispatchQueue.global().async { p.waitUntilExit(); exited.signal() }
            ClaudeOneShot.end(p, exited: exited, grace: 0.3)
            return !p.isRunning
        }
        check("r18f5: a stalled call's process is ended (SIGTERM, then SIGKILL) before the timeout is reported",
              ended(["exec /bin/sleep 30"]) && ended(["trap '' TERM; exec /bin/sleep 30"]))
        let src = (try? String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("ClaudeOneShot.swift"), encoding: .utf8)) ?? ""
        let runSync = src.components(separatedBy: "static func runSync").dropFirst().first?.components(separatedBy: "static func launchArguments").first ?? ""
        check("r18f5: runSync ends the process, then reports .timedOut",
              runSync.contains("end(p, exited: done)\n            return .failure(.timedOut)"))
    }
}
