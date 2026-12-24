import CoreText
import Foundation
import SwiftMath

/// LaTeX as models write it → LaTeX the typesetter can draw.
///
/// The typesetter gives up on a whole equation when it meets one command it doesn't know, and it leaves out every sign that
/// isn't plain ASCII without a word: `x ≥ 3` came out as "x 3". So signs become commands here, missing commands are taught
/// (`signs`), and constructions it lacks are written another way.
struct MathFix {
    /// The equation, and what follows it as plain text (a ✓, an equation number).
    static func prepare(_ latex: String, display: Bool = true) -> (latex: String, after: String) {
        _ = taught
        guard latex.utf8.count <= longest else { return ("\\undrawable ", "") }
        var fix = MathFix(latex, display: display)
        let out = fix.rewrite()
        return (out.trimmingCharacters(in: .whitespaces), fix.after)
    }

    /// An answer is not to be trusted: something longer, or nested deeper, than any real equation is shown as words.
    private static let longest = 6000, deepest = 24

    /// The equation without a command the typesetter refused, so that the rest can still be drawn. One that only places or
    /// frames its text goes. Any other may carry the meaning (\cosec{x}), so its name stays in the equation as a word.
    static func without(_ command: String, in latex: String) -> String {
        let name = NSRegularExpression.escapedPattern(for: command)
        if frames.contains(command) { return latex.replacingOccurrences(of: #"\\"# + name + #"\*?(?![A-Za-z])"#, with: "", options: .regularExpression) }
        return latex.replacingOccurrences(of: #"\\"# + name + #"\*?(?![A-Za-z])(?=\s*\{)"#, with: "\\\\mathrm{\(command)}\\\\,", options: .regularExpression)
            .replacingOccurrences(of: #"\\"# + name + #"(?![A-Za-z])"#, with: "\\\\mathrm{\(command)}", options: .regularExpression)
    }

    private static let frames: Set<String> = ["mathclap", "mathllap", "mathrlap", "clap", "llap", "rlap", "displaylimits", "raisebox", "framebox", "makebox", "resizebox", "scalebox", "mathinner", "mathchoice", "textsc", "textsl", "underbar", "protect", "bf", "it", "sf", "tt", "em", "normalfont", "bfseries", "itshape"]
    /// Functions the typesetter has no name for.
    private static let functions: Set<String> = ["cosec", "sech", "csch", "cosech", "arsinh", "arcosh", "artanh", "arsech", "arcsinh", "arccosh", "arctanh", "arccot", "arcsec", "arccsc", "arccosec", "sgn", "erf", "lcm", "Var", "Cov", "Corr", "cis", "Arg", "tr", "rank"]

    /// The sign a command stands for, for an equation that can only be shown as words. Nil: it is not a sign.
    static func plain(_ command: String) -> String? {
        _ = taught
        return MTMathAtomFactory.atom(forLatexSymbol: command).map(\.nucleus)
    }

    // MARK: - Signs

    private typealias Kind = MTMathAtomType
    /// Commands the typesetter doesn't have, with the sign for each.
    private static let signs: [(String, String, Kind)] = [
        ("varsigma", "ς", .variable), ("varkappa", "ϰ", .variable), ("digamma", "ϝ", .variable),
        ("leqslant", "⩽", .relation), ("geqslant", "⩾", .relation), ("leqq", "≦", .relation), ("geqq", "≧", .relation), ("lesssim", "≲", .relation), ("gtrsim", "≳", .relation), ("lll", "⋘", .relation), ("ggg", "⋙", .relation),
        ("coloneqq", "≔", .relation), ("triangleq", "≜", .relation), ("nmid", "∤", .relation), ("nparallel", "∦", .relation), ("nsim", "≁", .relation), ("ncong", "≇", .relation), ("napprox", "≉", .relation), ("nequiv", "≢", .relation),
        ("nless", "≮", .relation), ("ngtr", "≯", .relation), ("nleq", "≰", .relation), ("ngeq", "≱", .relation), ("preceq", "⪯", .relation), ("succeq", "⪰", .relation), ("approxeq", "≊", .relation), ("bowtie", "⋈", .relation),
        ("nsubset", "⊄", .relation), ("nsupset", "⊅", .relation), ("nsubseteq", "⊈", .relation), ("nsupseteq", "⊉", .relation), ("subsetneq", "⊊", .relation), ("supsetneq", "⊋", .relation), ("notni", "∌", .relation),
        ("vdash", "⊢", .relation), ("dashv", "⊣", .relation), ("vDash", "⊨", .relation), ("therefore", "∴", .relation), ("because", "∵", .relation),
        ("rightleftharpoons", "⇌", .relation), ("leftrightharpoons", "⇋", .relation), ("rightleftarrows", "⇄", .relation), ("leftrightarrows", "⇆", .relation), ("rightharpoonup", "⇀", .relation), ("rightharpoondown", "⇁", .relation),
        ("leftharpoonup", "↼", .relation), ("leftharpoondown", "↽", .relation), ("hookrightarrow", "↪", .relation), ("hookleftarrow", "↩", .relation), ("longmapsto", "⟼", .relation), ("nrightarrow", "↛", .relation), ("nleftarrow", "↚", .relation),
        ("nRightarrow", "⇏", .relation), ("nLeftrightarrow", "⇎", .relation), ("twoheadrightarrow", "↠", .relation), ("rightsquigarrow", "⇝", .relation), ("leadsto", "⇝", .relation), ("upharpoonright", "↾", .relation),
        ("circlearrowleft", "↺", .ordinary), ("circlearrowright", "↻", .ordinary), ("curvearrowright", "↷", .ordinary),
        ("nexists", "∄", .ordinary), ("varnothing", "∅", .ordinary), ("complement", "∁", .ordinary), ("measuredangle", "∡", .ordinary), ("sphericalangle", "∢", .ordinary), ("square", "□", .ordinary), ("Box", "□", .ordinary), ("blacksquare", "■", .ordinary),
        ("bigcirc", "◯", .ordinary), ("triangledown", "▽", .ordinary), ("blacktriangle", "▲", .ordinary), ("bigstar", "★", .ordinary), ("lozenge", "◊", .ordinary), ("Diamond", "◊", .ordinary), ("diamond", "⋄", .binaryOperator),
        ("surd", "√", .ordinary), ("S", "§", .ordinary), ("P", "¶", .ordinary), ("copyright", "©", .ordinary), ("pounds", "£", .ordinary), ("euro", "€", .ordinary), ("yen", "¥", .ordinary), ("textregistered", "®", .ordinary), ("checkmark", "✓", .ordinary),
        ("textperthousand", "‰", .ordinary), ("beth", "ℶ", .ordinary), ("eth", "ð", .ordinary), ("Finv", "Ⅎ", .ordinary), ("natural", "♮", .ordinary), ("sharp", "♯", .ordinary), ("flat", "♭", .ordinary),
        ("smallsetminus", "∖", .binaryOperator), ("ltimes", "⋉", .binaryOperator), ("rtimes", "⋊", .binaryOperator), ("boxplus", "⊞", .binaryOperator), ("boxtimes", "⊠", .binaryOperator), ("circledast", "⊛", .binaryOperator), ("intercal", "⊺", .binaryOperator), ("dotplus", "∔", .binaryOperator),
        ("ulcorner", "⌜", .open), ("urcorner", "⌝", .close),
        ("texthyphen", "\u{2010}", .ordinary),
    ]
    /// Large signs that take limits at the side (integrals) or above and below.
    private static let large: [(String, String, Bool)] = [
        ("iint", "∬", false), ("iiint", "∭", false), ("oiint", "∯", false), ("bigoplus", "⨁", true), ("bigotimes", "⨂", true), ("bigodot", "⨀", true), ("biguplus", "⨄", true), ("bigsqcup", "⨆", true),
        ("bigvee", "⋁", true), ("bigwedge", "⋀", true), ("bigcup", "⋃", true), ("bigcap", "⋂", true), ("coprod", "∐", true),
    ]

    /// Adds them once. (`MathRender.render` holds a lock around this and around the typesetting.)
    private static let taught: Void = {
        for (name, sign, kind) in signs { MTMathAtomFactory.add(latexSymbol: name, value: atom(sign, kind)) }
        for (name, sign, limits) in large { MTMathAtomFactory.add(latexSymbol: name, value: MTMathAtomFactory.operatorWithName(sign, limits: limits)) }
    }()

    /// An atom of this kind. (The typesetter only gives out its own ones, so one of those gets another sign.)
    private static func atom(_ sign: String, _ kind: Kind) -> MTMathAtom {
        let like: String = switch kind {
        case .relation: "neq"
        case .binaryOperator: "pm"
        case .variable: "pi"
        case .open: "lceil"
        case .close: "rceil"
        default: "infty"
        }
        let atom = MTMathAtomFactory.atom(forLatexSymbol: like)!
        atom.nucleus = sign
        return atom
    }

    /// A command of our own for any text: a sign without a name, or a word that behaves as an operator (Var, argmax).
    private static func own(_ text: String, operator limits: Bool? = nil, kind: Kind = .ordinary) -> String {
        let name = "zz" + (limits == nil ? "s" : limits! ? "l" : "o") + text.unicodeScalars.map { String($0.value, radix: 16).unicodeScalars.map { String(Character(UnicodeScalar(UInt8($0.value) < 58 ? UInt8($0.value) + 49 : UInt8($0.value) + 10))) }.joined() }.joined(separator: "z")
        if !made.contains(name) {
            made.insert(name)
            MTMathAtomFactory.add(latexSymbol: name, value: limits.map { MTMathAtomFactory.operatorWithName(text, limits: $0) } ?? atom(text, kind))
        }
        return "\\" + name
    }
    private static var made: Set<String> = []

    /// Signs typed as themselves that are written some other way in LaTeX.
    private static let typed: [Character: String] = [
        "−": "-", "–": "-", "‑": "-", "’": "'", "′": "'", "″": "''", "\u{00A0}": "\\ ", "\u{2009}": "\\,", "\u{202F}": "\\,", "\u{200B}": "", "\u{2061}": "", "\u{2062}": "",
        "½": "\\frac{1}{2}", "¼": "\\frac{1}{4}", "¾": "\\frac{3}{4}", "⅓": "\\frac{1}{3}", "⅔": "\\frac{2}{3}", "⅛": "\\frac{1}{8}", "µ": "{\\mu}", "·": "{\\cdot}", "⋅": "{\\cdot}", "…": "{\\ldots}", "⋯": "{\\cdots}", "∗": "*", "∕": "/", "⁄": "/",
        "⟨": "\\langle ", "⟩": "\\rangle ", "∣": "|", "‖": "\\|", "∥": "{\\parallel}", "⊥": "{\\perp}", "⟂": "{\\perp}", "∑": "\\sum ", "∏": "\\prod ", "∫": "\\int ", "∮": "\\oint ", "∬": "\\iint ", "≔": "{\\coloneqq}", "ϕ": "{\\phi}", "φ": "{\\varphi}", "ε": "{\\varepsilon}", "ϵ": "{\\epsilon}",
        "“": "\"", "”": "\"", "‘": "'", "ﬁ": "fi", "⟹": "{\\Longrightarrow}", "⟺": "{\\Longleftrightarrow}", "⇒": "{\\Rightarrow}", "⇔": "{\\Leftrightarrow}",
    ]
    private static let raised = Array("⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁼⁽⁾ⁿⁱ"), raisedPlain = Array("0123456789+-=()ni")
    private static let lowered = Array("₀₁₂₃₄₅₆₇₈₉₊₋₌₍₎ₐₑₒₓₕₖₗₘₙₚₛₜᵢⱼ"), loweredPlain = Array("0123456789+-=()aeoxhklmnpstij")

    /// Can the maths font draw it?
    private static func drawable(_ c: Character) -> Bool {
        guard let font else { return true }
        let units = Array(String(c).utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        return CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count)
    }
    private static let font: CTFont? = {
        let f = CTFontCreateWithName("LatinModernMath-Regular" as CFString, 12, nil)
        return CTFontCopyPostScriptName(f) as String == "LatinModernMath-Regular" ? f : nil
    }()

    // MARK: - Reading

    private let s: [Character]
    private var i = 0
    private let display: Bool
    private var after = ""
    private let depth: Int

    private init(_ text: String, display: Bool, depth: Int = 0) { (s, self.display, self.depth) = (Array(text), display, depth) }

    /// The same work on a part of the equation.
    private mutating func part(_ text: String) -> String {
        guard depth < Self.deepest else { return "\\undrawable " }
        var inner = MathFix(text, display: display, depth: depth + 1)
        let out = inner.rewrite()
        after += inner.after
        return out
    }

    private mutating func spaces() { while i < s.count, s[i] == " " || s[i] == "\n" { i += 1 } }

    /// What stands between this bracket and its partner. The reading position moves past it.
    private mutating func group(_ open: Character = "{", _ close: Character = "}") -> String? {
        let start = i
        spaces()
        guard i < s.count, s[i] == open else { i = start; return nil }
        var depth = 0, j = i
        while j < s.count {
            if s[j] == "\\" { j += 2; continue }
            if s[j] == open { depth += 1 } else if s[j] == close { depth -= 1; if depth == 0 { break } }
            j += 1
        }
        let inside = String(s[(i + 1)..<min(j, s.count)])
        i = min(j + 1, s.count)
        return inside
    }

    /// What is left up to the bracket, the cell border or the end of the line that closes this part. That sign stays unread.
    private mutating func restOfGroup() -> String {
        let start = i
        var depth = 0
        while i < s.count {
            let c = s[i], from = i
            i += 1
            if c == "\\" {
                switch word() {
                case "left", "begin": depth += 1
                case "right", "end": depth -= 1
                case "": if depth == 0, i < s.count, s[i] == "\\" { depth = -1 } else { i += 1 }
                default: break
                }
            } else if c == "{" { depth += 1 } else if c == "}" { depth -= 1 } else if c == "&", depth == 0 { depth = -1 }
            if depth < 0 { i = from; break }
        }
        i = min(i, s.count)
        return String(s[start..<i])
    }

    private mutating func word() -> String {
        let start = i
        while i < s.count, s[i].isASCII, s[i].isLetter { i += 1 }
        return String(s[start..<i])
    }

    /// One argument: a group, a command, or one character. As it was written.
    private mutating func argument() -> String {
        if let g = group() { return g }
        spaces()
        guard i < s.count else { return "" }
        if s[i] == "\\" {
            i += 1
            let name = word()
            if !name.isEmpty { return "\\" + name }
            guard i < s.count else { return "" }
            i += 1
            return "\\" + String(s[i - 1])
        }
        i += 1
        return String(s[i - 1])
    }

    /// A bracket after \left, \right, \big…, in the form \left takes.
    private mutating func bracket() -> String {
        let a = argument()
        switch a {
        case "\\lvert", "\\rvert", "\\vert", "∣": return "|"
        case "\\lVert", "\\rVert", "\\Vert", "‖": return "\\|"
        case "{", "}": return "\\" + a
        case "⟨": return "\\langle "
        case "⟩": return "\\rangle "
        case "⌊": return "\\lfloor "
        case "⌋": return "\\rfloor "
        case "⌈": return "\\lceil "
        case "⌉": return "\\rceil "
        default: return a.hasPrefix("\\") && a.last?.isLetter == true ? a + " " : a
        }
    }

    private mutating func rewrite() -> String {
        var out = "", script = false // the last thing written was a ^ or _ part
        while i < s.count {
            let c = s[i], afterScript = script
            script = false
            if c == "^" || c == "_" {
                // ¹⁴C after an arrow or a plus: the small numbers belong to what follows, not to the arrow.
                if !afterScript, out.range(of: Self.nothingToCarry, options: .regularExpression) != nil { out += "{}" }
                out.append(c)
                i += 1
                spaces()
                script = true
                if i < s.count, s[i].isASCII, !"{}\\^_%#~&".contains(s[i]) { out.append(s[i]); i += 1 } else if i < s.count, s[i] == "{" { out += "{" + part(group() ?? "") + "}" }
            } else if c == "√" {
                i += 1
                var under = group("(", ")") ?? ""
                if under.isEmpty { while i < s.count, s[i].isNumber && s[i].isASCII || (under.isEmpty && s[i].isLetter) { under.append(s[i]); i += 1 } }
                out += under.isEmpty ? "\\sqrt{\\ }" : "\\sqrt{" + part(under) + "}"
            } else if c == "\\" {
                i += 1
                let name = word()
                if name.isEmpty {
                    guard i < s.count else { break }
                    let next = s[i]
                    i += 1
                    switch next {
                    case ":", ">": out += "\\>"
                    case "\n": out += " "
                    case "\\":
                        out += "\\\\"
                        _ = i < s.count && s[i] == "[" ? group("[", "]") : nil // \\[4pt]: only a distance
                    case let x where !x.isASCII: out += sign(x)
                    default: out += "\\" + String(next)
                    }
                } else {
                    if i < s.count, s[i] == "*", ["operatorname", "tag", "hspace"].contains(name) { i += 1 }
                    let piece = command(name)
                    // The typesetter leaves no room between a + and a coloured part.
                    if piece.hasPrefix("\\color{"), out.range(of: #"[=+\-<>]\s*$"#, options: .regularExpression) != nil { out += "\\;" }
                    out += piece
                }
            } else if c == "%" || c == "#" {
                out += "\\" + String(c)
                i += 1
            } else if c == "~" {
                out += "\\ "
                i += 1
            } else if c.isASCII {
                out.append(c)
                i += 1
            } else if let k = Self.raised.firstIndex(of: c) {
                out += "^{" + run(Self.raised, Self.raisedPlain, k) + "}"
            } else if let k = Self.lowered.firstIndex(of: c) {
                out += "_{" + run(Self.lowered, Self.loweredPlain, k) + "}"
            } else {
                out += sign(c)
                i += 1
            }
        }
        return out
    }

    private static let nothingToCarry = #"(^|[=+\-<>(\[,&]|\\(to|gets|[A-Za-z]*(arrow|arrows|harpoons)|implies|iff|approx|equiv|q?quad|[ ,;>]))\s*$"#

    private mutating func run(_ small: [Character], _ plain: [Character], _ first: Int) -> String {
        var out = "", k: Int? = first
        while let at = k {
            out.append(plain[at])
            i += 1
            k = i < s.count ? small.firstIndex(of: s[i]) : nil
        }
        return out
    }

    /// A sign that isn't ASCII, as a command. In braces, so that nothing after it can run into the name.
    private func sign(_ c: Character) -> String {
        if let known = Self.typed[c] { return known }
        let atom = Self.atom(String(c), .ordinary)
        if let name = MTMathAtomFactory.latexSymbolName(for: atom), name.allSatisfy({ $0.isASCII && $0.isLetter }) { return "{\\\(name)}" }
        if c.unicodeScalars.count == 1, ("А"..."я").contains(c) { return String(c) } // the typesetter knows these
        // One it can't draw (Chinese, an emoji): an unknown command, so that the whole equation is shown as words instead.
        return Self.drawable(c) ? "{\(Self.own(String(c)))}" : "\\undrawable "
    }

    /// Words inside an equation. `kept`: the typesetter keeps their spaces.
    private func words(_ text: String, kept: Bool) -> String {
        var out = "", skip = false
        for c in text {
            if skip { skip = false; if c.isASCII { out += "\\" + String(c); continue } }
            switch c {
            case "\\": skip = true
            case "$": break
            case "%", "#", "&": out += "\\" + String(c)
            case "-", "‑": out += "{\\texthyphen}"
            case "–": out += "{\(Self.own("–"))}"
            case " ", "~": out += kept && c == " " ? " " : "\\ "
            case let x where !x.isASCII: out += sign(x)
            default: out.append(c)
            }
        }
        return out
    }

    // MARK: - Commands

    private static let colours = ["red": "#FF6F61", "blue": "#5FB3F9", "green": "#6CC070", "orange": "#F2A65A", "purple": "#B58CF2", "yellow": "#FFD43B", "teal": "#4FC3B5", "cyan": "#4FC3D5", "magenta": "#E27BD0", "pink": "#F29BC1", "brown": "#B98A63",
                                  "gray": "#9A958D", "grey": "#9A958D", "black": "", "white": ""]
    private static let negated = ["=": "\\neq ", "\\in": "\\notin ", "\\ni": "\\notni ", "\\subset": "\\nsubset ", "\\supset": "\\nsupset ", "\\subseteq": "\\nsubseteq ", "\\supseteq": "\\nsupseteq ", "\\equiv": "\\nequiv ", "\\approx": "\\napprox ",
                                  "\\sim": "\\nsim ", "\\cong": "\\ncong ", "<": "\\nless ", ">": "\\ngtr ", "\\leq": "\\nleq ", "\\geq": "\\ngeq ", "\\le": "\\nleq ", "\\ge": "\\ngeq ", "\\mid": "\\nmid ", "\\parallel": "\\nparallel ", "\\exists": "\\nexists ",
                                  "\\Rightarrow": "\\nRightarrow ", "\\rightarrow": "\\nrightarrow ", "\\to": "\\nrightarrow ",
                                  "\\implies": "\\nRightarrow ", "\\Longrightarrow": "\\nRightarrow ", "\\iff": "\\nLeftrightarrow ", "\\Leftrightarrow": "\\nLeftrightarrow ", "\\Longleftrightarrow": "\\nLeftrightarrow ", "\\leftarrow": "\\nleftarrow ", "\\gets": "\\nleftarrow "]
    private static let arrows = ["xrightarrow": "⟶", "xleftarrow": "⟵", "xleftrightarrow": "⟷", "xRightarrow": "⟹", "xLeftarrow": "⟸", "xrightleftharpoons": "⇌", "xmapsto": "⟼"]

    private mutating func command(_ name: String) -> String {
        switch name {
        case "text", "mbox", "textnormal", "textup", "textmd", "hbox":
            guard let g = group() else { return "\\text " }
            return "\\text{" + words(g, kept: true) + "}"
        case "textbf", "textit", "textrm", "textsf", "texttt", "emph":
            guard let g = group() else { return "" }
            return "\\" + (name == "emph" ? "textit" : name) + "{" + words(g, kept: false) + "}"
        case "ce", "cee": return chemistry(argument())
        case "pu", "unit", "si": return unit(argument())
        case "SI", "qty":
            _ = group("[", "]")
            let n = number(argument())
            return n + "\\," + unit(argument())
        case "num": return number(argument())
        case "ang": return part(argument()) + "^{\\circ}"
        case "dfrac", "tfrac", "cfrac", "sfrac", "nicefrac": return "\\frac"
        case "dbinom", "tbinom": return "\\binom"
        case "implies": return "\\Longrightarrow"
        case "impliedby": return "\\Longleftarrow"
        case "checkmark": return "\\ \\checkmark "
        case "surd": return "\\sqrt{\\ }"
        case "dots", "dotsc", "dotso": return "\\ldots"
        case "dotsb", "dotsm", "dotsi": return "\\cdots"
        case "lvert", "rvert": return "|"
        case "lVert", "rVert", "Vert": return "\\|"
        case "boldsymbol", "pmb", "symbf": return "\\mathbf"
        case "mathscr", "symcal": return "\\mathcal"
        case "overrightarrow": return "\\vec"
        case "bmod": return "\\ \\mathrm{mod}\\ "
        case "mod": return "\\quad\\mathrm{mod}\\ "
        case "pmod": return "\\ (\\mathrm{mod}\\ " + part(argument()) + ")"
        case "operatorname", "DeclareMathOperator":
            let star = i > 0 && s[i - 1] == "*"
            let plain = words(argument(), kept: true).replacingOccurrences(of: #"\\[ ,;!]|[{}]"#, with: "", options: .regularExpression)
            return Self.own(plain, operator: star) + " "
        case "left", "right": return "\\" + name + bracket()
        case "middle": return bracket()
        case "big", "Big", "bigg", "Bigg", "bigl", "Bigl", "biggl", "Biggl", "bigr", "Bigr", "biggr", "Biggr", "bigm", "Bigm", "biggm", "Biggm": return bracket()
        case "not":
            let next = argument()
            // One without a struck-out sign of its own says "not" in words: it must never read as the opposite.
            return next.isEmpty ? "" : Self.negated[next] ?? "\\text{ not }" + part(next)
        case let name where Self.functions.contains(name): return Self.own(name, operator: false) + " "
        case "dddot", "ddddot": return stacked(above: name == "dddot" ? "..." : "....", on: argument())
        case "overset", "stackrel": return stacked(above: argument(), on: argument())
        case "underset":
            let below = argument()
            return stacked(below: below, on: argument())
        case let arrow where Self.arrows[arrow] != nil:
            let below = group("[", "]")
            return long(Self.arrows[arrow]!, above: part(argument()), below: below.map { part($0) } ?? "")
        case "overbrace", "overbracket": return "\\overline{" + part(argument()) + "}"
        case "underbrace", "underbracket": return "\\underline{" + part(argument()) + "}"
        case "cancel", "bcancel", "xcancel", "sout": return "\\color{#8A857C}{" + part(argument()) + "}" // no strike in the typesetter: greyed out
        case "cancelto":
            let to = part(argument())
            return "\\color{#8A857C}{" + part(argument()) + "}^{" + to + "}"
        case "boxed", "fbox", "ensuremath", "mathop", "mathbin", "mathrel", "mathord", "mathstrut", "smash", "bbox": return "{" + part(argument()) + "}"
        case "phantom", "hphantom", "vphantom":
            _ = argument()
            return name == "vphantom" ? "" : "\\quad "
        case "hspace", "vspace", "kern", "hskip", "mkern", "mskip":
            _ = group()
            return "\\ "
        case "thinspace": return "\\,"
        case "enspace", "space", "nobreakspace", "medspace", "thickspace": return "\\ "
        case "label", "ref", "eqref":
            _ = argument()
            return ""
        case "nonumber", "notag", "hline", "limits" where name != "limits", "hfill", "allowbreak", "nobreak", "noindent", "centering", "strut", "relax", "large", "Large", "small", "normalsize", "tiny", "huge": return ""
        case "tag":
            after += " (" + argument() + ")"
            return ""
        case "color", "textcolor", "colorbox":
            let colour = argument()
            let hex = colour.hasPrefix("#") ? colour : Self.colours[colour.lowercased()] ?? ""
            spaces()
            if i < s.count, s[i] != "{", name == "color" { // from here to the end of the group, or of the table cell
                let rest = restOfGroup()
                return hex.isEmpty ? part(rest) : "\\color{\(hex)}{" + part(rest) + "}"
            }
            let inside = part(argument())
            return hex.isEmpty || name == "colorbox" ? "{" + inside + "}" : "\\color{\(hex)}{" + inside + "}"
        case "substack":
            return part(argument().replacingOccurrences(of: #"\\"#, with: ",\\ "))
        case "begin": return environment()
        case "mathrm", "mathbf", "mathit", "mathsf", "mathtt", "mathcal", "mathbb", "mathfrak", "bm":
            // \mathrm{m s^{-1}}: spaces between units stay, as people expect to see them.
            guard let g = group() else { return "\\" + name + " " }
            let inside = part(g)
            return "\\" + name + "{" + (name == "mathrm" ? inside.replacingOccurrences(of: #"(?<=[A-Za-z0-9}]) +(?=[A-Za-z])"#, with: "\\\\,", options: .regularExpression) : inside) + "}"
        default:
            return "\\" + name + (i < s.count && s[i].isLetter ? " " : "")
        }
    }

    /// A sign with something over or under it, when the sign can carry it; else the small part goes to the side.
    private mutating func stacked(above: String = "", below: String = "", on base: String) -> String {
        let a = above.isEmpty ? "" : "^{" + part(above) + "}", b = below.isEmpty ? "" : "_{" + part(below) + "}"
        let sign: String? = base.count == 1 ? base : base.hasPrefix("\\") ? MTMathAtomFactory.atom(forLatexSymbol: String(base.dropFirst())).flatMap { $0 is MTLargeOperator ? nil : $0.nucleus } : nil
        // A letter in a box of its own, so that the signs around it keep their distance (an arrow or an = has its own).
        let isLetter = base.count == 1 ? base.first!.isLetter || base.first!.isNumber : [.variable, .ordinary].contains(MTMathAtomFactory.atom(forLatexSymbol: String(base.dropFirst()))?.type)
        if let sign, !sign.isEmpty, isLetter { return "\\left.\\displaystyle " + Self.own(Self.slanted(sign), operator: true) + a + b + "\\right. " }
        if let sign, !sign.isEmpty { return styled(Self.own(sign, operator: true) + a + b) }
        if base.hasPrefix("\\"), base.dropFirst().allSatisfy(\.isLetter) { return styled(part(base) + a + b) } // \max, \sum: they have limits themselves
        return "{" + part(base) + "}" + a + b
    }

    /// A letter as maths writes it: an operator would stand it upright.
    private static func slanted(_ letter: String) -> String {
        guard letter.unicodeScalars.count == 1, let c = letter.unicodeScalars.first?.value else { return letter }
        let to: UInt32? = switch c {
        case 0x68: 0x210E // h
        case 0x41...0x5A: 0x1D434 + c - 0x41
        case 0x61...0x7A: 0x1D44E + c - 0x61
        case 0x3B1...0x3C9: 0x1D6FC + c - 0x3B1
        default: nil
        }
        return to.flatMap(UnicodeScalar.init).map { String(Character($0)) } ?? letter
    }

    private func long(_ arrow: String, above: String, below: String) -> String {
        styled(Self.own(arrow, operator: true) + (above.isEmpty ? "" : "^{\\ " + above + "\\ }") + (below.isEmpty ? "" : "_{\\ " + below + "\\ }"))
    }

    /// In a line of text, limits go to the side unless the style says otherwise.
    private func styled(_ inner: String) -> String { display ? inner + " " : "\\displaystyle " + inner + "\\textstyle " }

    private mutating func environment() -> String {
        guard var name = group() else { return "\\begin" }
        let end = "\\end{" + name + "}"
        // To its own end, over any inner ones of the same name.
        let rest = String(s[i...])
        var depth = 1, at = rest.startIndex, stop = rest.endIndex
        while depth > 0 {
            let nextEnd = rest.range(of: end, range: at..<rest.endIndex), nextBegin = rest.range(of: "\\begin{" + name + "}", range: at..<rest.endIndex)
            guard let nextEnd else { break }
            if let nextBegin, nextBegin.lowerBound < nextEnd.lowerBound { (depth, at) = (depth + 1, nextBegin.upperBound); continue }
            (depth, at, stop) = (depth - 1, nextEnd.upperBound, nextEnd.lowerBound)
        }
        var body = String(rest[..<stop])
        i += rest.distance(from: rest.startIndex, to: depth == 0 ? at : rest.endIndex)
        if name.hasSuffix("*") { name.removeLast() }
        if ["array", "tabular", "alignedat", "alignat"].contains(name) { // their columns, in braces
            var head = MathFix(body, display: display)
            _ = head.group("[", "]")
            if head.group() != nil { body = String(head.s[head.i...]) }
        }
        let whole = part(body)
        var rows = whole.components(separatedBy: "\\\\")
        if rows.count > 1, rows.last!.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { rows.removeLast() }
        let nested = body.contains("\\begin{") // its & belong to an inner table: leave them alone
        /// Not more than one & in a row.
        func pairs(_ row: String) -> String {
            let cells = Self.cells(row)
            return cells.count <= 2 ? row : cells[0] + "&" + cells[1...].joined(separator: "\\quad ")
        }
        switch name {
        case "equation", "math", "displaymath": return whole
        case "align", "aligned", "alignat", "alignedat", "split", "eqnarray", "flalign":
            if nested { return "\\begin{aligned}" + rows.joined(separator: "\\\\") + "\\end{aligned}" }
            if rows.allSatisfy({ Self.cells($0).count < 2 }) { return rows.count == 1 ? rows[0] : "\\begin{gather}" + rows.joined(separator: "\\\\") + "\\end{gather}" }
            if name == "eqnarray" { rows = rows.map { let c = Self.cells($0); return c.count == 3 ? c[0] + "&" + c[1] + c[2] : $0 } }
            return "\\begin{aligned}" + rows.map(pairs).joined(separator: "\\\\") + "\\end{aligned}"
        case "gather", "gathered", "multline": return rows.count == 1 ? rows[0] : "\\begin{gather}" + rows.map { nested ? $0 : Self.cells($0).joined() }.joined(separator: "\\\\") + "\\end{gather}"
        case "cases", "dcases", "rcases":
            if !nested { rows = rows.map(pairs) }
            if !nested, rows.allSatisfy({ Self.cells($0).count < 2 }) { rows[0] += "&" }
            return "\\begin{cases}" + rows.joined(separator: "\\\\") + "\\end{cases}"
        case "array", "tabular", "smallmatrix", "matrix": return "\\begin{matrix}" + rows.joined(separator: "\\\\") + "\\end{matrix}"
        default: return "\\begin{\(name)}" + rows.joined(separator: "\\\\") + "\\end{\(name)}"
        }
    }

    /// The cells of a table row (an & written as \& is a sign, not a border).
    private static func cells(_ row: String) -> [String] {
        var out = [""], before: Character = " "
        for c in row {
            if c == "&", before != "\\" { out.append("") } else { out[out.count - 1].append(c) }
            before = c
        }
        return out
    }

    /// 1.01e5 is 1.01 × 10⁵.
    private mutating func number(_ text: String) -> String {
        part(text.replacingOccurrences(of: #"(?<=\d)[eE]([+-]?\d+)"#, with: #"\\times 10^{$1}"#, options: .regularExpression))
    }

    /// m/s^2, \meter\per\second: upright, with small spaces.
    private func unit(_ text: String) -> String {
        let names = ["meter": "m", "metre": "m", "second": "s", "gram": "g", "kilogram": "kg", "newton": "N", "joule": "J", "watt": "W", "pascal": "Pa", "volt": "V", "ampere": "A", "ohm": "\\Omega ", "kelvin": "K", "mole": "mol", "mol": "mol", "hertz": "Hz",
                     "coulomb": "C", "tesla": "T", "liter": "L", "litre": "L", "degreeCelsius": "^{\\circ}C", "celsius": "^{\\circ}C", "percent": "\\%", "per": "/", "squared": "^{2}", "cubed": "^{3}", "degree": "^{\\circ}", "becquerel": "Bq", "gray": "Gy", "sievert": "Sv", "henry": "H", "siemens": "S", "candela": "cd", "lumen": "lm", "lux": "lx", "tonne": "t", "bar": "bar", "day": "d", "deci": "d", "pico": "p", "tera": "T", "kilo": "k", "centi": "c", "milli": "m", "micro": "\\mu ", "nano": "n", "mega": "M", "giga": "G", "electronvolt": "eV", "farad": "F", "weber": "Wb", "minute": "min", "hour": "h"]
        let prefixes: Set = ["kilo", "centi", "milli", "micro", "nano", "mega", "giga", "deci", "pico", "tera"]
        var inner = MathFix(text.replacingOccurrences(of: "−", with: "-"), display: display, depth: depth), out = ""
        var power = "" // \square and \cubic stand before the unit they belong to
        func near(_ k: Int) -> Character { inner.s.indices.contains(k) ? inner.s[k] : " " }
        func digit(_ k: Int) -> Bool { near(k).isASCII && near(k).isNumber }
        /// -1, 2, +3 from here on.
        func number() -> String? {
            guard digit(inner.i) || "+-".contains(near(inner.i)) && digit(inner.i + 1) else { return nil }
            var n = ""
            repeat { n.append(inner.s[inner.i]); inner.i += 1 } while digit(inner.i)
            return n
        }
        while inner.i < inner.s.count {
            let at = inner.i, c = inner.s[at]
            // m2, s-1: a number right behind a letter is its power.
            if near(at - 1).isASCII, near(at - 1).isLetter, let n = number() { out += "^{\(n)}"; continue }
            inner.i += 1
            if c == "\\" {
                let name = inner.word()
                switch name {
                case "":
                    let next = near(inner.i)
                    inner.i += 1
                    out += "%&#$".contains(next) ? "\\" + String(next) : "\\,"
                case "square", "cubic": power = name == "cubic" ? "^{3}" : "^{2}"
                case "tothe", "raiseto": out += "^{" + inner.part(inner.group() ?? "") + "}"
                default:
                    out += names[name] ?? "\\" + name + " "
                    if names[name] != nil, name != "per", !prefixes.contains(name) { out += power; power = "" }
                }
            } else if c == "^" {
                if let g = inner.group() { out += "^{" + inner.part(g) + "}" } else { out += number().map { "^{\($0)}" } ?? "^" }
            } else if c == "e" || c == "E", digit(at - 1), let n = number() { // 1.5e-3
                out += "\\times 10^{\(n)}"
            } else if c == ".", digit(at - 1), digit(at + 1) { out += "." } else if c == "." || c == " " || c == "~" { out += "\\," } else if c.isASCII { out.append(c) } else { out += inner.sign(c) }
        }
        return "\\mathrm{" + out + power + "}"
    }

    /// \ce{…}: chemistry as it is typed, `2H2 + O2 -> 2H2O`, `SO4^2-`, `CH3COO- + H+`.
    private mutating func chemistry(_ text: String) -> String {
        guard depth < Self.deepest else { return "\\undrawable " }
        var r = MathFix(text.trimmingCharacters(in: .whitespaces), display: display, depth: depth + 1), out = ""
        /// The last thing written can carry a small number or a charge.
        var carries = false
        /// The word just written, when it is one and not a formula: the "conc" of conc. H2SO4.
        var short = false
        func next(_ k: Int = 0) -> Character? { r.i + k < r.s.count ? r.s[r.i + k] : nil }
        func at(_ p: String) -> Bool { let a = Array(p); return r.i + a.count <= r.s.count && Array(r.s[r.i..<(r.i + a.count)]) == a }
        while let c = next() {
            let afterShort = short
            short = false
            if let (typed, arrow) = [("<=>>", "⇌"), ("<<=>", "⇌"), ("<=>", "⇌"), ("<->", "⟷"), ("->", "⟶"), ("<-", "⟵"), ("⇌", "⇌"), ("→", "⟶")].first(where: { at($0.0) }) {
                r.i += typed.count
                let above = r.group("[", "]").map { r.chemistryNote($0) } ?? "", below = r.group("[", "]").map { r.chemistryNote($0) } ?? ""
                out += long(arrow, above: above, below: below)
                carries = false
            } else if c == " " {
                r.i += 1
                carries = false
                if afterShort { out += "\\ " }
                // A lonely sign between spaces: a gas, a solid.
                if let sign = next(), sign == "^" || sign == "v", next(1) == nil || next(1) == " " { r.i += 1; out += sign == "^" ? "\\uparrow " : "\\downarrow " }
            } else if c == "^" || c == "_" {
                r.i += 1
                var small = r.group() ?? ""
                if small.isEmpty { while let d = next(), d.isNumber || d == "+" || d == "-" || (small.isEmpty && d.isLetter) { small.append(d); r.i += 1; if d == "+" || d == "-" { break } } }
                out += (carries || out.hasSuffix("}") ? "" : "{}") + String(c) + "{" + r.part(small) + "}"
            } else if c.isNumber, c.isASCII {
                var n = ""
                while let d = next(), d.isNumber || (d == "/" && !carries) || (d == "." && next(1)?.isNumber == true && !carries) { n.append(d); r.i += 1 }
                let halves = n.split(separator: "/")
                out += carries ? "_{\(n)}" : halves.count == 2 ? "\\frac{\(halves[0])}{\(halves[1])}" : n + (next()?.isLetter == true || next() == "(" ? "\\," : "")
            } else if c == "+" || c == "-" {
                r.i += 1
                let end = next() == nil || next() == " " || next() == ")" || next() == "]" || next() == "+" || next().map { ",;:/|".contains($0) } == true
                    || ["(aq)", "(s)", "(l)", "(g)"].contains(where: at) // Ag+(aq), but CH3-(CH2)4
                out += carries && end ? "^{\(c)}" : c == "-" && carries ? "\\text{\\texthyphen}" : String(c)
                carries = false
            } else if c == "." || c == "*" || c == "·" || c == "•" {
                r.i += 1
                let radical = c != "*" && (next() == nil || next() == " ")
                out += afterShort && c == "." ? "." : radical ? "^{\\bullet}" : "\\cdot "
                short = afterShort && c == "."
                carries = false
            } else if c == "#" { r.i += 1; out += "\\equiv "; carries = false } else if c == "\\" {
                r.i += 1
                out += r.command(r.word())
                carries = true
            } else if c == "$" {
                r.i += 1
                var maths = ""
                while let d = next(), d != "$" { maths.append(d); r.i += 1 }
                r.i += 1
                out += r.part(maths)
            } else if c == "{" { out += "{" + r.chemistry(r.group() ?? "") + "}"; carries = true } else if c.isLetter, c.isASCII {
                let word = r.word()
                out += "\\mathrm{" + word + "}"
                carries = true
                short = word.count > 1 && word.allSatisfy(\.isLowercase)
            } else {
                r.i += 1
                out += c.isASCII ? String(c) : r.sign(c)
                carries = c == ")" || c == "]"
            }
        }
        return out
    }

    /// Words or a formula over an arrow.
    private mutating func chemistryNote(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.contains("$") || t.contains("\\") { return part(t.replacingOccurrences(of: "$", with: "")) }
        return t.contains(where: \.isNumber) || t.allSatisfy(\.isUppercase) ? chemistry(t) : "\\text{" + words(t, kept: true) + "}"
    }
}
