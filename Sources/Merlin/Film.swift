import CoreGraphics
import Foundation

// An explainer video. Claude writes it as a short script (one JSON object on each line), and this app draws, moves and speaks
// it: no video file, no code from Claude is run, nothing is loaded. `FilmStage` draws it, `FilmPlayer` plays it.
//
// The stage is 16 wide and 9 high, with (0, 0) in the middle and y going up.

/// A formula in x, like `2x^2 - sin(pi x)`. Only numbers, x (or t), + - * / ^, brackets and the usual functions.
struct FilmFormula: Equatable {
    let source: String
    private let root: Node

    static func == (a: Self, b: Self) -> Bool { a.source == b.source }

    private indirect enum Node {
        case number(Double), x
        case op(Character, Node, Node)
        case call(String, Node)
    }

    private static let functions: [String: (Double) -> Double] = [
        "sin": sin, "cos": cos, "tan": tan, "asin": asin, "acos": acos, "atan": atan, "exp": exp, "ln": { log($0) }, "log": { log10($0) },
        "sqrt": { $0.squareRoot() }, "abs": { Swift.abs($0) }, "sinh": sinh, "cosh": cosh, "tanh": tanh, "floor": { $0.rounded(.down) },
    ]

    init?(_ text: String) {
        var s = text.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "**", with: "^")
            .replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "·", with: "*").replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: "π", with: "pi")
        for name in ["y=", "f(x)="] where s.hasPrefix(name) { s.removeFirst(name.count) }
        guard !s.isEmpty, s.count <= 300 else { return nil }
        var p = Parser(s: Array(s))
        guard let node = p.sum(), p.i == p.s.count else { return nil }
        source = s
        root = node
    }

    func callAsFunction(_ x: Double) -> Double { Self.value(root, x) }

    private static func value(_ n: Node, _ x: Double) -> Double {
        switch n {
        case .number(let v): return v
        case .x: return x
        case .call(let f, let a): return functions[f]?(value(a, x)) ?? .nan
        case .op(let o, let a, let b):
            let l = value(a, x), r = value(b, x)
            switch o {
            case "+": return l + r
            case "-": return l - r
            case "*": return l * r
            case "/": return l / r
            default: return pow(l, r)
            }
        }
    }

    private struct Parser {
        let s: [Character]
        var i = 0
        var depth = 0
        var next: Character? { i < s.count ? s[i] : nil }

        init(s: [Character]) { self.s = s }

        mutating func sum() -> Node? {
            depth += 1
            defer { depth -= 1 }
            guard depth < 40 else { return nil }
            var left: Node
            if next == "-" { i += 1; guard let t = product() else { return nil }; left = .op("-", .number(0), t) }
            else { if next == "+" { i += 1 }; guard let t = product() else { return nil }; left = t }
            while let c = next, c == "+" || c == "-" {
                i += 1
                guard let right = product() else { return nil }
                left = .op(c, left, right)
            }
            return left
        }

        mutating func product() -> Node? {
            guard var left = power() else { return nil }
            while let c = next {
                if c == "*" || c == "/" {
                    i += 1
                    guard let right = power() else { return nil }
                    left = .op(c, left, right)
                } else if c == "(" || c.isLetter || c.isNumber { // 2x, 3(x+1)
                    guard let right = power() else { return nil }
                    left = .op("*", left, right)
                } else { break }
            }
            return left
        }

        mutating func power() -> Node? {
            if next == "-" { i += 1; return power().map { .op("-", .number(0), $0) } }
            guard let base = atom() else { return nil }
            guard next == "^" else { return base }
            i += 1
            return power().map { .op("^", base, $0) }
        }

        mutating func atom() -> Node? {
            guard let c = next else { return nil }
            if c == "(" {
                i += 1
                guard let inside = sum(), next == ")" else { return nil }
                i += 1
                return inside
            }
            if c.isNumber || c == "." {
                var digits = ""
                while let d = next, d.isNumber || d == "." { digits.append(d); i += 1 }
                return Double(digits).map { .number($0) }
            }
            for name in FilmFormula.functions.keys.sorted(by: { $0.count > $1.count }) where String(s[i...].prefix(name.count)) == name {
                i += name.count
                guard next == "(" else { return nil }
                i += 1
                guard let inside = sum(), next == ")" else { return nil }
                i += 1
                return .call(name, inside)
            }
            if String(s[i...].prefix(2)) == "pi" { i += 2; return .number(.pi) }
            i += 1
            return c == "x" || c == "t" ? .x : c == "e" ? .number(M_E) : nil
        }
    }
}

