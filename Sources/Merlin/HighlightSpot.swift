import AppKit
import ApplicationServices

/// Where highlighted words stand on the screen (Cocoa points, y up). Apps tell all of it, some of it or nothing.
struct HighlightBoxes: Equatable {
    /// The first and the last character.
    var first: NSRect?, last: NSRect?
    /// Everything together.
    var whole: NSRect?
}

/// Where the small logo goes: right after the last highlighted word, or just before the first one when the drag went
/// backwards. Never over highlighted words, always on the screen. Pure: `place` is the whole rule.
struct HighlightSpot {
    static let gap: CGFloat = 7, margin: CGFloat = 4
    /// How tall a line is taken to be when the app doesn't say.
    static let usualLine: CGFloat = 18

    static func place(_ boxes: HighlightBoxes?, from start: NSPoint, to end: NSPoint, size: NSSize, in visible: NSRect) -> NSPoint {
        HighlightSpot(boxes, from: start, to: end, in: visible).logo(size)
    }

    /// The first and the last highlighted line: `x` is the outer edge of the first or the last word.
    private struct Line { var x, bottom, top: CGFloat; var mid: CGFloat { (bottom + top) / 2 } }
    private let first: Line, last: Line
    /// How far the lines between them reach. Unknown: all the way.
    private let left: CGFloat, right: CGFloat
    private let oneLine: Bool
    /// The app told where both outer letters are, so the lines are real ones and not guessed from the mouse.
    private let exact: Bool
    let backwards: Bool
    private let start: NSPoint, end: NSPoint, visible: NSRect

    init(_ boxes: HighlightBoxes?, from start: NSPoint, to end: NSPoint, in visible: NSRect) {
        (self.start, self.end, self.visible) = (start, end, visible)
        func real(_ r: NSRect?) -> NSRect? {
            guard let r, [r.minX, r.minY, r.width, r.height].allSatisfy(\.isFinite), r.width > 0, r.height > 0 else { return nil }
            return r
        }
        var a = real(boxes?.first), b = real(boxes?.last), whole = real(boxes?.whole)
        // One box for every question: the app only knows the whole (or it is one letter, and then this is right too).
        if a != nil, a == b { whole = whole ?? a; (a, b) = (nil, nil) }
        // Nothing of it on the screen you were dragging on: the app counts in some other way.
        if ![a, b, whole].contains(where: { $0?.intersects(visible) == true }) { (a, b, whole) = (nil, nil, nil) }

        let half = Self.usualLine / 2, dragged = start != end
        // The way the drag went, from the mouse alone: up or down, and on one line left or right.
        let sameRow = abs(start.y - end.y) <= half + 2
        let mouseBack = dragged && (sameRow ? end.x < start.x : end.y > start.y)

        exact = a != nil && b != nil
        if let a, let b {
            oneLine = abs(a.midY - b.midY) < max(a.height, b.height) / 2
            if oneLine {
                let bottom = min(a.minY, b.minY), top = max(a.maxY, b.maxY)
                first = Line(x: min(a.minX, b.minX), bottom: bottom, top: top)
                last = Line(x: max(a.maxX, b.maxX), bottom: bottom, top: top)
            } else {
                first = Line(x: a.minX, bottom: a.minY, top: a.maxY)
                last = Line(x: b.maxX, bottom: b.minY, top: b.maxY)
            }
            left = whole.map { min($0.minX, a.minX, b.minX) } ?? -.infinity
            right = whole.map { max($0.maxX, a.maxX, b.maxX) } ?? .infinity
            // Did the mouse go from the first word to the last one, or the other way? The shorter story is the true one.
            func far(_ p: NSPoint, _ l: Line) -> CGFloat { hypot(p.x - l.x, p.y - l.mid) }
            backwards = dragged && far(start, last) + far(end, first) < far(start, first) + far(end, last)
        } else if let whole {
            (left, right, backwards) = (whole.minX, whole.maxX, mouseBack)
            let single = whole.height < Self.usualLine * 2
            oneLine = single
            let line = single ? whole.height : Self.usualLine
            // Of several lines only the box is known. Where the mouse stopped tells the rest, if that is on the outer line.
            func stopped(_ rows: ClosedRange<CGFloat>, _ edge: CGFloat) -> CGFloat {
                !single && dragged && rows.contains(end.y) && (whole.minX...whole.maxX).contains(end.x) ? end.x : edge
            }
            let low = whole.minY...(whole.minY + line), high = (whole.maxY - line)...whole.maxY
            first = Line(x: mouseBack ? stopped(high, whole.minX) : whole.minX, bottom: high.lowerBound, top: high.upperBound)
            last = Line(x: mouseBack ? whole.maxX : stopped(low, whole.maxX), bottom: low.lowerBound, top: low.upperBound)
        } else {
            (left, right, backwards) = (-.infinity, .infinity, mouseBack)
            oneLine = sameRow
            let (from, to) = mouseBack ? (end, start) : (start, end)
            let (y1, y2) = sameRow ? (end.y, end.y) : (from.y, to.y)
            // A double-click says nothing about where the word ends.
            first = Line(x: dragged ? from.x : -.infinity, bottom: y1 - half, top: y1 + half)
            last = Line(x: dragged ? to.x : .infinity, bottom: y2 - half, top: y2 + half)
        }
    }

