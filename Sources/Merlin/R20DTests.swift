import AppKit

/// Round 20, order R20-D: three small repairs after R20-C (a "show" clause that names another thing, the focus log's
/// base per run, the screen line for an `open` with any white space). Fakes only: no model, no send, no real store.
extension FeatureTests {
    @MainActor
    static func r20dChecks(_ check: (String, Bool) -> Void) {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        func source(_ name: String) -> String { (try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)) ?? "" }
        // Item 1: in an order of more than one clause, a "show", "go to" or "bring up" clause is an open only for a target.
        do {
            let gmail = FrontRule.names(host: "gmail.com"), google = FrontRule.names(host: "mail.google.com")
            let youtube = FrontRule.names(host: "www.youtube.com")
            let rows: [(String, [String], Bool)] = [
                ("open Gmail and show me my unread emails", gmail, false),
                ("open Gmail and show me my unread emails", google, false),
                ("open Safari and show me my passwords", ["Safari"], false),
                ("open Gmail and go to Sam's draft", gmail, false),
                ("open Gmail and go to Sam's draft", google, false),
                ("open Notes and show unread", ["Notes"], false),
                ("open Safari", ["Safari"], true),
                ("can you open Safari for me, please", ["Safari"], true),
                ("show me the notes folder", ["notes"], true),
                ("open Gmail and send a message to Sam", gmail, false),
                ("open Gmail and send a message to Sam", google, false),
                ("open Safari and go to youtube", ["Safari"], false),
                ("open Safari and go to youtube", youtube, true),
                ("open Safari and bring up my bank", ["Safari"], false),
                ("open the file then open Finder", ["Finder"], true),
                ("open Safari and go to youtube.com", ["Safari"], false),
                ("open Safari and show me my documents", ["Safari"], false),
                ("open Gmail and show me my pictures", gmail, false),
                ("open Safari and show me passwords.txt", ["Safari"], false),
                ("show my downloads folder, then show essay.pdf", ["downloads"], false), // not an open_folder call
            ]
            // open_folder only: another place of the same order counts (one open_folder call per place).
            let folderRows: [(String, [String], Bool)] = [
                ("show my downloads folder, then show essay.pdf", ["downloads"], true),
                ("show my downloads folder, then show essay.pdf", ["essay.pdf"], true),
                ("show my downloads folder, then show my passwords", ["downloads"], false),
                ("open Gmail and show me my unread emails", ["downloads"], false),
            ]
            let wrong = rows.filter { FrontRule.allows(words: $0.0, names: $0.1) != $0.2 }.map { "\($0.0) \($0.1)" }
                + folderRows.filter { FrontRule.allows(words: $0.0, names: $0.1, places: true) != $0.2 }.map { "folder: \($0.0) \($0.1)" }
            check("r20d 1: a show, go to or bring up clause is an open only for this call's target \(wrong)",
                  wrong.isEmpty && !FrontRule.allows(words: nil, names: ["Safari"]) && !FrontRule.allows(words: nil, names: gmail))
        }

        // Item 2: "start" sets the base and writes no line; each run has its own base on the one file.
        do {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("merlin-r20d-focus-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: tmp) }
            var app = "Safari"
            let file = TaskFocusLog(url: tmp.appendingPathComponent("task-focus.log"), front: { app })
            func lines() -> [String] {
                ((try? String(contentsOf: file.url, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
            }
            let one = file.run()
            one.mark("start")
            app = "Notes" // the owner's own change between the runs of one log
            let restart = one.mark("start")
            let quiet = one.mark("web_search") == nil
            // Two runs at once: run two starts after run one's tool changed the front; run one still writes its change.
            let a = file.run(), b = file.run()
            a.mark("start")
            app = "Mail"
            b.mark("start")
            let aLine = a.mark("app_open")
            let bLine = b.mark("web_search")
            check("r20d 2: a run's start writes no line; one run's start never hides another run's front change",
                  restart == nil && quiet && aLine?.contains("\tapp_open\tNotes\tMail") == true && bLine == nil
                  && lines().count == 1 && lines().first?.hasSuffix("\tapp_open\tNotes\tMail") == true
                  && file.run().url == file.url
                  && source("TaskFocus.swift").contains("return shared.run()"))
        }

        // Item 3: `open` as a whole word with any white space after it; a backslash line end goes on to the next line.
        check("r20d 3: \"open<tab>-a Mail\" and an open split by a backslash line end show the screen line; -g after a tab does not",
              AgentTools.usesScreen("do shell script \"open\t-a Mail\"")
              && AgentTools.usesScreen("do shell script \"open -g /a.txt; open\t\t-a Mail\"")
              && AgentTools.usesScreen("do shell script \"open \\\n -a Mail\"")
              && AgentTools.usesScreen("do shell script \"open -g /a.txt\nopen \\\n-a Mail\"")
              && !AgentTools.usesScreen("do shell script \"open\t-g /a.txt\"")
              && !AgentTools.usesScreen("do shell script \"open \\\n -g -a Mail\"")
              && !AgentTools.usesScreen("do shell script \"reopen /a.txt\""))
    }
}