struct FilmColour: Equatable {
    var r, g, b: Double

    static let named: [String: FilmColour] = [
        "white": hex(0xF7F5EE), "grey": hex(0x9C978E), "gray": hex(0x9C978E), "dark": hex(0x4A4742), "yellow": hex(0xFFD93B), "blue": hex(0x5BB8F0),
        "teal": hex(0x4FD1B5), "green": hex(0x86D06B), "red": hex(0xFF7A6B), "orange": hex(0xFFA94D), "purple": hex(0xB79CF5), "pink": hex(0xF58CBB),
    ]
    static let white = named["white"]!

    static func hex(_ v: Int) -> FilmColour {
        FilmColour(r: Double(v >> 16 & 255) / 255, g: Double(v >> 8 & 255) / 255, b: Double(v & 255) / 255)
    }

    static func read(_ value: Any?) -> FilmColour? {
        guard let s = (value as? String)?.lowercased() else { return nil }
        if let known = named[s] { return known }
        let digits = s.hasPrefix("#") ? String(s.dropFirst()) : s
        return digits.count == 6 ? Int(digits, radix: 16).map(hex) : nil
    }
}

/// One thing on the stage.
struct FilmThing: Equatable, Identifiable {
    enum Kind: String { case text, math, line, arrow, path, circle, dot, rect, axes, plot, area, picture }

    var id: String
    var kind: Kind
    /// The middle of it (for `align` left: its left edge).
    var at = CGPoint.zero
    var words = ""
    /// The height of its letters.
    var size: Double = 0.55
    var bold = false
    var left = false
    var from = CGPoint.zero, to = CGPoint.zero
    var points: [CGPoint] = []
    var smooth = false, closed = false
    var radius: Double = 1
    var width: Double = 2, height: Double = 1
    var corner: Double = 0.12
    var colour = FilmColour.white
    /// How full a closed shape is, in its own colour.
    var fill: Double = 0
    var line: Double = 3
    var dashed = false
    var opacity: Double = 1
    // Axes: the numbers they run between.
    var x: [Double] = [0, 10, 0], y: [Double] = [0, 10, 0]
    var xLabel = "", yLabel = ""
    // A plot or an area on axes.
    var on = ""
    var formula: FilmFormula?
    var span: [Double]?
    /// Changing into another curve: the other one, and how far along (0 to 1).
    var other: FilmFormula?
    var mix: Double = 0
    // A picture: which one, how large, which layers are there, and which are dimmed.
    var art: FilmArt?
    var zoom: Double = 1
    var seen = FilmLights(), light = FilmLights()
    // What the film does with it right now.
    var drawn: Double = 1
    var glow: Double = 0

    var isWords: Bool { kind == .text || kind == .math }

    /// The value of a plot, with a change under way.
    func value(_ at: Double) -> Double {
        let a = formula?(at) ?? .nan
        guard let other else { return a }
        return a + (other(at) - a) * mix
    }