    /// The nearest that two lines can be. Lines are evenly spaced, so this is never more than their real distance.
    private var pitch: CGFloat {
        let height = max(1, last.top - last.bottom)
        guard exact else { return height }
        let distance = first.mid - last.mid
        return max(height, distance / max(1, (distance / height).rounded(.down)))
    }
    private var between: Bool { !oneLine && first.mid - last.mid >= pitch * 1.5 }

    /// Is any of `r` on highlighted words?
    func covers(_ r: NSRect) -> Bool {
        func hits(_ x0: CGFloat, _ x1: CGFloat, _ bottom: CGFloat, _ top: CGFloat) -> Bool {
            r.minX < x1 - 0.01 && r.maxX > x0 + 0.01 && r.minY < top - 0.01 && r.maxY > bottom + 0.01
        }
        if oneLine { return hits(first.x, last.x, last.bottom, last.top) }
        return hits(first.x, right, first.bottom, first.top) || hits(left, last.x, last.bottom, last.top)
            || (between && hits(left, right, last.bottom + pitch, first.top - pitch))
    }

    private var area: NSRect { visible.insetBy(dx: Self.margin, dy: Self.margin) }

    private func clamped(_ r: NSRect) -> NSRect {
        NSRect(x: max(area.minX, min(r.minX, area.maxX - r.width)), y: max(area.minY, min(r.minY, area.maxY - r.height)), width: r.width, height: r.height)
    }

