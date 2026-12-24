import AppKit
import SwiftUI

extension FeatureTests {
    /// Logo A against its drawing, and where it stands beside highlighted words. No window is put on screen.
    static func logoChecks(_ check: (String, Bool) -> Void) {
        logoShapeChecks(check)
        spotChecks(check)
        MainActor.assumeIsolated { ownTextChecks(check) }
    }

    // MARK: - The logo

    /// The drawing itself, so that a change of the code's numbers shows.
    private static let drawing = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" width="512" height="512"><rect width="100" height="100" rx="22.5" fill="#1A1917"/><path fill="#FFD93B" d="M14 14H47.5V30.9A33.5 33.5 0 0 1 14 64.4V14Z"/><path fill="#F7F5EE" d="M14 14H47.5V30.9A33.5 33.5 0 0 1 14 64.4V14Z" transform="rotate(180 50 50)"/><circle cx="32.76" cy="29.41" r="8.6" fill="#F7F5EE"/><circle cx="72.6" cy="59.72" r="8.6" fill="#FFD93B"/></svg>
    """

    /// How far the app's logo is from another picture of it, both 512 px: how many pixels differ by more than 24 of 255 in any
    /// channel, the largest difference and the mean one.
    static func logoDifference(from other: NSImage) -> (far: Int, most: Int, mean: Double)? {
        let side = 512
        guard let ours = LogoA.tileRep(pixels: side), let theirs = NSBitmapImageRep.rgba(pixelsWide: side, pixelsHigh: side),
              let ctx = NSGraphicsContext(bitmapImageRep: theirs) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        other.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        ctx.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        guard let a = ours.bitmapData, let b = theirs.bitmapData else { return nil }
        var far = 0, most = 0, sum = 0
        for y in 0..<side {
            for x in 0..<side {
                let i = y * ours.bytesPerRow + x * 4, j = y * theirs.bytesPerRow + x * 4
                let d = (0..<4).map { abs(Int(a[i + $0]) - Int(b[j + $0])) }
                let m = d.max() ?? 0
                sum += d.reduce(0, +)
                most = max(most, m)
                if m > 24 { far += 1 }
            }
        }
        return (far, most, Double(sum) / Double(side * side * 4))
    }

    private static func logoShapeChecks(_ check: (String, Bool) -> Void) {
        let d = NSImage(data: Data(drawing.utf8)).flatMap(logoDifference)
        if let d { print("     logo A against its drawing at 512 px: \(d.far) pixels far off, largest \(d.most), mean \(d.mean)") }
        check("logo: the same as its drawing, pixel by pixel", d.map { $0.far <= 200 && $0.mean < 0.1 } == true)

        let both = LogoA.body(right: false).boundingBox.union(LogoA.body(right: true).boundingBox)
        check("logo: the same margin on all four sides", abs(both.minX - 14) < 0.01 && abs(both.minY - 14) < 0.01 && abs(both.maxX - 86) < 0.01 && abs(both.maxY - 86) < 0.01)

        let menu = LogoA.menuBarImage()
        check("logo: the menu bar's is a template that fits", menu.isTemplate && menu.size == NSSize(width: 20, height: 18))
        // Between the two halves there is a column with nothing in it, at the size of a plain screen too.
        for scale in [1, 2] {
            guard let rep = NSBitmapImageRep.rgba(pixelsWide: 20 * scale, pixelsHigh: 18 * scale), let ctx = NSGraphicsContext(bitmapImageRep: rep) else { continue }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ctx
            menu.draw(in: NSRect(x: 0, y: 0, width: 20 * scale, height: 18 * scale))
            ctx.flushGraphics()
            NSGraphicsContext.restoreGraphicsState()
            func ink(_ x: Int, _ y: Int) -> CGFloat { rep.colorAt(x: x, y: y)?.alphaComponent ?? 1 }
            let widest = (0..<(18 * scale)).map { y in (9 * scale..<11 * scale).map { ink($0, y) }.min() ?? 1 }.max() ?? 1
            check("logo: two halves in the menu bar at \(scale)x (ink in the gap: \(widest))", widest < 0.55)
            check("logo: eyes are holes in the menu bar at \(scale)x", ink(Int(6.2 * Double(scale)), Int(4.4 * Double(scale))) < 0.3)
        }
    }

    // MARK: - Where it stands

    private static func spotChecks(_ check: (String, Bool) -> Void) {
        let screen = NSRect(x: 0, y: 0, width: 1000, height: 800), size = AskBox.logoSize
        /// The two outer letters of words on lines 24 apart, 18 tall.
        func boxes(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, left: CGFloat = 100, right: CGFloat = 900) -> HighlightBoxes {
            let a = NSRect(x: x0, y: y0, width: 8, height: 18), b = NSRect(x: x1 - 8, y: y1, width: 8, height: 18)
            let whole = y0 == y1 ? a.union(b) : NSRect(x: left, y: min(y0, y1), width: right - left, height: abs(y0 - y1) + 18)
            return HighlightBoxes(first: a, last: b, whole: whole)
        }
        func spot(_ b: HighlightBoxes?, _ s: (CGFloat, CGFloat), _ e: (CGFloat, CGFloat), in v: NSRect? = nil) -> (at: NSRect, rule: HighlightSpot) {
            let s = NSPoint(x: s.0, y: s.1), e = NSPoint(x: e.0, y: e.1), v = v ?? screen
            return (NSRect(origin: HighlightSpot.place(b, from: s, to: e, size: size, in: v), size: size), HighlightSpot(b, from: s, to: e, in: v))
        }
        func fine(_ r: (at: NSRect, rule: HighlightSpot), in v: NSRect? = nil) -> Bool { (v ?? screen).contains(r.at) && !r.rule.covers(r.at) }

        // One line: words from 300 to 500 on a line from 400 to 418.
        let one = boxes(300, 400, 500, 400)
        let ahead = spot(one, (302, 408), (497, 411)), back = spot(one, (498, 408), (303, 405))
        check("spot: one line, right after the last word, centred on the line", ahead.at.minX == 507 && ahead.at.midY == 409 && fine(ahead))
        check("spot: backwards, just before the first word", back.at.maxX == 293 && back.at.midY == 409 && fine(back) && back.rule.backwards)
        check("spot: a double-click counts as forwards, wherever in the word it was", spot(one, (310, 409), (310, 409)).at == ahead.at)

        // Several lines: from (300, 448) to 420 on the line at 400.
        let more = boxes(300, 448, 420, 400)
        let down = spot(more, (302, 455), (418, 408)), up = spot(more, (418, 408), (302, 455))
        check("spot: several lines, right after the last word", down.at.minX == 427 && abs(down.at.midY - 409) <= 3 && fine(down))
        check("spot: several lines backwards, just before the first word", up.at.maxX == 293 && abs(up.at.midY - 457) <= 3 && fine(up) && up.rule.backwards)
        check("spot: two lines, the end further left than the start", { let r = spot(boxes(600, 424, 200, 400), (602, 430), (198, 409)); return r.at.minX == 207 && !r.rule.backwards && fine(r) }())
        let tight = HighlightBoxes(first: NSRect(x: 300, y: 428, width: 7, height: 14), last: NSRect(x: 413, y: 400, width: 7, height: 14), whole: NSRect(x: 100, y: 400, width: 500, height: 42))
        let packed = spot(tight, (300, 435), (420, 407))
        check("spot: tight lines, lower down instead of over the line above", packed.at.minX == 427 && packed.at.maxY == 414 && fine(packed))

        // Edges.
        let edge = spot(boxes(700, 400, 990, 400), (702, 408), (988, 408))
        check("spot: no room on the right, just below the line", edge.at.maxY < 400 && edge.at.maxX <= 996 && fine(edge))
        let corner = spot(boxes(700, 6, 990, 6), (702, 14), (988, 14))
        check("spot: no room on the right or below, before the first word", corner.at.maxX == 693 && fine(corner))
        let start = spot(boxes(10, 400, 300, 400), (298, 408), (12, 408))
        check("spot: backwards with no room on the left", start.at.maxY < 400 && fine(start))
        let startMore = spot(boxes(10, 448, 420, 400, left: 10), (418, 408), (12, 455))
        check("spot: several lines backwards with no room on the left, after the last word", startMore.at.minX == 427 && fine(startMore))
        let full = spot(boxes(4, 6, 996, 6), (5, 14), (990, 14))
        check("spot: a full line at the bottom, above it", full.at.minY >= 24 && fine(full))

        // A second screen to the left of the first one and below it.
        let second = NSRect(x: -1440, y: -300, width: 1440, height: 875)
        let far = spot(boxes(-900, -200, -700, -200), (-898, -190), (-703, -190), in: second)
        check("spot: a second screen with negative places", far.at.minX == -693 && far.at.midY == -191 && fine(far, in: second))
        let farEdge = spot(boxes(-300, -200, -8, -200), (-298, -190), (-10, -190), in: second)
        check("spot: …stays on that screen at its right edge", fine(farEdge, in: second) && farEdge.at.maxY < -200)
        check("spot: Accessibility's places, counted down from the first screen, become Cocoa's",
              HighlightBoxes.flipped(CGRect(x: -900, y: 982, width: 8, height: 18), top: 800) == NSRect(x: -900, y: -200, width: 8, height: 18))

        // Huge: the start is far above the screen, or both ends are off it.
        let scrolled = spot(boxes(100, 9000, 420, 60), (102, 700), (418, 66))
        check("spot: a huge selection whose start has scrolled away", scrolled.at.minX == 427 && !scrolled.rule.backwards && fine(scrolled))
        let huge = spot(boxes(100, 9000, 420, -5000), (102, 700), (500, 66))
        check("spot: a huge selection with both ends off the screen, beside it at the mouse", huge.at.minX == 907 && huge.at.midY == 66 && fine(huge))
        let filled = spot(boxes(0, 9000, 1000, -5000, left: 0, right: 1000), (102, 700), (500, 66))
        check("spot: a selection that fills the screen, at the mouse", screen.contains(filled.at) && filled.at.minX == 507)

        // What apps leave out.
        let mouse = spot(nil, (300, 409), (500, 409))
        check("spot: nothing known, at the end of the drag", mouse.at.minX == 507 && mouse.at.midY == 409 && fine(mouse))
        check("spot: nothing known, backwards", spot(nil, (500, 409), (300, 412)).at.maxX == 293)
        check("spot: nothing known, several lines", { let r = spot(nil, (600, 460), (300, 409)); return r.at.minX == 307 && r.at.maxY <= 418 && screen.contains(r.at) }())
        let tapped = spot(nil, (300, 409), (300, 409))
        check("spot: a double-click with nothing known, below the line", tapped.at.maxY < 400 && fine(tapped))
        let empty = HighlightBoxes(first: .zero, last: NSRect(x: 500, y: 400, width: 0, height: 0), whole: .zero)
        check("spot: empty boxes are the same as none", spot(empty, (300, 409), (500, 409)).at == mouse.at)
        check("spot: a box that is no number is the same as none",
              spot(HighlightBoxes(whole: NSRect(x: CGFloat.nan, y: 0, width: .infinity, height: 9)), (300, 409), (500, 409)).at == mouse.at)
        check("spot: boxes on no screen of yours are the same as none", spot(boxes(9000, 9000, 9100, 9000), (300, 409), (500, 409)).at == mouse.at)
        let row = NSRect(x: 300, y: 400, width: 200, height: 18), block = NSRect(x: 100, y: 400, width: 600, height: 120)
        check("spot: one box of one line, after it", spot(HighlightBoxes(whole: row), (302, 409), (480, 409)).at == ahead.at
              && spot(HighlightBoxes(first: row, last: row, whole: row), (302, 409), (480, 409)).at == ahead.at)
        let blockEnd = spot(HighlightBoxes(whole: block), (110, 510), (400, 408))
        check("spot: one box of several lines, where the drag ended on its last line", blockEnd.at.minX == 407 && fine(blockEnd))
        let blockTap = spot(HighlightBoxes(whole: block), (300, 470), (300, 470))
        check("spot: one box of several lines and three clicks, beside its last line", blockTap.at.minX == 707 && abs(blockTap.at.midY - 409) < 4 && fine(blockTap))

        // Everything at once: thousands of made-up highlights, checked against the real lines, not against the rule's guess.
        var bad = 0, seed: UInt64 = 7
        func random(_ range: ClosedRange<CGFloat>) -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return range.lowerBound + CGFloat(seed >> 40) / CGFloat(1 << 24) * (range.upperBound - range.lowerBound)
        }
        for i in 0..<6000 {
            let v = i % 2 == 0 ? screen : second
            let tall = random(12...30), pitch = tall * random(1...1.8), lines = Int(random(1...9))
            let left = v.minX + random(0...400), right = v.maxX - random(0...400), bottom = v.minY + random(0...(v.height - tall - CGFloat(lines) * pitch))
            var x0 = random(left...(right - 60)), x1 = random((left + 10)...right)
            if lines == 1 { (x0, x1) = (min(x0, x1), max(x0, x1) + 10) }
            let top = bottom + CGFloat(lines - 1) * pitch
            let a = NSRect(x: x0, y: top, width: 6, height: tall), b = NSRect(x: x1 - 6, y: bottom, width: 6, height: tall)
            let rows = (0..<lines).map { n -> NSRect in
                let l = n == lines - 1 ? x0 : left, r = n == 0 ? x1 : right
                return NSRect(x: l, y: bottom + CGFloat(n) * pitch, width: max(1, r - l), height: tall)
            }
            let whole = rows.dropFirst().reduce(rows[0]) { $0.union($1) }
            let from = NSPoint(x: a.minX, y: a.midY), to = NSPoint(x: b.maxX, y: b.midY), turned = i % 3 == 0
            let at = NSRect(origin: HighlightSpot.place(HighlightBoxes(first: a, last: b, whole: whole), from: turned ? to : from, to: turned ? from : to, size: size, in: v), size: size)
            if !v.contains(at) || rows.contains(where: { $0.insetBy(dx: 0.1, dy: 0.1).intersects(at) }) { bad += 1 }
        }
        check("spot: 6000 made-up highlights, always on the screen and never over the words (\(bad) wrong)", bad == 0)

        // The question box that opens from it.
        func opened(_ r: (at: NSRect, rule: HighlightSpot)) -> NSRect? { r.rule.box(AskBox.size, over: r.at).map { NSRect(origin: $0, size: AskBox.size) } }
        check("spot: a click opens the box from the logo on, to the right", opened(ahead)?.minX == ahead.at.minX && opened(ahead)?.midY == 409)
        let further = spot(boxes(500, 400, 700, 400), (698, 408), (503, 405))
        check("spot: …and to the left when it stands on the left", opened(further)?.maxX == further.at.maxX)
        // Where the logo usually is: under the pointer.
        let under = HighlightSpot(one, from: NSPoint(x: 302, y: 408), to: NSPoint(x: 470, y: 409), in: screen)
        let tile = NSRect(origin: AskBox.logoOrigin(at: NSPoint(x: 470, y: 409), under, in: screen), size: size)
        let opens = under.box(AskBox.size, over: tile).map { NSRect(origin: $0, size: AskBox.size) }
        check("spot: …from under the pointer, just under the words", opens.map { !under.covers($0) && $0.minX == tile.minX && $0.intersects(tile) && $0.maxY <= 400 && $0.maxY > 390 } == true)
        check("spot: …never over the words or off the screen", [ahead, back, down, up, packed, edge, start, startMore, mouse].allSatisfy { r in
            opened(r).map { screen.contains($0) && !r.rule.covers($0) } ?? true
        })

        // Which characters are the outer ones.
        let ends = HighlightBoxes.ends(of: " \n Hi there 👍🏽 \n", length: (" \n Hi there 👍🏽 \n" as NSString).length)
        check("spot: spaces and line ends around the words don't count", ends.first == NSRange(location: 3, length: 1) && ends.last == NSRange(location: 12, length: 4))
        let other = HighlightBoxes.ends(of: "abc", length: 9)
        check("spot: an app that counts in another way gets its own two ends", other.first.location == 0 && other.last.location == 8)
    }

    /// A page of text in a window that is never shown, with `words` highlighted.
    @MainActor private static func page(_ words: String) -> (window: NSWindow, text: NSTextView) {
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 420, height: 170), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 170))
        text.textContainerInset = NSSize(width: 40, height: 40)
        text.isEditable = false
        text.font = .systemFont(ofSize: 14)
        text.string = "A closure is a function with a memory. It captures the variables around it by reference, so a later change is visible inside it. That is why a loop variable often surprises people."
        window.contentView = text
        window.makeFirstResponder(text)
        text.setSelectedRange((text.string as NSString).range(of: words))
        return (window, text)
    }

    @MainActor private static func ownTextChecks(_ check: (String, Bool) -> Void) {
        let (window, text) = page("captures the variables around it by reference, so a later change")
        let b = HighlightBoxes(in: window)
        check("spot: in our own chats the text itself tells where the words are",
              b?.first.map { window.frame.contains($0) && $0.height > 10 && $0.width < 20 } == true && b.map { $0.first!.midY > $0.last!.midY } == true)
        text.setSelectedRange(NSRange(location: 0, length: 0))
        check("spot: …and nothing highlighted means no boxes", HighlightBoxes(in: window) == nil)
    }

    /// Real text with the logo where the rule puts it, for `--uishots`: forwards, backwards, several lines both ways, and a
    /// window whose edge is the edge of the screen.
    @MainActor static func highlightPictures() -> [(name: String, image: NSImage)] {
        let several = "captures the variables around it by reference, so a later change"
        let cases: [(String, String, back: Bool, right: CGFloat)] = [
            ("one line", "captures", false, 0), ("one line, backwards", "captures", true, 0), ("several lines", several, false, 0),
            ("several lines, backwards", several, true, 0), ("no room on the right", "by", false, -1),
        ]
        return cases.compactMap { name, words, back, right in
            let (window, text) = page(words)
            guard let boxes = HighlightBoxes(in: window), let a = boxes.first, let b = boxes.last,
                  let rep = text.bitmapImageRepForCachingDisplay(in: text.bounds) else { return nil }
            var screen = window.frame
            if right < 0 { screen.size.width = b.maxX + 12 - screen.minX } // the screen ends just after the word
            let from = NSPoint(x: a.minX, y: a.midY), to = NSPoint(x: b.maxX, y: b.midY)
            let end = back ? from : to
            let at = AskBox.logoOrigin(at: end, HighlightSpot(boxes, from: back ? to : from, to: end, in: screen), in: screen)
            text.cacheDisplay(in: text.bounds, to: rep)
            let image = NSImage(size: text.bounds.size, flipped: false) { all in
                rep.draw(in: all)
                guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
                NSColor.black.withAlphaComponent(0.6).setFill()
                if right < 0 { NSRect(x: screen.width, y: 0, width: all.width - screen.width, height: all.height).fill() }
                LogoA.drawTile(in: ctx, rect: NSRect(origin: NSPoint(x: at.x - window.frame.minX, y: at.y - window.frame.minY), size: AskBox.logoSize).insetBy(dx: AskBox.logoInset, dy: AskBox.logoInset), yUp: true)
                return true
            }
            return (name, image)
        }
    }
}