    init?(_ d: [String: Any], id: String, art: [String: FilmArt] = [:]) {
        guard let name = d["show"] as? String, let kind = Kind(rawValue: name == "tex" ? "math" : name == "polygon" ? "path" : name) else { return nil }
        self.id = id
        self.kind = kind
        if name == "polygon" { closed = true }
        switch kind {
        case .axes: (width, height, colour, line, size) = (9, 5.5, FilmColour.named["grey"]!, 2, 0.4)
        case .area: fill = 0.3
        case .dot: (radius, fill) = (0.12, 1)
        case .math: size = 0.75
        case .picture:
            at = CGPoint(x: 0, y: 0.6) // the middle of the free stage
            self.art = (d["svg"] as? String).flatMap { art[$0] } ?? art[id] ?? (art.count == 1 ? art.first?.value : nil)
        default: break
        }
        set(d)
        switch kind { // a thing without its content is no thing
        case .text, .math: if words.isEmpty { return nil }
        case .path: if points.count < 2 { return nil }
        case .plot, .area: if formula == nil { return nil }
        case .line, .arrow: if from == to { return nil }
        case .picture: if self.art == nil { return nil }
        default: break
        }
    }

    /// Takes over the properties that `d` names. Used for a new thing and for "change".
    mutating func set(_ d: [String: Any]) {
        func number(_ keys: String...) -> Double? { keys.lazy.compactMap { Film.number(d[$0]) }.first }
        func limit(_ v: Double?, _ low: Double, _ high: Double) -> Double? { v.map { min(max($0, low), high) } }
        if let p = Film.point(d["at"]) { at = p }
        if let p = Film.point(d["from"]) { from = p }
        if let p = Film.point(d["to"]) { to = p }
        if let list = d["points"] as? [Any] { points = Array(list.compactMap(Film.point).prefix(400)) }
        if let s = (d["text"] ?? d["tex"]) as? String { words = String(s.prefix(300)) }
        if let v = limit(number("size"), 0.2, 2.5) { size = v }
        if let v = d["bold"] as? Bool { bold = v }
        if let v = d["align"] as? String { left = v == "left" }
        if let v = d["smooth"] as? Bool { smooth = v }
        if let v = d["closed"] as? Bool { closed = v }
        if let v = limit(number("r", "radius"), 0.02, 12) { radius = v }
        if let v = limit(number("w", "width"), 0.02, 30) { width = v }
        if let v = limit(number("h", "height"), 0.02, 20) { height = v }
        if let v = limit(number("corner"), 0, 5) { corner = v }
        if let v = FilmColour.read(d["color"] ?? d["colour"]) { colour = v }
        if let v = d["fill"] as? Bool { fill = v ? 0.35 : 0 } else if let v = limit(number("fill"), 0, 1) { fill = v }
        if let v = limit(number("line"), 0.5, 16) { line = v }
        if let v = d["dashed"] as? Bool { dashed = v }
        if let v = limit(number("opacity"), 0, 1) { opacity = v }
        if let v = d["on"] as? String { on = v }
        if kind == .picture {
            func names(_ key: String) -> [String]? { (d[key] as? String).map { [$0] } ?? (d[key] as? [Any])?.compactMap { $0 as? String } }
            if let v = limit(number("zoom"), 0.1, 6) { zoom = v } else if let v = limit(number("w", "width"), 0.1, 60), let art { zoom = v / art.size.width }
            if let v = names("parts") { seen = v.isEmpty || v == ["all"] ? FilmLights() : .only(v, others: 0) }
            for v in names("add") ?? [] { if v == "all" { seen = FilmLights() } else { seen.own[v] = 1 } }
            for v in names("remove") ?? [] { seen.own[v] = 0 }
            if let v = names("focus") { light = v.isEmpty || v == ["all"] ? FilmLights() : .only(v, others: Self.dim) }
        } else if kind == .axes {
            if let v = Film.range(d["x"]) { x = v }
            if let v = Film.range(d["y"]) { y = v }
            if let v = d["xlabel"] as? String { xLabel = String(v.prefix(40)) }
            if let v = d["ylabel"] as? String { yLabel = String(v.prefix(40)) }
        } else {
            if let v = Film.range(d["x"]) { span = Array(v.prefix(2)) }
            if let v = d["y"] as? String, let f = FilmFormula(v) { formula = f } else if let v = Film.number(d["y"]), let f = FilmFormula("\(v)") { formula = f }
        }
    }

