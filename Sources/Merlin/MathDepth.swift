import Foundation
import SwiftMath

/// Reads finished LaTeX the way the typesetter does, before the typesetter gets it, for the two things that stop the app:
/// - It calls itself for every argument, bracket pair and group, with braces or without (`\sqrt\sqrt\sqrt x`), so an equation
///   nested deeply enough runs out of stack. `depth` counts that; where the two could differ, it counts too much, not too little.
/// - A line break inside an argument or a group (`\frac{a \\ b}{c} \\ d`) makes it lose count of its rows and read past the
///   end of a list. In `latex` such a break is a space.
/// An equation that closes a group or a table in the wrong place is broken, and the typesetter goes astray in it: not safe.
struct MathDepth {
    /// Deeper than any real equation (a fraction inside a root is 4), and far from what a thread's stack can hold.
    static let deepest = 48

    let latex: String
    let depth: Int
    let isBroken: Bool
    var isSafe: Bool { !isBroken && depth <= Self.deepest }

    init(_ text: String) {
        enum Open { case arguments(Int), script, brace, pair, table, degree, over }
        let s = Array(text)
        var i = 0, open: [Open] = [], most = 0, broken = false, out = ""
        /// (A table with brackets round it is two levels.)
        func push(_ o: Open) { open.append(o); most = max(most, open.reduce(0) { if case .table = $1 { $0 + 2 } else { $0 + 1 } }) }
        /// Something whole was read: it fills the argument that waits for it, and that may fill the next one.
        func filled() {
            while let last = open.last {
                switch last {
                case .arguments(let n) where n > 1: open[open.count - 1] = .arguments(n - 1); return
                case .arguments: open.removeLast()
                case .script: open.removeLast(); return
                default: return
                }
            }
        }
        /// Ends the nearest group, if it is of this kind, with all that still waits inside it.
        func close(_ matches: (Open) -> Bool) -> Bool {
            guard let at = open.lastIndex(where: { switch $0 { case .brace, .pair, .table, .degree: true; default: false } }), matches(open[at]) else { return false }
            open.removeSubrange(at...)
            return true
        }
        /// The nearest thing still open, but for an \over, which ends with what it stands in.
        var under: Int? { open.lastIndex { if case .over = $0 { false } else { true } } }
        var around: Open? { under.map { open[$0] } }
        /// An argument that still waits takes the very next thing, even a closing sign (`\sqrt[^]`): nothing closes then.
        var isWaiting: Bool { switch around { case .arguments, .script: true; default: false } }
        /// Straight in a table, or in none (a break makes one): a new cell or row, which also ends an \over.
        func nextCell() -> Bool {
            switch around {
            case nil, .table: open.removeSubrange((under.map { $0 + 1 } ?? 0)...); return true
            default: return false
            }
        }
        func word() -> String {
            let start = i
            while i < s.count, s[i].isLowercase || s[i].isUppercase { i += 1 }
            if i == start, i < s.count { i += 1 }
            return String(s[start..<i])
        }
        /// The typesetter passes over spaces and everything that isn't ASCII before a bracket.
        func bracket() {
            while i < s.count, s[i].unicodeScalars.count > 1 || !("!"..."~").contains(s[i]) { i += 1 }
            if i < s.count { i += 1; if s[i - 1] == "\\" { _ = word() } }
        }

        while i < s.count {
            let c = s[i], from = i
            i += 1
            switch c {
            case "^", "_": push(.script)
            case "{": push(.brace)
            case "}": if close({ if case .brace = $0 { true } else { false } }) { filled() }
            case "]": if isWaiting || !close({ if case .degree = $0 { true } else { false } }) { filled() }
            case "&": if !nextCell() { broken = true }
            case "\\":
                let name = word()
                switch name {
                case "\\", "cr":
                    if !nextCell() {
                        out += "\\ "
                        filled()
                        continue
                    }
                case "left":
                    push(.pair)
                    bracket()
                case "begin": push(.table)
                case "right":
                    if case .pair = around, close({ _ in true }) { bracket(); filled() } else { broken = true }
                case "end":
                    if case .table = around, close({ _ in true }) {
                        while i < s.count, s[i] != "}" { i += 1 }
                        i = min(i + 1, s.count)
                        filled()
                    } else { broken = true }
                case "limits", "nolimits": break
                case "over", "atop", "choose", "brack", "brace": push(.over)
                case "frac", "binom", "color", "textcolor", "colorbox": push(.arguments(2))
                case "sqrt":
                    push(.arguments(1))
                    if i < s.count, s[i] == "[" { i += 1; push(.degree) }
                default:
                    // A sign, or a command the typesetter doesn't know: it stops there, and reads again without it.
                    let takesOne = ["overline", "underline"].contains(name) || MTMathAtomFactory.fontStyleWithName(name) != nil || MTMathAtomFactory.accent(withName: name) != nil
                    if takesOne, MTMathAtomFactory.atom(forLatexSymbol: name) == nil { push(.arguments(1)) } else { filled() }
                }
            default:
                if MTMathAtomFactory.atom(forCharacter: c) != nil { filled() }
            }
            out += String(s[from..<i])
        }
        (latex, depth, isBroken) = (out, most, broken)
    }
}

