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

    private static let frames: Set<String> = ["mathclap", "displaylimits", "protect", "normalfont", "rmfamily", "sffamily", "ttfamily", "mdseries", "upshape", "unboldmath", "boldmath", "scriptsize", "footnotesize", "LARGE", "Huge", "nonscript", "null", "ignorespaces", "nopagebreak", "newline", "par", "smallskip", "medskip", "bigskip"]
    /// Does this command only place or style what follows? Then it may go without a word when an equation is shown as words.
    static func isSilent(_ command: String) -> Bool { frames.contains(command) || quiet.contains(command) || MTMathAtomFactory.fontStyleWithName(command) != nil }
    private static let quiet: Set<String> = ["left", "right", "middle", "big", "Big", "bigg", "Bigg", "bigl", "Bigl", "biggl", "Biggl", "bigr", "Bigr", "biggr", "Biggr", "bigm", "Bigm", "biggm", "Biggm", "displaystyle", "textstyle", "scriptstyle", "scriptscriptstyle", "limits", "nolimits",
                                             "mbox", "hbox", "textnormal", "textup", "textmd", "textsc", "textsl", "emph", "operatorname", "ce", "cee", "pu", "unit", "si", "SI", "num", "qty", "dfrac", "tfrac", "cfrac", "boldsymbol", "pmb", "symbf", "mathscr", "symcal", "boxed", "fbox", "ensuremath", "mathop", "mathbin", "mathrel", "mathord", "mathopen", "mathclose", "mathpunct", "mathinner", "mathstrut", "smash", "bbox", "strut", "tag",
                                             "phantom", "hphantom", "vphantom", "nonumber", "notag", "hline", "hfill", "allowbreak", "nobreak", "noindent", "centering", "relax", "large", "Large", "small", "normalsize", "tiny", "huge", "label", "llap", "rlap", "clap", "mathllap", "mathrlap", "bold", "bf", "it", "sf", "tt", "em", "Bbb", "mathbbm", "mathds", "undrawable", "substack"]
    /// Functions the typesetter has no name for.
    private static let functions: Set<String> = ["cosec", "arcosec", "arccoth", "arcoth", "Res", "diag", "Span", "sign", "supp", "id", "Hom", "End", "Aut", "ord", "adj", "Tr", "rot", "Prob", "Log", "Ln", "sech", "csch", "cosech", "arsinh", "arcosh", "artanh", "arsech", "arcsinh", "arccosh", "arctanh", "arccot", "arcsec", "arccsc", "arccosec", "sgn", "erf", "lcm", "Var", "Cov", "Corr", "cis", "Arg", "tr", "rank"]

    /// The sign a command stands for, for an equation that can only be shown as words. Nil: it is not a sign.
    static func plain(_ command: String) -> String? {
        _ = taught
        let other = ["implies": "⟹", "impliedby": "⟸", "dots": "…", "dotsc": "…", "dotsb": "⋯", "lvert": "|", "rvert": "|", "lVert": "‖", "rVert": "‖", "celsius": "°C", "degreeCelsius": "°C", "grad": "∇", "laplacian": "∇²", "enspace": " ", "enskip": " ", "space": " ", "thinspace": " ", "quad": " ", "qquad": " "]
        if let sign = other[command] ?? arrows[command] { return sign }
        guard let atom = MTMathAtomFactory.atom(forLatexSymbol: command), !(atom is MTMathStyle) else { return nil }
        return atom.nucleus.replacingOccurrences(of: String(wide), with: "")
    }

    // MARK: - Signs

    /// Adds them once. (`MathRender.render` holds a lock around this and around the typesetting.)
    private static let taught: Void = {
        for (name, sign, kind) in signs { teach(name, atom(sign, kind)) }
        for (name, sign, limits) in large { teach(name, MTMathAtomFactory.operatorWithName(solid(sign), limits: limits)) }
    }()

    /// Adds one sign. A sign that already had a name keeps it for when it is typed as itself: → must not become the last long arrow made.
    private static func teach(_ name: String, _ atom: MTMathAtom) {
        let before = MTMathAtomFactory.latexSymbolName(for: atom)
        MTMathAtomFactory.add(latexSymbol: name, value: atom)
        if let before, before != name, let first = MTMathAtomFactory.atom(forLatexSymbol: before) { MTMathAtomFactory.add(latexSymbol: before, value: first) }
    }

    /// A large sign of one character comes from the maths font, or it is a gap. One that font lacks is written as a text.
    private static func solid(_ text: String) -> String { text.count == 1 && !text.allSatisfy(drawable) ? text + String(wide) : text }

    /// An atom of this kind. (The typesetter only gives out its own ones, so one of those gets another sign.)
    private static func atom(_ sign: String, _ kind: Kind) -> MTMathAtom {
        let like: String = switch kind {
        case .relation: "neq"
        case .binaryOperator: "pm"
        case .variable where sign.allSatisfy(slants): "pi"
        case .open: "lceil"
        case .close: "rceil"
        case .punctuation: "colon"
        default: "infty"
        }
        let atom = MTMathAtomFactory.atom(forLatexSymbol: like)!
        atom.nucleus = sign
        return atom
    }

    /// A command of our own for any text: a sign without a name, or a word that behaves as an operator (Var, argmax).
    private static func own(_ text: String, operator limits: Bool? = nil, kind: Kind = .ordinary) -> String {
        let name = "zz" + (limits == nil ? "s" : limits! ? "l" : "o") + text.unicodeScalars.map { letters(Int($0.value)) }.joined(separator: "z")
        if made.insert(name).inserted { teach(name, limits.map { MTMathAtomFactory.operatorWithName(solid(text), limits: $0) } ?? atom(text, kind)) }
        return "\\" + name
    }
    private static var made: Set<String> = []
    /// A number in letters (a…p), since a command can't hold digits.
    private static func letters(_ n: Int) -> String { String(n, radix: 16).unicodeScalars.map { String(Character(UnicodeScalar(UInt8($0.value) + ($0.value < 58 ? 49 : 10)))) }.joined() }

    /// A mark over a whole group, as a command that already holds the group: the typesetter knows a dozen marks, and takes no more.
    /// It can't be seen from outside how deep such a command goes, so it may only hold something shallow.
    private static func over(_ mark: String, _ inner: String) -> String {
        let key = mark + inner
        if let name = marked[key] { return "\\" + name + " " }
        let levels = MathDepth(inner).depth + marked.values.filter { inner.contains("\\" + $0) }.compactMap { deep[$0] }.reduce(0, max) + 1
        guard levels <= 12, let list = read(inner).list, !list.atoms.isEmpty, let atom = MTMathAtomFactory.accent(withName: "hat") else { return "\\undrawable " }
        _ = own(mark) // the mark itself, typed, stays the mark
        atom.nucleus = mark
        atom.innerList = list
        // The names go round: one equation can't use as many, and none is needed after its equation is drawn.
        let name = "zza" + letters(next + 4096)
        next = (next + 1) % 1000
        if let old = marked.first(where: { $0.value == name })?.key { marked[old] = nil }
        (marked[key], deep[name]) = (name, levels)
        teach(name, atom)
        return "\\" + name + " "
    }
    private static var marked: [String: String] = [:], deep: [String: Int] = [:], next = 0

    /// Signs typed as themselves that are written some other way in LaTeX.
    private static let typed: [Character: String] = [
        "−": "-", "–": "-", "‑": "-", "’": "'", "′": "'", "″": "''", "\u{00A0}": "\\ ", "\u{2009}": "\\,", "\u{202F}": "\\,", "\u{200B}": "", "\u{2061}": "", "\u{2062}": "",
        "½": "\\frac{1}{2}", "¼": "\\frac{1}{4}", "¾": "\\frac{3}{4}", "⅓": "\\frac{1}{3}", "⅔": "\\frac{2}{3}", "⅛": "\\frac{1}{8}", "µ": "{\\mu}", "·": "{\\cdot}", "⋅": "{\\cdot}", "…": "{\\ldots}", "⋯": "{\\cdots}", "∗": "*", "∕": "/", "⁄": "/",
        "⟨": "\\langle ", "⟩": "\\rangle ", "∣": "|", "‖": "\\|", "∥": "{\\parallel}", "⊥": "{\\perp}", "⟂": "{\\perp}", "∑": "\\sum ", "∏": "\\prod ", "∫": "\\int ", "∮": "\\oint ", "∬": "\\iint ", "≔": "{\\coloneqq}", "ϕ": "{\\phi}", "φ": "{\\varphi}", "ε": "{\\varepsilon}", "ϵ": "{\\epsilon}",
        "⇝": "{\\rightsquigarrow}", "↝": "{\\rightsquigarrow}", "ᵝ": "^{\\beta}", "ᵞ": "^{\\gamma}", "ᵟ": "^{\\delta}", "ᶿ": "^{\\theta}", "ᵠ": "^{\\phi}", "ᵡ": "^{\\chi}", "ᵦ": "_{\\beta}", "ᵧ": "_{\\gamma}", "ᵨ": "_{\\rho}", "ᵩ": "_{\\phi}", "ᵪ": "_{\\chi}", "\u{2003}": "\\quad ", "‴": "'''", "⁗": "''''",
        "“": "\"", "”": "\"", "‘": "'", "ﬁ": "fi", "⟹": "{\\Longrightarrow}", "⟺": "{\\Longleftrightarrow}", "⇒": "{\\Rightarrow}", "⇔": "{\\Leftrightarrow}",
    ]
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
        case "\\lbrack": return "["
        case "\\rbrack": return "]"
        case "\\lparen": return "("
        case "\\rparen": return ")"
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
            } else if let degree = ["√": "", "∛": "[3]", "∜": "[4]"][c] {
                i += 1
                var under = group("(", ")") ?? ""
                if under.isEmpty { while i < s.count, s[i].isNumber && s[i].isASCII || (under.isEmpty && s[i].isLetter) { under.append(s[i]); i += 1 } }
                out += "\\sqrt" + degree + (under.isEmpty ? "{\\ }" : "{" + part(under) + "}")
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
                    case "&": out += Self.own("&") + " "
                    case "'", "`", "^", "\"", "=", ".": out += "\\" + ["'": "acute", "`": "grave", "^": "hat", "\"": "ddot", "=": "bar", ".": "dot"][next]! + "{" + part(argument()) + "}" // as in words: \'e
                    case "/", "-", "@", "(", ")", "[", "]", "\t": break // only a place, or a fence
                    case let x where !"{}$#%_| ,;!".contains(x): out.append(x)
                    default: out += "\\" + String(next)
                    }
                } else {
                    if i < s.count, s[i] == "*", ["operatorname", "tag", "hspace", "dv", "pdv", "odv", "abs", "norm", "ev", "mel"].contains(name) { i += 1 }
                    let piece = command(name)
                    // The typesetter leaves no room between a + and a coloured part.
                    if piece.hasPrefix("\\color{"), out.range(of: #"[=+\-<>]\s*$"#, options: .regularExpression) != nil { out += "\\;" }
                    out += piece
                }
            } else if c == "%" || c == "#" {
                out += "\\" + String(c)
                i += 1
            } else if c == "$" { // money. Else a fence round maths, which is maths already.
                i += 1
                if i < s.count, s[i].isASCII, s[i].isNumber, s.filter({ $0 == "$" }).count % 2 == 1 || s.first != "$" { out += "\\$" }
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
        let scalars = c.unicodeScalars, first = scalars.first!
        if scalars.count == 1 {
            let atom = Self.atom(String(c), .ordinary)
            if let name = MTMathAtomFactory.latexSymbolName(for: atom), name.allSatisfy({ $0.isASCII && $0.isLetter }) { return "{\\\(name)}" }
            if ("А"..."я").contains(c) { return String(c) } // the typesetter knows these
            if first.properties.isWhitespace { return "\\ " }
            if first.properties.isVariationSelector || first.properties.generalCategory == .format { return "" } // no ink of its own: an invisible times, a joiner
            // ⅕, ⅚: a fraction with numbers of its own.
            let halves = String(c).decomposedStringWithCompatibilityMapping.components(separatedBy: "⁄")
            if halves.count == 2, !halves[0].isEmpty { return halves[1].isEmpty ? "1/" : "\\frac{\(halves[0])}{\(halves[1])}" }
            if Self.drawable(c) { return "{\(Self.own(String(c)))}" }
        }
        // ŷ, ẋ, a⃗: a letter and its marks. A variation sign (✓ as a picture or as a letter) is none.
        let apart = String(c).decomposedStringWithCanonicalMapping.unicodeScalars.filter { !$0.properties.isVariationSelector }
        if apart.count > 1, let letter = apart.first {
            var out = letter.isASCII ? String(letter) : sign(Character(letter))
            for mark in apart.dropFirst() {
                if mark == "\u{338}" { // struck through
                    let name = out.trimmingCharacters(in: CharacterSet(charactersIn: "{}"))
                    out = Self.negated[name].map { "{" + $0 + "}" } ?? "\\text{ not }" + out
                } else if let known = MTMathAtomFactory.accentValueToName[String(Character(mark))] { out = "\\\(known){\(out)}" } else if Self.drawable(Character(mark)) { out = Self.over(String(Character(mark)), out) } else { return "\\undrawable " }
            }
            return "{\(out)}"
        }
        if apart.count == 1, scalars.count > 1 { return apart.first!.properties.isEmojiPresentation ? "\\undrawable " : sign(Character(apart.first!)) }
        // One that only a font of the system has. If none is right (Chinese, an emoji): an unknown command, so that the whole equation is shown as words instead.
        return Self.borrowed(c) ? "{\(Self.own(String(c)))}" : "\\undrawable "
    }

    /// Words inside an equation. `kept`: the typesetter keeps their spaces.
    private func words(_ text: String, kept: Bool) -> String {
        var out = "", skip = false
        for c in text {
            if skip {
                skip = false
                if c == "&" { out += "{\(Self.own("&"))}"; continue }
                if c.isASCII { out += "\\" + String(c); continue }
            }
            switch c {
            case "\\": skip = true
            case "$": break // a fence. (\$ is money.)
            case "%", "#", "_": out += "\\" + String(c)
            case "&": out += "{\(Self.own("&"))}"
            case "^": out += "{\(Self.own("^"))}"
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
                                  "\\implies": "\\nRightarrow ", "\\Longrightarrow": "\\nRightarrow ", "\\iff": "\\nLeftrightarrow ", "\\Leftrightarrow": "\\nLeftrightarrow ", "\\Longleftrightarrow": "\\nLeftrightarrow ", "\\leftarrow": "\\nleftarrow ", "\\gets": "\\nleftarrow ",
                                  "\\prec": "\\nprec ", "\\succ": "\\nsucc ", "\\preceq": "\\npreceq ", "\\succeq": "\\nsucceq ", "\\preccurlyeq": "\\npreceq ", "\\succcurlyeq": "\\nsucceq ", "\\vdash": "\\nvdash ", "\\vDash": "\\nvDash ", "\\models": "\\nvDash ", "\\Vdash": "\\nVdash ", "\\leqslant": "\\nleqslant ", "\\geqslant": "\\ngeqslant ",
                                  "\\lesssim": "\\nlesssim ", "\\gtrsim": "\\ngtrsim ", "\\leftrightarrow": "\\nleftrightarrow ", "\\Leftarrow": "\\nLeftarrow ", "\\triangleleft": "\\ntriangleleft ", "\\triangleright": "\\ntriangleright ", "\\trianglelefteq": "\\ntrianglelefteq ", "\\trianglerighteq": "\\ntrianglerighteq "]
    private static let arrows = ["xrightarrow": "⟶", "xleftarrow": "⟵", "xleftrightarrow": "⟷", "xRightarrow": "⟹", "xLeftarrow": "⟸", "xrightleftharpoons": "⇌", "xmapsto": "⟼", "xLeftrightarrow": "⟺", "xhookrightarrow": "↪", "xhookleftarrow": "↩", "xtwoheadrightarrow": "↠", "xtwoheadleftarrow": "↞", "xrightharpoonup": "⇀", "xrightharpoondown": "⇁", "xleftharpoonup": "↼", "xleftharpoondown": "↽", "xleftrightharpoons": "⇋", "xrightleftarrows": "⇄", "xtofrom": "⇄", "xlongequal": "="]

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
        case "left", "right":
            let sign = bracket(), plain = sign.trimmingCharacters(in: .whitespaces)
            // One that can't grow (⟦, ⌜) stands beside a bracket that isn't there.
            if sign.count == 1 ? !sign.allSatisfy(\.isASCII) : plain.count > 2 && MTMathAtomFactory.boundary(forDelimiter: String(plain.dropFirst())) == nil && MTMathAtomFactory.atom(forLatexSymbol: String(plain.dropFirst())) != nil {
                let own = part(plain)
                return name == "left" ? "\\left." + own + " " : own + "\\right."
            }
            return "\\" + name + sign
        case "middle": return bracket()
        case "big", "Big", "bigg", "Bigg", "bigl", "Bigl", "biggl", "Biggl", "bigr", "Bigr", "biggr", "Biggr", "bigm", "Bigm", "biggm", "Biggm": return bracket()
        case "not":
            let next = argument()
            // One without a struck-out sign of its own says "not" in words: it must never read as the opposite.
            return next.isEmpty ? "" : Self.negated[next] ?? "\\text{ not }" + part(next)
        case let name where Self.functions.contains(name): return Self.own(name, operator: false) + " "
        case "dddot", "ddddot": return stacked(above: name == "dddot" ? "..." : "....", on: argument())
        case "overset", "stackrel":
            let above = argument(), base = argument()
            // An arc or an arrow over letters lies over all of them.
            if let mark = Self.lying[above.trimmingCharacters(in: .whitespaces)], base.contains(where: \.isLetter), !base.contains("\\") { return Self.over(mark, part(base)) }
            return stacked(above: above, on: base)
        case "underset":
            let below = argument()
            return stacked(below: below, on: argument())
        case "overunderset", "underoverset":
            let first = argument(), second = argument()
            return stacked(above: name == "overunderset" ? first : second, below: name == "overunderset" ? second : first, on: argument())
        case let mark where Self.marks[mark] != nil: return Self.over(Self.marks[mark]!, part(argument()))
        case let mark where Self.under[mark] != nil: return stacked(below: Self.under[mark]!, on: argument(), whole: true)
        case "Overrightarrow": return stacked(above: "\\Longrightarrow", on: argument(), whole: true)
        case "underbar": return "\\underline{" + part(argument()) + "}"
        case "varinjlim": return stacked(below: "⟶", on: "lim", upright: true)
        case "varprojlim": return stacked(below: "⟵", on: "lim", upright: true)
        case "varliminf": return "\\underline{" + Self.own("lim", operator: false) + "}"
        case "varlimsup": return "\\overline{" + Self.own("lim", operator: false) + "}"
        case let arrow where Self.arrows[arrow] != nil:
            let below = group("[", "]")
            return long(Self.arrows[arrow]!, above: part(argument()), below: below.map { part($0) } ?? "")
        case "overbrace", "overbracket": return "\\overline{" + part(argument()) + "}"
        case "underbrace", "underbracket": return "\\underline{" + part(argument()) + "}"
        case "cancel", "bcancel", "xcancel", "sout": return "\\color{#8A857C}{" + part(argument()) + "}" // no strike in the typesetter: greyed out
        case "cancelto":
            let to = part(argument())
            return "\\color{#8A857C}{" + part(argument()) + "}^{" + to + "}"
        case "mathstrut": return ""
        case "boxed", "fbox", "ensuremath", "mathop", "mathbin", "mathrel", "mathord", "mathopen", "mathclose", "mathpunct", "mathinner", "smash", "bbox", "llap", "rlap", "clap", "mathllap", "mathrlap", "framebox", "makebox":
            while group("[", "]") != nil {}
            return "{" + part(argument()) + "}"
        case "raisebox", "scalebox", "htmlClass", "htmlId", "htmlStyle", "htmlData", "cssId", "class", "style":
            _ = argument()
            while group("[", "]") != nil {}
            return "{" + part(argument()) + "}"
        case "resizebox", "fcolorbox":
            (_, _) = (argument(), argument())
            return "{" + part(argument()) + "}"
        case "enclose": // a circle or a box is only a frame, but a line through it says something
            let kind = argument()
            if kind.contains("strike") { return "\\color{#8A857C}{" + part(argument()) + "}" }
            return ["circle", "box", "roundedbox"].contains(kind) ? "{" + part(argument()) + "}" : "\\undrawable "
        case "href": _ = argument(); return "{" + part(argument()) + "}"
        case "url", "path": return "\\text{" + words(argument(), kept: true) + "}"
        case "phantom", "hphantom", "vphantom":
            _ = argument()
            return name == "vphantom" ? "" : "\\quad "
        case "hspace", "vspace", "kern", "hskip", "mkern", "mskip", "mspace":
            if group() == nil { while i < s.count, s[i].isASCII, s[i].isNumber || "-. ".contains(s[i]) { i += 1 }; for unit in ["mu", "em", "ex", "pt", "px", "cm", "mm"] where s[i...].starts(with: Array(unit)) { i += 2; break } } // \kern3mu
            return "\\ "
        case "thinspace": return "\\,"
        case "negthinspace", "negmedspace", "negthickspace": return "\\!"
        case "enspace", "enskip", "space", "nobreakspace", "medspace", "thickspace": return "\\ "
        case "label", "ref", "eqref":
            _ = argument()
            return ""
        case "nonumber", "notag", "hline", "limits" where name != "limits", "hfill", "allowbreak", "nobreak", "noindent", "centering", "strut", "toprule", "midrule", "bottomrule", "hdashline", "relax", "large", "Large", "small", "normalsize", "tiny", "huge": return ""
        case "cline", "cdashline", "cmidrule":
            _ = argument()
            return ""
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
        case "bf", "rm", "it", "sf", "tt", "cal", "frak", "mit", "Bbb", "bold", "mathbbm", "mathds", "mathbfit", "bfseries", "itshape", "em", "textsc", "textsl":
            let full = ["cal": "mathcal", "frak": "mathfrak", "Bbb": "mathbb", "bold": "mathbf", "mathbbm": "mathbb", "mathds": "mathbb", "mathbfit": "bm", "mit": "mathit", "bfseries": "mathbf", "itshape": "mathit", "em": "mathit"][name] ?? "math" + name
            if name.hasPrefix("text") { return "\\text{" + words(argument(), kept: true) + "}" }
            // {\bf x y}: the old way goes on to the end of the group.
            return "\\" + full + "{" + part(group() ?? (["Bbb", "bold", "mathbbm", "mathds", "mathbfit"].contains(name) ? argument() : restOfGroup())) + "}"
        case "mathrm", "mathbf", "mathit", "mathsf", "mathtt", "mathcal", "mathbb", "mathfrak", "bm":
            // \mathrm{m s^{-1}}: spaces between units stay, as people expect to see them.
            guard let g = group() else { return "\\" + name + " " }
            let inside = part(g)
            return "\\" + name + "{" + (name == "mathrm" ? inside.replacingOccurrences(of: #"(?<=[A-Za-z0-9}]) +(?=[A-Za-z])"#, with: "\\\\,", options: .regularExpression) : inside) + "}"
        default:
            if let made = helper(name) { return made }
            return "\\" + name + (i < s.count && s[i].isLetter ? " " : "")
        }
    }

    /// A mark that \overset can lay over letters.
    private static let lying = ["\\frown": "⏜", "⌢": "⏜", "⏜": "⏜", "\\smallfrown": "⏜", "\\rightarrow": "\u{20D7}", "\\to": "\u{20D7}", "\\longrightarrow": "\u{20D7}", "→": "\u{20D7}", "\\leftarrow": "\u{20D6}", "←": "\u{20D6}", "\\leftrightarrow": "\u{20E1}", "↔": "\u{20E1}"]

    /// Commands of the packages for physics, chemistry and numbers, and a few that stand for a small construction. Nil: none of them.
    private mutating func helper(_ name: String) -> String? {
        func pair(_ open: String, _ inside: String, _ close: String) -> String { "\\left" + open + inside + "\\right" + close + " " }
        let a = "\\langle ", z = "\\rangle "
        switch name {
        // Quantum mechanics
        case "abs", "absolutevalue": return pair("|", part(argument()), "|")
        case "norm": return pair("\\|", part(argument()), "\\|")
        case "ket", "Ket": return pair("|", part(argument()), z)
        case "bra", "Bra": return pair(a, part(argument()), "|")
        case "braket", "Braket", "ip", "innerproduct":
            let first = part(argument())
            return pair(a, first + (group().map { "|" + part($0) } ?? (name.lowercased() == "braket" ? "" : "|" + first)), z)
        case "ketbra", "op", "outerproduct", "dyad":
            let first = part(argument()), second = group().map { part($0) } ?? first
            return pair("|", first, z) + pair(a, second, "|")
        case "ev", "expval", "expectationvalue":
            let inside = part(argument())
            return pair(a, group().map { let state = part($0); return state + "|" + inside + "|" + state } ?? inside, z)
        case "mel", "matrixel", "matrixelement": return pair(a, part(argument()) + "|" + part(argument()) + "|" + part(argument()), z)
        case "comm", "commutator": return pair("[", part(argument()) + "," + part(argument()), "]")
        case "acomm", "anticommutator", "pb", "poissonbracket": return pair("\\{", part(argument()) + "," + part(argument()), "\\}")
        case "order": return "\\mathcal{O}" + pair("(", part(argument()), ")")
        case "eval", "evaluated": return pair(".", part(argument()), "|")
        case "set", "Set": return pair("\\{", part(argument()), "\\}")
        // Derivatives and vectors
        case "dd", "differential":
            let n = group("[", "]").map { "^{" + part($0) + "}" } ?? ""
            return "\\mathrm{d}" + n + "{" + part(argument()) + "}"
        case "dv", "derivative", "odv", "pdv", "pderivative", "partialderivative", "fdv", "functionalderivative":
            let d = name.hasPrefix("p") ? "\\partial " : name.hasPrefix("f") ? "\\delta " : "\\mathrm{d}"
            let n = group("[", "]").map { "^{" + part($0) + "}" }, first = part(argument())
            guard let second = group().map({ part($0) }) else { return "\\frac{" + d + (n ?? "") + "}{" + d + first + (n ?? "") + "}" }
            if name.hasPrefix("p"), n == nil, let third = group().map({ part($0) }) { return "\\frac{" + d + "^{2}" + first + "}{" + d + second + d + third + "}" }
            return "\\frac{" + d + (n ?? "") + first + "}{" + d + second + (n ?? "") + "}"
        case "va", "vectorarrow": return "\\vec{\\mathbf{" + part(argument()) + "}}"
        case "vb", "vectorbold": return "\\mathbf{" + part(argument()) + "}"
        case "vu", "vectorunit": return "\\hat{\\mathbf{" + part(argument()) + "}}"
        case "grad", "gradient": return "\\nabla "
        case "curl": return "\\nabla\\times "
        case "divergence": return "\\nabla\\cdot "
        case "laplacian": return "\\nabla^{2}"
        // Numbers with units
        case "celsius", "degreeCelsius", "textcelsius": return "{}^{\\circ}\\mathrm{C}"
        case "SIrange", "qtyrange", "numrange":
            _ = group("[", "]")
            let from = number(argument()), to = number(argument())
            return from + "\\text{ to }" + to + (name == "numrange" ? "" : "\\," + unit(argument()))
        // Constructions
        case "genfrac":
            let open = argument(), close = argument(), rule = argument(), _ = argument(), top = part(argument()), bottom = part(argument())
            let bare = rule.hasPrefix("0")
            if bare, open == "(", close == ")" { return "\\binom{" + top + "}{" + bottom + "}" }
            let inside = bare ? "{" + top + " \\atop " + bottom + "}" : "\\frac{" + top + "}{" + bottom + "}"
            return open.isEmpty && close.isEmpty ? inside : pair(open.isEmpty ? "." : open + " ", inside, close.isEmpty ? "." : close + " ")
        case "prescript": return "{}^{" + part(argument()) + "}_{" + part(argument()) + "}" + part(argument())
        case "sideset":
            let before = part(argument()), behind = part(argument()), sign = argument()
            return "{}" + before + part(sign) + (["\\sum", "\\prod"].contains(sign) ? "\\nolimits" : "") + behind
        case "tensor", "indices":
            let base = name == "tensor" ? part(argument()) : ""
            var inner = MathFix(argument(), display: display, depth: depth + 1), out = "{" + base + "}"
            guard inner.depth <= Self.deepest else { return "\\undrawable " }
            while inner.i < inner.s.count { // each index in a place of its own
                let c = inner.s[inner.i]
                if c == "^" || c == "_" { inner.i += 1; out += "{}" + String(c) + "{" + inner.part(inner.argument()) + "}" } else { out += inner.part(inner.argument()) }
            }
            return out
        case "root":
            let rest = String(s[i...])
            guard let of = rest.range(of: "\\of") else { return nil }
            i += rest.distance(from: rest.startIndex, to: of.upperBound)
            let degree = String(rest[..<of.lowerBound]).trimmingCharacters(in: CharacterSet(charactersIn: "{} "))
            return "\\sqrt[" + part(degree) + "]{" + part(argument()) + "}"
        case "rule":
            _ = group("[", "]")
            let wide = argument(), high = argument()
            return wide.hasPrefix("0") || high.hasPrefix("0") ? "" : Self.own("—") + " "
        case "LaTeX", "TeX", "KaTeX", "MathJax": return "\\text{" + name + "}"
        case "verb":
            if i < s.count, s[i] == "*" { i += 1 }
            guard i < s.count, let end = s[(i + 1)...].firstIndex(of: s[i]) else { return "\\undrawable " }
            defer { i = end + 1 }
            return "\\text{" + String(s[(i + 1)..<end]).map { "\\{}^~$".contains($0) ? "{" + Self.own(String($0)) + "}" : words(String($0), kept: true) }.joined() + "}"
        case "char", "symbol":
            let text = group() ?? { var n = ""; while i < s.count, s[i].isASCII, s[i].isNumber || s[i].isUppercase && n.hasPrefix("\"") || n.isEmpty && "\"'`".contains(s[i]) || n == "`" { n.append(s[i]); i += 1 }; return n }()
            let code = text.hasPrefix("`") ? text.dropFirst().unicodeScalars.first?.value : text.hasPrefix("\"") ? UInt32(text.dropFirst(), radix: 16) : text.hasPrefix("'") ? UInt32(text.dropFirst(), radix: 8) : UInt32(text)
            guard let code, code > 32, code != 127, let c = UnicodeScalar(code) else { return "\\undrawable " }
            return c.isASCII ? "{" + Self.own(String(Character(c))) + "}" : sign(Character(c))
        case "chemfig": // a chain of letters and bonds; a ring or a branch needs a drawing
            let text = argument().replacingOccurrences(of: "~", with: "#")
            return text.range(of: #"^[A-Za-z0-9_=#\-]+$"#, options: .regularExpression) != nil ? chemistry(text.replacingOccurrences(of: "_", with: "")) : "\\undrawable "
        case "bond":
            let kind = argument()
            return ["-": "\\text{\\texthyphen}", "1": "\\text{\\texthyphen}", "=": "=", "2": "=", "#": "\\equiv ", "3": "\\equiv ", "->": "\\rightarrow ", "<-": "\\leftarrow "][kind] ?? (kind.contains("~") || kind.contains(".") ? "\\cdots " : "\\undrawable ")
        default: return nil
        }
    }

    /// A sign with something over or under it, when the sign can carry it; else the small part goes to the side.
    /// `whole`: at the side it would say something else (an arrow under AB), so then the equation is shown as words.
    private mutating func stacked(above: String = "", below: String = "", on base: String, whole: Bool = false, upright: Bool = false) -> String {
        let a = above.isEmpty ? "" : "^{" + part(above) + "}", b = below.isEmpty ? "" : "_{" + part(below) + "}"
        let sign: String? = upright ? base : base.count == 1 ? base : base.hasPrefix("\\") ? MTMathAtomFactory.atom(forLatexSymbol: String(base.dropFirst())).flatMap { $0 is MTLargeOperator ? nil : $0.nucleus } : nil
        // A letter in a box of its own, so that the signs around it keep their distance (an arrow or an = has its own).
        let isLetter = upright || (base.count == 1 ? base.first!.isLetter || base.first!.isNumber : [.variable, .ordinary].contains(MTMathAtomFactory.atom(forLatexSymbol: String(base.dropFirst()))?.type))
        if let sign, !sign.isEmpty, isLetter { return boxed(upright ? sign : Self.slanted(sign), a + b) }
        if let sign, !sign.isEmpty { return styled(Self.own(sign, operator: true) + a + b) }
        if base.hasPrefix("\\"), base.dropFirst().allSatisfy(\.isLetter) { return styled(part(base) + a + b) } // \max, \sum: they have limits themselves
        let inside = part(base)
        if let flat = Self.flat(inside) { return boxed(flat, a + b) }
        return whole ? "\\undrawable " : "{" + inside + "}" + a + b
    }

    private func boxed(_ text: String, _ limits: String) -> String { "\\left.\\displaystyle " + Self.own(text, operator: true) + limits + "\\right. " }

    /// Letters and plain signs in a row (AB, x+y) as one text, which can carry something over all of it. Nil: there is more to it.
    private static func flat(_ latex: String) -> String? {
        if let word = latex.range(of: #"^\\(mathrm|text)\{[A-Za-z0-9 ]+\}$"#, options: .regularExpression).map({ _ in latex.drop { $0 != "{" }.dropFirst().dropLast() }) { return String(word) }
        guard latex.range(of: #"\\(math|text|bm|color)"#, options: .regularExpression) == nil, let list = read(latex).list, list.atoms.count > 1 else { return nil }
        var out = ""
        for atom in list.atoms {
            guard atom.superScript == nil, atom.subScript == nil else { return nil }
            switch atom.type {
            case .variable, .number, .ordinary, .open, .close: out += slanted(atom.nucleus)
            case .binaryOperator, .relation: out += " " + atom.nucleus + " "
            case .punctuation: out += atom.nucleus + " "
            default: return nil
            }
        }
        return out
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