    /// How much is left of a layer that is not looked at.
    static let dim = 0.22

    /// On the way from `a` to `b` (the same thing with other properties).
    static func between(_ a: FilmThing, _ b: FilmThing, _ p: Double) -> FilmThing {
        guard p < 1 else { return b }
        func mid(_ u: Double, _ v: Double) -> Double { u + (v - u) * p }
        func mid(_ u: CGPoint, _ v: CGPoint) -> CGPoint { CGPoint(x: mid(u.x, v.x), y: mid(u.y, v.y)) }
        var out = p < 0.5 ? a : b // words change in the middle, while they are faint
        out.at = mid(a.at, b.at)
        out.from = mid(a.from, b.from)
        out.to = mid(a.to, b.to)
        if a.points.count == b.points.count { out.points = zip(a.points, b.points).map { mid($0, $1) } }
        out.size = mid(a.size, b.size)
        out.radius = mid(a.radius, b.radius)
        out.width = mid(a.width, b.width)
        out.height = mid(a.height, b.height)
        out.corner = mid(a.corner, b.corner)
        out.fill = mid(a.fill, b.fill)
        out.line = mid(a.line, b.line)
        out.opacity = mid(a.opacity, b.opacity) * (a.words == b.words ? 1 : abs(1 - 2 * p))
        out.zoom = mid(a.zoom, b.zoom)
        out.seen = .between(a.seen, b.seen, p)
        out.light = .between(a.light, b.light, p)
        out.colour = FilmColour(r: mid(a.colour.r, b.colour.r), g: mid(a.colour.g, b.colour.g), b: mid(a.colour.b, b.colour.b))
        if let s = a.span, let e = b.span, s.count == 2, e.count == 2 { out.span = [mid(s[0], e[0]), mid(s[1], e[1])] }
        if a.x.count == 3, b.x.count == 3 { out.x = [mid(a.x[0], b.x[0]), mid(a.x[1], b.x[1]), out.x[2]] }
        if a.y.count == 3, b.y.count == 3 { out.y = [mid(a.y[0], b.y[0]), mid(a.y[1], b.y[1]), out.y[2]] }
        if a.formula != b.formula { (out.formula, out.other, out.mix) = (a.formula, b.formula, p) }
        return out
    }

    // MARK: Axes

    /// Where a point of the axes' own numbers is on the stage.
    func place(_ px: Double, _ py: Double) -> CGPoint {
        CGPoint(x: at.x - width / 2 + (px - x[0]) / (x[1] - x[0]) * width, y: at.y - height / 2 + (py - y[0]) / (y[1] - y[0]) * height)
    }
}

struct Film: Equatable {
    struct Action: Equatable {
        enum Work: Equatable {
            case show(FilmThing)
            case move(String, CGPoint)
            /// Along a plot, from one x to another; or along a path, from one part of its length (0 to 1) to another.
            case follow(String, String, Double, Double)
            /// The new properties, as the script wrote them.
            case change(String, String)
            case hide([String]?)
            case flash([String])
        }
        var work: Work
        var start: Double
        var length: Double
    }

    /// One sentence or two, and what happens while they are said.
    struct Beat: Equatable {
        var say: String
        var actions: [Action]
        /// When the last movement ends.
        var motion: Double
        /// Harder to follow: the voice takes its time.
        var slow = false
        /// Extra time to think, after the words.
        var pause: Double = 0
        /// The sentences, said one by one with a breath between them, and about when each begins.
        var sentences: [(text: String, start: Double)] = []
        /// About how long it takes: the longer of the movement and the words, and the rest after them.
        var length: Double = 1

        /// The next scene goes on with the same thought ("So…", "And…"): hardly a breath before it.
        var flows = false { didSet { length = Self.length(self) } }
        /// The stillness before the next scene. Never the same for all: a person takes a longer breath after a longer thought.
        var rest: Double { (say.hasSuffix("?") ? 0.42 : flows ? 0.22 : 0.16 + 0.24 * min(Double(say.count) / 160, 1)) + pause * 0.55 }