extension MathDepth {
    /// For the tests: short random patterns, each repeated 12 times, that the typesetter reads as nested deeper than `depth` says (or that stop it).
    /// (A table without \begin adds a few that do not grow.) `read`: how many it could read at all.
    static func undercounted(patterns count: Int, seed start: UInt64 = 11) -> (read: Int, found: [String]) {
        let bits = ["x", "1", " ", "'", "~", "é", "^", "_", "{", "}", "[", "]", "(", "&", #"\\"#, #"\sqrt"#, #"\sqrt["#, #"\frac"#, #"\binom"#, #"\vec"#, #"\overline"#, #"\mathbf"#, #"\text"#, #"\color{#ff0000}"#, #"\left("#, #"\left"#, "。", #"\right"#, #"\left\{"#, #"\left."#, #"\right)"#, #"\right\}"#,
                    #"\over"#, #"\choose"#, #"\begin{matrix}"#, #"\end{matrix}"#, #"\begin{cases}"#, #"\end{cases}"#, #"\sum"#, #"\limits"#, #"\textstyle"#, #"\,"#, #"\alpha"#]
        // Something to close what a pattern leaves open: the typesetter gives nothing back for half an equation.
        let ends = ["", "x", "}", "]", #"\right)"#, #"\end{matrix}"#, "x}", "x]", #"x\right)"#, "]x", "}}", #"}\right)"#]
        var seed = start, read = 0, found: [String] = []
        func next(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
        for _ in 0..<count {
            let pattern = (0..<(1 + next(5))).map { _ in bits[next(bits.count)] }.joined()
            for end in ends {
                let safe = MathDepth(String(repeating: pattern, count: 12) + String(repeating: end, count: 12))
                guard !safe.isBroken else { continue }
                var error: NSError?
                guard let list = MTMathListBuilder.build(fromString: safe.latex, error: &error), error == nil else { continue }
                read += 1
                if levels(list) > safe.depth + 5 { found.append("\(pattern) … \(end)  \(levels(list)) > \(safe.depth)"); break }
            }
        }
        return (read, found)
    }

    /// How many lists stand inside each other in what the typesetter read.
    private static func levels(_ list: MTMathList) -> Int {
        list.atoms.map { atom -> Int in
            var inner = [atom.superScript, atom.subScript]
            switch atom {
            case let a as MTFraction: inner += [a.numerator, a.denominator]
            case let a as MTRadical: inner += [a.radicand, a.degree]
            case let a as MTInner: inner.append(a.innerList)
            case let a as MTAccent: inner.append(a.innerList)
            case let a as MTOverLine: inner.append(a.innerList)
            case let a as MTUnderLine: inner.append(a.innerList)
            case let a as MTMathColor: inner.append(a.innerList)
            case let a as MTMathTable: inner += a.cells.flatMap { $0 }
            default: break
            }
            return inner.compactMap { $0 }.map { 1 + levels($0) }.max() ?? 0
        }.max() ?? 0
    }
}
