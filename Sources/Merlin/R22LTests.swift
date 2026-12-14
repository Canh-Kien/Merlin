import AppKit
import SwiftUI

/// Round 22, order R22-L: the task look (one task token for the strip, the window pill and the result card; a 48 pt
/// slot; the reason lines). Pure values and source text only: no window, no model, no real store.
extension FeatureTests {
    @MainActor
    static func r22lChecks(_ check: (String, Bool) -> Void) {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        func source(_ name: String) -> String { (try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)) ?? "" }
        let phases = TaskWorkView.tokenPhases
        let drawings = phases.map(TaskTokenDrawing.of)

        // 1. Seven phases, seven drawings; the shape alone (ring, core, mark) tells them apart, so greyscale still reads.
        check("r22l 1: the 7 phases have 7 distinct drawing ids",
              phases.count == 7 && Set(drawings.map(\.id)).count == 7)
        check("r22l 1b: the 7 drawings differ in shape alone (ring, core, mark), so the phases read without colour",
              Set(drawings.map { "\($0.ring)/\($0.core)/\($0.glyph)" }).count == 7)
        check("r22l 1c: only running and asking move; the five ends stand still",
              phases.filter { TaskTokenDrawing.of($0).moves } == [.running, .asking])
        check("r22l 1d: the asking token is the gap ring with the question mark in the ask colour",
              TaskTokenDrawing.of(.asking).ring == .gap && TaskTokenDrawing.of(.asking).glyph == .question
              && TaskTokenDrawing.of(.asking).role == .ask)

        // 2. The slot is 48, the token 40; the solid part under the pointer is the whole 48 slot.
        let S = AgentArcStyle.self
        check("r22l 2: the strip slot is 48 pt, the token 40 pt, the orb 36 pt",
              S.stripCircle == 48 && S.stripToken == 40 && S.orbSize == 36)
        let size3 = TaskStrip.frame(count: 3, visible: NSRect(x: 0, y: 0, width: 1440, height: 900)).size
        let hit3 = TaskStrip.solidRects(mode: .strip, count: 3, routines: false, pillWidth: 100, size: size3)
        check("r22l 2b: each strip hit rect is 48 x 48",
              hit3.count == 3 && hit3.allSatisfy { abs($0.width - 48) < 0.5 && abs($0.height - 48) < 0.5 })
        let mid = hit3.count == 3 ? hit3[1] : .zero
        check("r22l 2c: hover: a point in the slot but outside the 40 pt token (2 pt in from the slot edge) hits that task",
              TaskStrip.hitIndex(NSPoint(x: mid.minX + 2, y: mid.midY), rects: hit3) == 1
              && TaskStrip.hitIndex(NSPoint(x: mid.midX, y: mid.maxY - 2), rects: hit3) == 1)
        check("r22l 2d: hover: a point on the token's ring (3 pt inside the token edge) hits that task",
              TaskStrip.hitIndex(NSPoint(x: mid.midX + 20 - 3, y: mid.midY), rects: hit3) == 1)
        check("r22l 2e: hover: a point 5 pt outside the slot (in the gap) hits no task",
              TaskStrip.hitIndex(NSPoint(x: mid.minX - 5, y: mid.midY), rects: hit3) == nil
              && TaskStrip.hitIndex(NSPoint(x: mid.midX, y: mid.maxY + 5), rects: hit3) == nil)
        check("r22l 2f: click: the middle of each slot takes the click, in the tray's order",
              hit3.allSatisfy { TaskStrip.takesClick(NSPoint(x: $0.midX, y: $0.midY), rects: hit3) }
              && (0..<hit3.count).allSatisfy { TaskStrip.hitIndex(NSPoint(x: hit3[$0].midX, y: hit3[$0].midY), rects: hit3) == $0 })

        // 3. The label sits off the token by a gap that follows the size.
        check("r22l 3: the label offset is -52 at the 48 slot and 40 token (gap 8 pt, was 4; the design changed)",
              abs(TaskCircle.labelOffset() - -52) < 0.001)
        check("r22l 3b: the label offset follows the size (60 slot, 50 token gives -63)",
              abs(TaskCircle.labelOffset(slot: 60, token: 50) - -63) < 0.001)

        // 4. Pens and tracks by size; the running token keeps the arc model, plain, at the token pen.
        let G = TaskTokenGeometry.self
        check("r22l 4: the pen is 2.5 at 40, 2 at 28, 1.25 at 14; the track 1.5, 1.2, none",
              G.pen(40) == 2.5 && G.pen(28) == 2 && G.pen(14) == 1.25
              && G.track(40) == 1.5 && G.track(28) == 1.2 && G.track(14) == 0)
        let run = AgentArcModel.of(phase: .running, live: false, reduceMotion: false, small: true).token(pen: G.pen(40))
        check("r22l 4b: the running token is the arc model at the pen, with no glow (one orbit, no second ring)",
              run.lineWidth == 2.5 && run.glow == 0 && run.plain)

        // 5. Every state colour holds 3:1 on its plate, light and dark.
        let roles: [TaskTokenDrawing.Role] = [.neutral, .run, .ask, .done, .fault]
        for dark in [false, true] {
            let p = TaskTokenPalette(dark: dark)
            check("r22l 5 (\(dark ? "dark" : "light")): every role colour has a contrast of 3:1 or more on the plate",
                  roles.allSatisfy { TaskTokenPalette.contrast(p.role($0), p.plate) >= 3 })
            check("r22l 5b (\(dark ? "dark" : "light")): every role colour also holds 3:1 on the card and pill backdrop",
                  roles.allSatisfy { TaskTokenPalette.contrast(p.role($0), p.backdrop) >= 3 })
        }