        static func == (a: Beat, b: Beat) -> Bool { a.say == b.say && a.actions == b.actions && a.motion == b.motion && a.slow == b.slow && a.pause == b.pause }

        init(say: String, actions: [Action], motion: Double, slow: Bool, pause: Double) {
            (self.say, self.actions, self.motion, self.slow, self.pause) = (say, actions, motion, slow, pause)
            var at = Film.lead(actions)
            for text in Film.sentences(say) {
                sentences.append((text, at))
                at += Film.speech(text) * (slow ? 1.13 : 1) + Film.breath
            }
            length = Self.length(self)
        }

        private static func length(_ b: Beat) -> Double {
            let words = b.sentences.last.map { $0.start + Film.speech($0.text) * (b.slow ? 1.13 : 1) } ?? 0
            return max(b.motion + Film.still, words + b.rest, 1)
        }

        /// How much faster the pictures go when they need longer than the words (`words`: when the voice is done), so that nobody waits in silence.
        func hurry(_ words: Double) -> Double { min(max((motion + Film.still) / max(words + rest, 0.1), 1), 1.5) }
    }

    /// Between two sentences.
    static let breath = 0.17
    /// After the last movement of a scene, at least.
    static let still = 0.25
    /// How much faster everything goes than the script says: movements, and the time to think.
    static let pace = 1.2
    /// The picture begins to move first, then the voice says what it means.
    static func lead(_ actions: [Action]) -> Double { actions.isEmpty ? 0.05 : 0.16 }

    /// A scene that begins like this goes on with the thought of the one before.
    private static func goesOn(_ say: String) -> Bool {
        ["so", "and", "but", "then", "that", "that's", "which", "because", "it", "it's", "they", "this"].contains(say.prefix { !$0.isWhitespace && $0 != "," }.lowercased().replacingOccurrences(of: "’", with: "'"))
    }

    static func sentences(_ say: String) -> [String] {
        var out: [String] = []
        say.enumerateSubstrings(in: say.startIndex..., options: .bySentences) { s, _, _, _ in
            if let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { out.append(s) }
        }
        return out.isEmpty && !say.isEmpty ? [say] : out
    }

    var title = ""
    var beats: [Beat] = []
    /// What is on the stage when each beat begins.
    private(set) var starts: [[FilmThing]] = []
    /// Its drawn pictures.
    private(set) var art: [String: FilmArt] = [:]

    var length: Double { beats.reduce(0) { $0 + $1.length } }
    /// All the words, for search, copies and a chat's next session.
    var spoken: String { beats.map(\.say).filter { !$0.isEmpty }.joined(separator: " ") }

    static let maxBeats = 40, maxActions = 24