    func logo(_ size: NSSize) -> NSPoint {
        func good(_ r: NSRect) -> NSRect? { area.contains(r) && !covers(r) ? r : nil }
        func seen(_ line: Line) -> Bool { line.mid > visible.minY && line.mid < visible.maxY }

        /// Beside a line, centred on it. Where a highlighted line above or below is in the way, just clear of that one.
        func beside(_ line: Line, x: CGFloat, clearOf limit: CGFloat, above: Bool) -> NSRect? {
            guard x.isFinite, seen(line) else { return nil }
            let r = NSRect(x: x, y: line.mid - size.height / 2, width: size.width, height: size.height)
            func upright(_ r: NSRect) -> NSRect { NSRect(origin: NSPoint(x: r.minX, y: clamped(r).minY), size: size) }
            return good(upright(r)) ?? good(upright(r.offsetBy(dx: 0, dy: above ? min(0, limit - r.maxY) : max(0, limit - r.minY))))
        }
        func after() -> NSRect? {
            beside(last, x: last.x + Self.gap, clearOf: between ? last.bottom + pitch : first.bottom, above: true)
        }
        func before() -> NSRect? {
            beside(first, x: first.x - Self.gap - size.width, clearOf: between ? first.top - pitch : last.top, above: false)
        }
        func off(_ line: Line, y: CGFloat) -> NSRect? {
            guard seen(line) else { return nil }
            let r = NSRect(x: (line.x.isFinite ? line.x : end.x) - size.width / 2, y: y, width: size.width, height: size.height)
            return good(NSRect(origin: NSPoint(x: clamped(r).minX, y: y), size: size))
        }
        func below() -> NSRect? { off(oneLine && backwards ? first : last, y: last.bottom - Self.margin - size.height) }
        func above() -> NSRect? { off(oneLine && !backwards ? last : first, y: first.top + Self.margin) }

        // Under the line is nearer to the mouse than the far end of it. But under the first of several lines are more
        // highlighted words, so a backwards drag tries the last word before that.
        let tries = !backwards ? [after, below, before, above] : oneLine ? [before, below, after, above] : [before, after, below, above]
        for spot in tries { if let r = spot() { return r.origin } }

        // The end of the words is off the screen, or they fill it: beside them at the mouse, or else at the mouse.
        let y = end.y - size.height / 2
        for x in [right + Self.gap, left - Self.gap - size.width] where x.isFinite {
            if let r = good(clamped(NSRect(x: x, y: y, width: size.width, height: size.height))) { return r.origin }
        }
        let x = backwards ? end.x - Self.gap - size.width : end.x + Self.gap
        return clamped(NSRect(x: x, y: y, width: size.width, height: size.height)).origin
    }

    /// Where the question box opens when the logo at `logo` is clicked: over the logo, away from the words. Nil: there is no
    /// room for that.
    func box(_ size: NSSize, over logo: NSRect) -> NSPoint? {
        let toRight = logo.minX, toLeft = logo.maxX - size.width
        var heights = [logo.midY - size.height / 2, logo.maxY - size.height, logo.minY]
        // The logo is under the words, and the box is taller: just under them too.
        if logo.midY < last.bottom { heights.append(last.bottom - Self.margin - size.height) }
        for x in backwards ? [toLeft, toRight] : [toRight, toLeft] {
            for y in heights {
                let r = NSRect(x: x, y: y, width: size.width, height: size.height)
                if area.contains(r), !covers(r) { return r.origin }
            }
        }
        for y in heights {
            let r = clamped(NSRect(x: toRight, y: y, width: size.width, height: size.height))
            if !covers(r) { return r.origin }
        }
        return nil
    }
}

// MARK: - Asking for the boxes

extension HighlightBoxes {
    /// The highlighted words of a text in one of our own windows.
    init?(in window: NSWindow) {
        guard let text = window.firstResponder as? NSTextView else { return nil }
        let range = text.selectedRange(), all = text.string as NSString
        let marks = CharacterSet.whitespacesAndNewlines.inverted
        let a = all.rangeOfCharacter(from: marks, options: [], range: range)
        let b = all.rangeOfCharacter(from: marks, options: .backwards, range: range)
        guard a.location != NSNotFound, b.location != NSNotFound else { return nil }
        let first = text.firstRect(forCharacterRange: a, actualRange: nil), last = text.firstRect(forCharacterRange: b, actualRange: nil)
        let page = window.convertToScreen(text.convert(text.bounds, to: nil))
        self.init(first: first, last: last,
                  whole: NSRect(x: page.minX, y: min(first.minY, last.minY), width: page.width, height: max(first.maxY, last.maxY) - min(first.minY, last.minY)))
    }