        // 5c. "Merlin asks" text: the ask role colour, moved until it holds 4.5:1 on the card (R22-L2).
        for dark in [false, true] {
            let p = TaskTokenPalette(dark: dark)
            check("r22l 5c (\(dark ? "dark" : "light")): the Merlin asks label holds 4.5:1 on the card backdrop and the plate",
                  TaskTokenPalette.contrast(p.text(.ask), p.backdrop) >= 4.5 && TaskTokenPalette.contrast(p.text(.ask), p.plate) >= 4.5)
        }

        // 6. The reason lines, in words.
        let now = Date()
        var done = TaskWorkView.fixtureJob(.done, now: now)
        check("r22l 6: a done task of 134 s says \"Done in 2 min 14 s\"",
              TaskWorkView.reason(done, phase: .done) == "Done in 2 min 14 s")
        done.started = now.addingTimeInterval(-42)
        check("r22l 6b: a done task of 42 s says \"Done in 42 s\"",
              TaskWorkView.reason(done, phase: .done) == "Done in 42 s")
        let timed = TaskWorkView.fixtureJob(.stopped, now: now)
        check("r22l 6c: a stop at the time limit says \"Stopped at the 10-minute limit\"",
              TaskWorkView.reason(timed, phase: .stopped) == "Stopped at the 10-minute limit")
        var byYou = timed
        byYou.result = "Stopped: you stopped it."
        check("r22l 6d: a stop by the owner says \"Stopped by you\"",
              TaskWorkView.reason(byYou, phase: .stopped) == "Stopped by you")
        var budget = timed
        budget.result = "Stopped: it used its whole token budget."
        check("r22l 6e: a stop at a token limit never says \"by you\"",
              !TaskWorkView.reason(budget, phase: .stopped).contains("by you")
              && !TaskWorkView.reason(budget, phase: .stopped).isEmpty)
        check("r22l 6f: a declined task says \"Declined by you\"",
              TaskWorkView.reason(TaskWorkView.fixtureJob(.declined, now: now), phase: .declined) == "Declined by you")
        var fault = TaskWorkView.fixtureJob(.failed, now: now)
        check("r22l 6g: a fault says \"Fault: \" and the error text",
              TaskWorkView.reason(fault, phase: .failed) == "Fault: The web search returned no results (timeout after 30 s)")
        fault.result = "Error: the page did not load"
        check("r22l 6h: a fault drops an \"Error: \" prefix before it adds \"Fault: \"",
              TaskWorkView.reason(fault, phase: .failed) == "Fault: the page did not load")

        // 6i. The result card body (R22-L2).
        var stopBody = TaskWorkView.fixtureJob(.stopped, now: now)
        stopBody.result = "Stopped: it took over 10 min. Found 3 of 5 sources so far."
        check("r22l 6i: a stop's card body cuts off the leading \"Stopped: <reason>. \" and keeps the partial result",
              TaskWorkView.body(phase: .stopped, line: stopBody.result ?? "") == "Found 3 of 5 sources so far."
              && TaskWorkView.body(phase: .stopped, line: "Stopped: you stopped it.") == nil)
        let longError = "Error: the page did not load\nstatus 503 after 3 tries\nhost slow.example"
        check("r22l 6j: a fault's card body shows the full error when it is longer than the reason line, and none when it is not",
              TaskWorkView.body(phase: .failed, line: longError) == "the page did not load\nstatus 503 after 3 tries\nhost slow.example"
              && TaskWorkView.body(phase: .failed, line: "Error: the page did not load") == nil)

        // 7. The pill words.
        check("r22l 7: the pill words are Queued, Running, Needs your answer, Done, Fault, Declined, Stopped",
              phases.map(TaskWorkView.pillLabel) == ["Queued", "Running", "Needs your answer", "Done", "Fault", "Declined", "Stopped"])

        // 8. One token everywhere: the old stock symbols, seal and dot are gone.
        let strip = source("TaskStrip.swift"), window = source("TaskWorkWindow.swift"), token = source("TaskToken.swift")
        let stock = ["TaskDoneSeal", "TaskNeedsDot", "symbol(", "\"questionmark\"", "exclamationmark", "checkmark.seal", "stop.fill", "minus.circle"]
        check("r22l 8: the strip and the window have no TaskDoneSeal, TaskNeedsDot or stock state symbol",
              !strip.isEmpty && !window.isEmpty && ![strip, window].contains { file in stock.contains { file.contains($0) } })
        check("r22l 8b: the strip circle, the window pill and the result card all draw TaskToken",
              strip.contains("TaskToken(") && window.contains("TaskStatePill(phase:") && window.contains("TaskToken(phase:")
              && token.contains("struct TaskStatePill") && token.contains("static let token: CGFloat = 14")
              && token.contains("TaskToken(phase: phase, size: Self.token"))
        check("r22l 8c: the card has no side stripe and no matched geometry",
              !window.contains("matchedGeometryEffect") && !token.contains("matchedGeometryEffect"))
        check("r22l 8d: motion: Motion.still shows the end state at once; Reduce Motion is a 0.15 s cross-fade",
              token.contains("Motion.still") && token.contains("reduceMotion") && token.contains("easeOut(duration: 0.15)")
              && token.contains(".transition(.opacity)"))
    }
}