    /// Reads a script. A line that can't be read is left out; the rest still plays.
    init(_ script: String) {
        var made = 0
        let (art, lines) = FilmArt.take(from: script)
        self.art = art
        for line in lines.split(whereSeparator: \.isNewline) {
            guard let d = Self.object(String(line)) else { continue }
            if title.isEmpty, let t = d["title"] as? String { title = String(t.prefix(120)) }
            guard d["say"] != nil || d["do"] != nil, beats.count < Self.maxBeats else { continue }
            var actions: [Action] = [], end = 0.0, last = 0.0
            for step in ((d["do"] as? [Any]) ?? []).prefix(Self.maxActions).compactMap({ $0 as? [String: Any] }) {
                made += 1
                guard let work = Self.work(step, number: made, art: art) else { continue }
                let usual: Double = switch work {
                case .show(let thing): thing.kind == .picture ? 1.8 : thing.isWords || thing.kind == .dot ? 0.7 : 1.1
                case .hide: 0.5
                case .follow: 2.5
                default: 1
                }
                let length = min(max(Self.number(step["for"]) ?? usual, 0.1), 12) / Self.pace
                let start = step["with"] as? Bool == true && !actions.isEmpty ? last : end // side by side with the one before, or after it
                actions.append(Action(work: work, start: start, length: length))
                last = start
                end = max(end, start + length)
            }
            let say = String(((d["say"] as? String) ?? "").prefix(600)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !say.isEmpty || !actions.isEmpty else { continue }
            beats.append(Beat(say: say, actions: actions, motion: end, slow: d["slow"] as? Bool ?? false, pause: min(max(Self.number(d["pause"]) ?? 0, 0), 4) / Self.pace))
        }
        for i in beats.indices.dropLast() where Self.goesOn(beats[i + 1].say) { beats[i].flows = true }
        var stage: [FilmThing] = []
        for beat in beats {
            starts.append(stage)
            stage = Self.apply(beat.actions, to: stage, at: .infinity, still: false)
        }
    }

    /// The scenes of a script that may still be written, without its pictures: what is said, and how. Only whole lines.
    static func lines(_ script: String, done: Bool) -> [Beat] {
        var all = script.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        if !done, !all.isEmpty { all.removeLast() }
        return Film(all.filter { $0.contains("\"say\"") }.joined(separator: "\n")).beats
    }

    /// About how many seconds it takes to say this. Chinese, Japanese, Thai and a few others write no spaces between words.
    static func speech(_ say: String) -> Double {
        let scripts: [ClosedRange<UInt32>] = [0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF, 0x3040...0x30FF, 0x3400...0x9FFF]
        let unspaced = say.unicodeScalars.contains { letter in scripts.contains { $0.contains(letter.value) } }
        guard unspaced else { return Double(say.split { $0.isWhitespace }.count) / 3.6 }
        var words = 0
        say.enumerateSubstrings(in: say.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in words += 1 }
        return Double(words) / 3
    }

    private static func work(_ d: [String: Any], number: Int, art: [String: FilmArt]) -> Action.Work? {
        func names(_ v: Any?) -> [String] { (v as? String).map { [$0] } ?? (v as? [Any])?.compactMap { $0 as? String } ?? [] }
        if d["show"] != nil { return FilmThing(d, id: d["id"] as? String ?? "thing \(number)", art: art).map { .show($0) } }
        if let id = d["move"] as? String {
            if let plot = d["along"] as? String {
                let x = Self.range(d["x"]) ?? [0, 1]
                return .follow(id, plot, x[0], x[1])
            }
            return Self.point(d["to"]).map { .move(id, $0) }
        }
        if let id = d["change"] as? String {
            var new = d
            for key in ["change", "for", "with"] { new[key] = nil }
            guard let data = try? JSONSerialization.data(withJSONObject: new, options: .sortedKeys) else { return nil }
            return .change(id, String(decoding: data, as: UTF8.self))
        }
        if let v = d["hide"] {
            if v as? String == "all" { return .hide(nil) }
            let ids = names(v)
            return ids.isEmpty ? nil : .hide(ids)
        }
        let ids = names(d["flash"])
        return ids.isEmpty ? nil : .flash(ids)
    }

    // MARK: The stage at a moment

    /// What is on the stage `t` seconds into beat `i`. `still`: nothing moves, things only fade (Reduce Motion).
    func stage(beat i: Int, at t: Double, still: Bool = false) -> [FilmThing] {
        guard beats.indices.contains(i) else { return [] }
        return Self.apply(beats[i].actions, to: starts[i], at: t, still: still)
    }

    private static func ease(_ p: Double) -> Double { p * p * p * (p * (p * 6 - 15) + 10) } // starts and ends softly

    private static func apply(_ actions: [Action], to begin: [FilmThing], at t: Double, still: Bool) -> [FilmThing] {
        var stage = begin
        for action in actions where t > action.start {
            let raw = min((t - action.start) / action.length, 1), p = raw >= 1 ? 1 : ease(raw)
            let jump: Double = still ? 1 : p // without movement it is there at once
            switch action.work {
            case .show(var thing):
                if still { thing.opacity *= p } else { thing.drawn = p }
                if let old = stage.firstIndex(where: { $0.id == thing.id }) { stage[old] = thing } else if stage.count < 80 { stage.append(thing) }
            case .move(let id, let to):
                guard let k = stage.firstIndex(where: { $0.id == id }) else { continue }
                let thing = stage[k]
                let from = thing.middle, dx = (to.x - from.x) * jump, dy = (to.y - from.y) * jump
                stage[k].shift(dx, dy)
            case .follow(let id, let plot, let a, let b):
                guard let k = stage.firstIndex(where: { $0.id == id }), let curve = stage.first(where: { $0.id == plot }) else { continue }
                let x = a + (b - a) * jump
                var goal: CGPoint?
                if let axes = stage.first(where: { $0.id == curve.on && $0.kind == .axes }) {
                    let y = curve.value(x)
                    if y.isFinite { goal = axes.place(x, y) }
                } else { goal = curve.point(along: x) }
                if let goal { stage[k].shift(goal.x - stage[k].middle.x, goal.y - stage[k].middle.y) }
            case .change(let id, let new):
                guard let k = stage.firstIndex(where: { $0.id == id }), let d = (try? JSONSerialization.jsonObject(with: Data(new.utf8))) as? [String: Any] else { continue }
                var goal = stage[k]
                goal.set(d)
                stage[k] = FilmThing.between(stage[k], goal, jump)
            case .hide(let ids):
                for k in stage.indices where ids?.contains(stage[k].id) ?? true { stage[k].opacity *= 1 - p }
                if p >= 1 { stage.removeAll { ids?.contains($0.id) ?? true } }
            case .flash(let ids):
                for k in stage.indices where ids.contains(stage[k].id) { stage[k].glow = p >= 1 ? 0 : sin(.pi * p) }
            }
        }
        return stage
    }

    // MARK: Reading

    static func number(_ v: Any?) -> Double? {
        guard let n = v as? NSNumber ?? (v as? String).flatMap({ Double($0) }).map({ NSNumber(value: $0) }), !(v is Bool && CFGetTypeID(n) == CFBooleanGetTypeID()) else { return nil }
        let d = n.doubleValue
        return d.isFinite && abs(d) < 1e6 ? d : nil
    }

    static func point(_ v: Any?) -> CGPoint? {
        guard let a = v as? [Any], a.count >= 2, let x = number(a[0]), let y = number(a[1]) else { return nil }
        return CGPoint(x: min(max(x, -30), 30), y: min(max(y, -20), 20))
    }

    /// [from, to] or [from, to, step], always three long, never empty.
    static func range(_ v: Any?) -> [Double]? {
        guard let a = v as? [Any], a.count >= 2, let from = number(a[0]), let to = number(a[1]), from != to else { return nil }
        return [from, to, a.count > 2 ? abs(number(a[2]) ?? 0) : 0]
    }

    /// One line as an object. LaTeX often comes with single backslashes, which JSON reads as something else (\t in \times) or
    /// not at all (\s in \sin): inside "tex" each single one is doubled first. Elsewhere a \n may be a real new line, so there only
    /// what JSON can't read and the names of LaTeX commands are doubled.
    static func object(_ line: String) -> [String: Any]? {
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.hasSuffix(",") { s.removeLast() }
        guard s.hasPrefix("{") else { return nil }
        let ns = s as NSString
        let out = NSMutableString(string: s)
        for m in tex.matches(in: s, range: NSRange(location: 0, length: ns.length)).reversed() {
            let r = m.range(at: 1)
            out.replaceCharacters(in: r, with: single.stringByReplacingMatches(in: ns.substring(with: r), range: NSRange(location: 0, length: r.length), withTemplate: #"\\\\$1"#))
        }
        let half = out as String as NSString
        for m in escape.matches(in: half as String, range: NSRange(location: 0, length: half.length)).reversed() {
            let after = half.substring(with: m.range(at: 1)), first = after.first!
            let fine = switch first {
            case "\\", "\"", "/": true // a pair, a quote, a slash
            case "u" where after.dropFirst().prefix(4).filter(\.isHexDigit).count == 4: true
            case "b", "f", "n", "r", "t": !commands.contains(after)
            default: false
            }
            if !fine { out.insert("\\", at: m.range.location) }
        }
        return (try? JSONSerialization.jsonObject(with: Data((out as String).utf8))) as? [String: Any]
    }

    /// A backslash and what it stands before: a word, `u` with its four digits, or one other character.
    private static let escape = try! NSRegularExpression(pattern: #"\\(u[0-9A-Fa-f]{4}|[A-Za-z]+|.)"#)
    /// LaTeX commands that begin like an escape JSON knows (\b \f \n \r \t).
    private static let commands: Set<String> = ["bar", "beta", "big", "Big", "binom", "bot", "boxed", "bullet", "bf", "begin", "flat", "forall", "frac", "nabla", "ne", "neg", "neq", "ni",
                                                "not", "notin", "nu", "rangle", "rho", "right", "rightarrow", "rightleftharpoons", "rm", "tan", "tanh", "tau", "text", "textbf", "tfrac",
                                                "theta", "tilde", "times", "to", "top", "triangle"]

    private static let tex = try! NSRegularExpression(pattern: #""tex"\s*:\s*"((?:[^"\\]|\\.)*)""#)
    /// A single backslash before a letter, or a pair (left as it is).
    private static let single = try! NSRegularExpression(pattern: #"(?<!\\)\\([A-Za-z,;!{}])"#)
}

extension FilmThing {
    /// The point that "move" brings to its goal.
    var middle: CGPoint {
        switch kind {
        case .line, .arrow: return CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
        case .path:
            let xs = points.map(\.x), ys = points.map(\.y)
            return CGPoint(x: ((xs.min() ?? 0) + (xs.max() ?? 0)) / 2, y: ((ys.min() ?? 0) + (ys.max() ?? 0)) / 2)
        default: return at
        }
    }

    /// The point after this part (0 to 1) of the length of a path, a line or a circle.
    func point(along part: Double) -> CGPoint? {
        let part = min(max(part, 0), 1)
        var way: [CGPoint]
        switch kind {
        case .line, .arrow: way = [from, to]
        case .circle: return CGPoint(x: at.x + radius * sin(2 * .pi * part), y: at.y + radius * cos(2 * .pi * part)) // from the top, clockwise
        case .path:
            way = smooth && points.count > 2 ? [points[0]] : points
            let n = points.count
            if smooth, n > 2 { // the same curve as the painter's
                func p(_ i: Int) -> CGPoint { closed ? points[(i + n) % n] : points[min(max(i, 0), n - 1)] }
                for i in 0..<(closed ? n : n - 1) {
                    let a = p(i - 1), b = p(i), c = p(i + 1), d = p(i + 2)
                    let u = CGPoint(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6), v = CGPoint(x: c.x - (d.x - b.x) / 6, y: c.y - (d.y - b.y) / 6)
                    for s in 1...8 {
                        let t = Double(s) / 8, k = 1 - t, w = (k * k * k, 3 * k * k * t, 3 * k * t * t, t * t * t)
                        way.append(CGPoint(x: w.0 * b.x + w.1 * u.x + w.2 * v.x + w.3 * c.x, y: w.0 * b.y + w.1 * u.y + w.2 * v.y + w.3 * c.y))
                    }
                }
            } else if closed { way.append(points[0]) }
        default: return nil
        }
        let lengths = zip(way, way.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
        var left = lengths.reduce(0, +) * part
        for (i, length) in lengths.enumerated() {
            if left <= length, length > 0 { return CGPoint(x: way[i].x + (way[i + 1].x - way[i].x) * left / length, y: way[i].y + (way[i + 1].y - way[i].y) * left / length) }
            left -= length
        }
        return way.last
    }

    mutating func shift(_ dx: Double, _ dy: Double) {
        func moved(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + dx, y: p.y + dy) }
        at = moved(at)
        from = moved(from)
        to = moved(to)
        points = points.map(moved)
    }
}