    /// Asks another app, through Accessibility. Runs on the reader's queue. `raw`: the highlighted text as the app gave it.
    /// `top`: the height of the first screen, because Accessibility counts down from its upper edge.
    /// Stops at the first question that gets no answer: the logo must not wait for a slow app.
    static func read(_ element: AXUIElement, raw: String, top: CGFloat) -> HighlightBoxes? {
        AXUIElementSetMessagingTimeout(element, 0.1)
        defer { AXUIElementSetMessagingTimeout(element, 0) } // back to the usual limit
        var boxes = HighlightBoxes()
        func box(_ name: String, _ range: CFTypeRef) -> NSRect? {
            var out: CFTypeRef?, r = CGRect.zero
            guard AXUIElementCopyParameterizedAttributeValue(element, name as CFString, range, &out) == .success, let out,
                  CFGetTypeID(out) == AXValueGetTypeID(), AXValueGetValue(out as! AXValue, .cgRect, &r), r.width > 0, r.height > 0 else { return nil }
            return flipped(r, top: top)
        }
        // The spaces and line ends around the words don't count as words.
        let space = raw.prefix { $0.isWhitespace }, tail = String(raw.reversed().prefix { $0.isWhitespace })

        // Web pages count in markers, everything else in characters.
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, "AXSelectedTextMarkerRange" as CFString, &value) == .success, let value,
           CFGetTypeID(value) == AXTextMarkerRangeGetTypeID() {
            let name = "AXBoundsForTextMarkerRange", range = value as! AXTextMarkerRange
            guard let whole = box(name, range) else { return nil }
            boxes.whole = whole
            func step(_ m: AXTextMarker, _ way: String) -> AXTextMarker? {
                var out: CFTypeRef?
                guard AXUIElementCopyParameterizedAttributeValue(element, "AX\(way)TextMarkerForTextMarker" as CFString, m, &out) == .success,
                      let out, CFGetTypeID(out) == AXTextMarkerGetTypeID() else { return nil }
                return (out as! AXTextMarker)
            }
            /// The box of the outermost character that is not a space.
            func outer(_ from: AXTextMarker, _ way: String, skipping: Int) -> NSRect? {
                guard skipping <= 4 else { return nil }
                var near = from
                for _ in 0..<skipping { guard let next = step(near, way) else { return nil }; near = next }
                guard let far = step(near, way) else { return nil }
                return box(name, way == "Next" ? AXTextMarkerRangeCreate(nil, near, far) : AXTextMarkerRangeCreate(nil, far, near))
            }
            boxes.last = outer(AXTextMarkerRangeCopyEndMarker(range), "Previous", skipping: tail.count)
            if boxes.last != nil { boxes.first = outer(AXTextMarkerRangeCopyStartMarker(range), "Next", skipping: space.count) }
            return boxes
        }

        guard let range = SelectionReader.rangeAttribute(element, kAXSelectedTextRangeAttribute), range.length > 0 else { return nil }
        func box(_ location: Int, _ length: Int) -> NSRect? {
            var r = CFRange(location: location, length: length)
            return AXValueCreate(.cfRange, &r).flatMap { box(kAXBoundsForRangeParameterizedAttribute, $0) }
        }
        guard let whole = box(range.location, range.length) else { return nil }
        boxes.whole = whole
        let ends = Self.ends(of: raw, length: range.length)
        boxes.last = box(range.location + ends.last.location, ends.last.length)
        if boxes.last != nil { boxes.first = box(range.location + ends.first.location, ends.first.length) }
        return boxes
    }

    /// The first and the last character that is not a space, counted as Accessibility does (UTF-16). When the app counts in
    /// another way (`length` differs), simply the two ends.
    static func ends(of raw: String, length: Int) -> (first: NSRange, last: NSRange) {
        let all = raw as NSString, marks = CharacterSet.whitespacesAndNewlines.inverted
        let plain = (NSRange(location: 0, length: 1), NSRange(location: max(0, length - 1), length: 1))
        guard all.length == length else { return plain }
        let a = all.rangeOfCharacter(from: marks), b = all.rangeOfCharacter(from: marks, options: .backwards)
        guard a.location != NSNotFound, b.location != NSNotFound else { return plain }
        return (all.rangeOfComposedCharacterSequence(at: a.location), all.rangeOfComposedCharacterSequence(at: b.location))
    }

    /// From Accessibility's points (down from the first screen's upper edge) to Cocoa's.
    static func flipped(_ r: CGRect, top: CGFloat) -> NSRect { NSRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height) }
}
