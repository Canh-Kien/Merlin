import CoreText
import Foundation
import SwiftMath

/// The signs `MathFix` teaches the typesetter, and the last look at an equation before the typesetter gets it.
extension MathFix {
    typealias Kind = MTMathAtomType

    // MARK: - Tables

    /// Commands the typesetter doesn't have, with the sign for each. (`.variable` is only for letters it can slant, see `slants`.)
    static let signs: [(String, String, Kind)] = [
        // Letters
        ("varsigma", "ς", .variable), ("varkappa", "ϰ", .variable), ("digamma", "ϝ", .ordinary), ("Digamma", "Ϝ", .ordinary), ("thetasym", "ϑ", .ordinary),
        ("Alpha", "Α", .variable), ("Beta", "Β", .variable), ("Epsilon", "Ε", .variable), ("Zeta", "Ζ", .variable), ("Eta", "Η", .variable), ("Iota", "Ι", .variable), ("Kappa", "Κ", .variable), ("Mu", "Μ", .variable),
        ("Nu", "Ν", .variable), ("Omicron", "Ο", .variable), ("Rho", "Ρ", .variable), ("Tau", "Τ", .variable), ("Chi", "Χ", .variable),
        ("varGamma", "𝛤", .ordinary), ("varDelta", "𝛥", .ordinary), ("varTheta", "𝛩", .ordinary), ("varLambda", "𝛬", .ordinary), ("varXi", "𝛯", .ordinary), ("varPi", "𝛱", .ordinary), ("varSigma", "𝛴", .ordinary), ("varUpsilon", "𝛶", .ordinary),
        ("varPhi", "𝛷", .ordinary), ("varPsi", "𝛹", .ordinary), ("varOmega", "𝛺", .ordinary),
        ("beth", "ℶ", .ordinary), ("gimel", "ℷ", .ordinary), ("daleth", "ℸ", .ordinary), ("eth", "ð", .ordinary), ("Finv", "Ⅎ", .ordinary), ("Game", "⅁", .ordinary), ("Bbbk", "𝕜", .ordinary), ("hslash", "ℏ", .ordinary),
        ("R", "ℝ", .ordinary), ("N", "ℕ", .ordinary), ("Z", "ℤ", .ordinary), ("Q", "ℚ", .ordinary), ("C", "ℂ", .ordinary), ("reals", "ℝ", .ordinary), ("Reals", "ℝ", .ordinary), ("natnums", "ℕ", .ordinary), ("cnums", "ℂ", .ordinary), ("Complex", "ℂ", .ordinary),
        ("i", "ı", .ordinary), ("j", "ȷ", .ordinary), ("l", "ł", .ordinary), ("L", "Ł", .ordinary),
        // Larger, smaller, equal
        ("leqslant", "⩽", .relation), ("geqslant", "⩾", .relation), ("leqq", "≦", .relation), ("geqq", "≧", .relation), ("lesssim", "≲", .relation), ("gtrsim", "≳", .relation), ("lll", "⋘", .relation), ("ggg", "⋙", .relation),
        ("lessapprox", "⪅", .relation), ("gtrapprox", "⪆", .relation), ("eqslantless", "⪕", .relation), ("eqslantgtr", "⪖", .relation), ("lessgtr", "≶", .relation), ("gtrless", "≷", .relation), ("lesseqgtr", "⋚", .relation), ("gtreqless", "⋛", .relation),
        ("lesseqqgtr", "⪋", .relation), ("gtreqqless", "⪌", .relation), ("lessdot", "⋖", .relation), ("gtrdot", "⋗", .relation), ("nless", "≮", .relation), ("ngtr", "≯", .relation), ("nleq", "≰", .relation), ("ngeq", "≱", .relation),
        ("nleqslant", "≰", .relation), ("ngeqslant", "≱", .relation), ("nleqq", "≰", .relation), ("ngeqq", "≱", .relation), ("nlesssim", "≴", .relation), ("ngtrsim", "≵", .relation), ("lneq", "⪇", .relation), ("gneq", "⪈", .relation), ("lneqq", "≨", .relation), ("gneqq", "≩", .relation),
        ("lvertneqq", "≨", .relation), ("gvertneqq", "≩", .relation), ("lnsim", "⋦", .relation), ("gnsim", "⋧", .relation), ("lnapprox", "⪉", .relation), ("gnapprox", "⪊", .relation),
        ("coloneqq", "≔", .relation), ("coloneq", "≔", .relation), ("colonequals", "≔", .relation), ("eqqcolon", "≕", .relation), ("eqcolon", "≕", .relation), ("vcentcolon", "∶", .relation), ("dblcolon", "∷", .relation), ("Coloneqq", "⩴", .relation),
        ("triangleq", "≜", .relation), ("circeq", "≗", .relation), ("eqcirc", "≖", .relation), ("bumpeq", "≏", .relation), ("Bumpeq", "≎", .relation), ("Doteq", "≑", .relation), ("doteqdot", "≑", .relation), ("fallingdotseq", "≒", .relation), ("risingdotseq", "≓", .relation),
        ("nsim", "≁", .relation), ("ncong", "≇", .relation), ("napprox", "≉", .relation), ("nequiv", "≢", .relation), ("approxeq", "≊", .relation), ("thickapprox", "≈", .relation), ("thicksim", "∼", .relation), ("backsim", "∽", .relation), ("backsimeq", "⋍", .relation), ("eqsim", "≂", .relation),
        ("varpropto", "∝", .relation),
        // Before, after
        ("preceq", "⪯", .relation), ("succeq", "⪰", .relation), ("preccurlyeq", "≼", .relation), ("succcurlyeq", "≽", .relation), ("curlyeqprec", "⋞", .relation), ("curlyeqsucc", "⋟", .relation), ("precsim", "≾", .relation), ("succsim", "≿", .relation),
        ("precapprox", "⪷", .relation), ("succapprox", "⪸", .relation), ("nprec", "⊀", .relation), ("nsucc", "⊁", .relation), ("npreceq", "⋠", .relation), ("nsucceq", "⋡", .relation), ("precnsim", "⋨", .relation), ("succnsim", "⋩", .relation),
        ("precneqq", "⪵", .relation), ("succneqq", "⪶", .relation), ("precnapprox", "⪹", .relation), ("succnapprox", "⪺", .relation),
        // Sets and logic
        ("nsubset", "⊄", .relation), ("nsupset", "⊅", .relation), ("nsubseteq", "⊈", .relation), ("nsupseteq", "⊉", .relation), ("nsubseteqq", "⊈", .relation), ("nsupseteqq", "⊉", .relation), ("subsetneq", "⊊", .relation), ("supsetneq", "⊋", .relation), ("varsubsetneq", "⊊", .relation), ("varsupsetneq", "⊋", .relation),
        // (These have a doubled line in LaTeX. The one font that has them draws them too small to read, and ⊆ says the same.)
        ("subseteqq", "⊆", .relation), ("supseteqq", "⊇", .relation), ("subsetneqq", "⊊", .relation), ("supsetneqq", "⊋", .relation), ("varsubsetneqq", "⊊", .relation), ("varsupsetneqq", "⊋", .relation), ("Subset", "⋐", .relation), ("Supset", "⋑", .relation),
        ("notni", "∌", .relation), ("owns", "∋", .relation), ("isin", "∈", .relation), ("backepsilon", "∍", .relation),
        ("vdash", "⊢", .relation), ("dashv", "⊣", .relation), ("vDash", "⊨", .relation), ("Vdash", "⊩", .relation), ("Vvdash", "⊪", .relation), ("nvdash", "⊬", .relation), ("nvDash", "⊭", .relation), ("nVdash", "⊮", .relation), ("nVDash", "⊯", .relation),
        ("therefore", "∴", .relation), ("because", "∵", .relation), ("nexists", "∄", .ordinary), ("varnothing", "∅", .ordinary), ("empty", "∅", .ordinary), ("complement", "∁", .ordinary), ("infin", "∞", .ordinary),
        // Shapes between two things
        ("nmid", "∤", .relation), ("nparallel", "∦", .relation), ("shortmid", "∣", .relation), ("shortparallel", "∥", .relation), ("nshortmid", "∤", .relation), ("nshortparallel", "∦", .relation), ("bowtie", "⋈", .relation), ("Join", "⋈", .relation), ("between", "≬", .relation), ("pitchfork", "⋔", .relation), ("multimap", "⊸", .relation),
        ("smile", "⌣", .relation), ("frown", "⌢", .relation), ("smallsmile", "⌣", .relation), ("smallfrown", "⌢", .relation),
        ("vartriangleleft", "⊲", .relation), ("vartriangleright", "⊳", .relation), ("trianglelefteq", "⊴", .relation), ("trianglerighteq", "⊵", .relation), ("ntriangleleft", "⋪", .relation), ("ntriangleright", "⋫", .relation), ("ntrianglelefteq", "⋬", .relation), ("ntrianglerighteq", "⋭", .relation),
        ("blacktriangleleft", "◀", .relation), ("blacktriangleright", "▶", .relation), ("lhd", "⊲", .binaryOperator), ("rhd", "⊳", .binaryOperator), ("unlhd", "⊴", .binaryOperator), ("unrhd", "⊵", .binaryOperator), ("triangleleft", "◁", .binaryOperator), ("triangleright", "▷", .binaryOperator),
        ("smallsetminus", "∖", .binaryOperator), ("ltimes", "⋉", .binaryOperator), ("rtimes", "⋊", .binaryOperator), ("leftthreetimes", "⋋", .binaryOperator), ("rightthreetimes", "⋌", .binaryOperator), ("divideontimes", "⋇", .binaryOperator), ("intercal", "⊺", .binaryOperator), ("dotplus", "∔", .binaryOperator),
        ("boxplus", "⊞", .binaryOperator), ("boxtimes", "⊠", .binaryOperator), ("boxminus", "⊟", .binaryOperator), ("boxdot", "⊡", .binaryOperator), ("circledast", "⊛", .binaryOperator), ("circledcirc", "⊚", .binaryOperator), ("circleddash", "⊝", .binaryOperator),
        ("barwedge", "⊼", .binaryOperator), ("veebar", "⊻", .binaryOperator), ("doublebarwedge", "⩞", .binaryOperator), ("curlyvee", "⋎", .binaryOperator), ("curlywedge", "⋏", .binaryOperator), ("Cap", "⋒", .binaryOperator), ("Cup", "⋓", .binaryOperator), ("doublecap", "⋒", .binaryOperator), ("doublecup", "⋓", .binaryOperator),
        ("diamond", "⋄", .binaryOperator), ("centerdot", "⋅", .binaryOperator), ("asterisk", "∗", .binaryOperator), ("And", "&", .relation),
        // Arrows
        ("rightleftharpoons", "⇌", .relation), ("leftrightharpoons", "⇋", .relation), ("rightleftarrows", "⇄", .relation), ("leftrightarrows", "⇆", .relation), ("rightharpoonup", "⇀", .relation), ("rightharpoondown", "⇁", .relation), ("leftharpoonup", "↼", .relation), ("leftharpoondown", "↽", .relation),
        ("upharpoonleft", "↿", .relation), ("upharpoonright", "↾", .relation), ("restriction", "↾", .relation), ("downharpoonleft", "⇃", .relation), ("downharpoonright", "⇂", .relation), ("hookrightarrow", "↪", .relation), ("hookleftarrow", "↩", .relation), ("longmapsto", "⟼", .relation), ("Longmapsto", "⟾", .relation), ("mapsfrom", "↤", .relation),
        ("nrightarrow", "↛", .relation), ("nleftarrow", "↚", .relation), ("nleftrightarrow", "↮", .relation), ("nRightarrow", "⇏", .relation), ("nLeftarrow", "⇍", .relation), ("nLeftrightarrow", "⇎", .relation), ("twoheadrightarrow", "↠", .relation), ("twoheadleftarrow", "↞", .relation), ("rightarrowtail", "↣", .relation), ("leftarrowtail", "↢", .relation),
        ("rightsquigarrow", "⇝", .relation), ("leadsto", "⇝", .relation), ("leftrightsquigarrow", "↭", .relation), ("looparrowleft", "↫", .relation), ("looparrowright", "↬", .relation), ("leftleftarrows", "⇇", .relation), ("rightrightarrows", "⇉", .relation), ("upuparrows", "⇈", .relation), ("downdownarrows", "⇊", .relation),
        ("Lleftarrow", "⇚", .relation), ("Rrightarrow", "⇛", .relation), ("dashleftarrow", "⇠", .relation), ("dashrightarrow", "⇢", .relation), ("dasharrow", "⇢", .relation), ("Lsh", "↰", .relation), ("Rsh", "↱", .relation), ("lightning", "↯", .ordinary),
        ("circlearrowleft", "↺", .ordinary), ("circlearrowright", "↻", .ordinary), ("curvearrowleft", "↶", .ordinary), ("curvearrowright", "↷", .ordinary),
        // Signs that stand alone
        ("measuredangle", "∡", .ordinary), ("sphericalangle", "∢", .ordinary), ("square", "□", .ordinary), ("Box", "□", .ordinary), ("blacksquare", "■", .ordinary), ("bigcirc", "◯", .ordinary), ("triangledown", "▽", .ordinary), ("bigtriangledown", "▽", .ordinary), ("bigtriangleup", "△", .ordinary), ("vartriangle", "△", .ordinary),
        ("blacktriangle", "▲", .ordinary), ("blacktriangledown", "▼", .ordinary), ("bigstar", "★", .ordinary), ("lozenge", "◊", .ordinary), ("Diamond", "◊", .ordinary), ("blacklozenge", "⧫", .ordinary), ("diagup", "╱", .ordinary), ("diagdown", "╲", .ordinary), ("backprime", "‵", .ordinary),
        ("clubsuit", "♣", .ordinary), ("diamondsuit", "♢", .ordinary), ("heartsuit", "♡", .ordinary), ("spadesuit", "♠", .ordinary), ("natural", "♮", .ordinary), ("sharp", "♯", .ordinary), ("flat", "♭", .ordinary), ("male", "♂", .ordinary), ("female", "♀", .ordinary), ("maltese", "✠", .ordinary), ("checkmark", "✓", .ordinary),
        ("circledR", "®", .ordinary), ("circledS", "Ⓢ", .ordinary), ("textregistered", "®", .ordinary), ("copyright", "©", .ordinary), ("textcopyright", "©", .ordinary), ("texttrademark", "™", .ordinary), ("pounds", "£", .ordinary), ("textsterling", "£", .ordinary), ("euro", "€", .ordinary), ("texteuro", "€", .ordinary), ("yen", "¥", .ordinary), ("textyen", "¥", .ordinary),
        ("surd", "√", .ordinary), ("S", "§", .ordinary), ("P", "¶", .ordinary), ("textperthousand", "‰", .ordinary), ("perthousand", "‰", .ordinary), ("permil", "‰", .ordinary), ("ohm", "Ω", .variable), ("textdegree", "°", .ordinary), ("textmu", "µ", .ordinary), ("textohm", "Ω", .variable),
        ("mathellipsis", "…", .ordinary), ("textellipsis", "…", .ordinary), ("hdots", "…", .ordinary), ("iddots", "⋰", .ordinary), ("adots", "⋰", .ordinary), ("ldotp", ".", .punctuation), ("QED", "∎", .ordinary), ("qed", "□", .ordinary),
        ("textbackslash", "\\", .ordinary), ("textasciitilde", "~", .ordinary), ("textasciicircum", "^", .ordinary), ("textunderscore", "_", .ordinary), ("textbar", "|", .ordinary), ("textless", "<", .ordinary), ("textgreater", ">", .ordinary), ("textbullet", "•", .ordinary), ("textendash", "–", .ordinary), ("textemdash", "—", .ordinary),
        ("texthyphen", "\u{2010}", .ordinary), ("textampersand", "&", .ordinary),
        // Brackets
        ("ulcorner", "⌜", .open), ("urcorner", "⌝", .close), ("llcorner", "⌞", .open), ("lrcorner", "⌟", .close), ("llbracket", "⟦", .open), ("rrbracket", "⟧", .close), ("lBrack", "⟦", .open), ("rBrack", "⟧", .close), ("lBrace", "⦃", .open), ("rBrace", "⦄", .close), ("lAngle", "⟪", .open), ("rAngle", "⟫", .close),
        ("lmoustache", "⎰", .open), ("rmoustache", "⎱", .close), ("lbrack", "[", .open), ("rbrack", "]", .close), ("lparen", "(", .open), ("rparen", ")", .close),
    ]
    /// Large signs that take limits at the side (integrals) or above and below.
    static let large: [(String, String, Bool)] = [
        ("iint", "∬", false), ("iiint", "∭", false), ("iiiint", "⨌", false), ("oiint", "∯", false), ("oiiint", "∰", false), ("intop", "∫", true), ("smallint", "∫", false), ("fint", "⨍", false), ("sqint", "⨖", false), ("idotsint", "∫⋯∫", false),
        ("bigoplus", "⨁", true), ("bigotimes", "⨂", true), ("bigodot", "⨀", true), ("biguplus", "⨄", true), ("bigsqcup", "⨆", true), ("bigsqcap", "⨅", true),
        ("bigvee", "⋁", true), ("bigwedge", "⋀", true), ("bigcup", "⋃", true), ("bigcap", "⋂", true), ("coprod", "∐", true),
        ("argmax", "arg max", true), ("argmin", "arg min", true), ("plim", "plim", true), ("injlim", "inj lim", true), ("projlim", "proj lim", true),
        ("Tr", "Tr", false), ("corr", "corr", false), ("cov", "cov", false), ("var", "var", false),
    ]

    /// Small raised and lowered letters, as they are typed.
    static let raised = Array("⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁼⁽⁾ᴬᴮᴰᴱᴳᴴᴵᴶᴷᴸᴹᴺᴼᴾᴿᵀᵁⱽᵂᵃᵇᶜᵈᵉᶠᵍʰⁱʲᵏˡᵐⁿᵒᵖʳˢᵗᵘᵛʷˣʸᶻ"), raisedPlain = Array("0123456789+-=()ABDEGHIJKLMNOPRTUVWabcdefghijklmnoprstuvwxyz")
    static let lowered = Array("₀₁₂₃₄₅₆₇₈₉₊₋₌₍₎ₐₑₒₓₕₖₗₘₙₚₛₜᵢⱼᵣᵤᵥ"), loweredPlain = Array("0123456789+-=()aeoxhklmnpstijruv")

    /// A mark over a whole group: ⏜ grows with it. (hat, vec and so on are the typesetter's own.)
    static let marks: [String: String] = [
        "arc": "⏜", "overarc": "⏜", "overparen": "⏜", "wideparen": "⏜", "overgroup": "⏠", "mathring": "\u{030A}", "widecheck": "\u{030C}", "overleftarrow": "\u{20D6}", "overleftrightarrow": "\u{20E1}", "overrightharpoon": "\u{20D1}", "overleftharpoon": "\u{20D0}",
    ]
    /// A sign under a word or a letter.
    static let under: [String: String] = ["underparen": "⌣", "undergroup": "⌣", "underleftarrow": "⟵", "underrightarrow": "⟶", "underleftrightarrow": "⟷", "utilde": "∼"]

    // MARK: - Glyphs

    /// Can the maths font draw it? The large signs, the stretching brackets and the marks over letters come from that font only.
    static func drawable(_ c: Character) -> Bool {
        let units = Array(String(c).utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        return CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count)
    }
    /// From the typesetter, not by its name: that is only known once the first equation is drawn.
    private static let font = MathFont.latinModernFont.ctFont(withSize: 12)

    /// A sign that a font of the system draws in a line of maths. Not for words in another script (Chinese), nor for colour pictures.
    static func borrowed(_ c: Character) -> Bool {
        if let known = lent[c] { return known }
        let ok: Bool = {
            guard c.unicodeScalars.count == 1, let u = c.unicodeScalars.first, u.value < 0x2E80 || (0x1D400...0x1D7FF).contains(u.value), !u.properties.isEmojiPresentation else { return false }
            switch u.properties.generalCategory {
            case .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol, .letterNumber, .otherNumber, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation, .finalPunctuation, .otherPunctuation, .connectorPunctuation: break
            case .uppercaseLetter, .lowercaseLetter, .modifierLetter, .otherLetter, .titlecaseLetter: guard u.value < 0x530 || (0x1D00...0x214F).contains(u.value) || u.value >= 0x1D400 else { return false }
            default: return false
            }
            let text = String(c), other = CTFontCreateForString(font, text as CFString, CFRange(location: 0, length: text.utf16.count)), name = CTFontCopyPostScriptName(other) as String
            var units = Array(text.utf16), glyphs = [CGGlyph](repeating: 0, count: units.count)
            return !name.contains("LastResort") && !name.contains("Emoji") && CTFontGetGlyphsForCharacters(other, &units, &glyphs, units.count) && glyphs[0] != 0
        }()
        lent[c] = ok
        return ok
    }
    private static var lent: [Character: Bool] = [:]

    // MARK: - Before the typesetter

    /// The letters the typesetter can slant, embolden and so on. Any other one in a `.variable` stops the whole app: it raises an
    /// exception that Swift can't catch.
    static func slants(_ c: Character) -> Bool {
        guard c.unicodeScalars.count == 1, let u = c.unicodeScalars.first?.value else { return false }
        return switch u {
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2E, 0x391...0x3A9, 0x3B1...0x3C9, 0x3F5, 0x3D1, 0x3F0, 0x3D5, 0x3F1, 0x3D6: true
        default: false
        }
    }

    /// Can the typesetter draw all of this, with a real glyph for every sign? It leaves a gap for one it has no glyph for, and stops
    /// the app at some others, so it never gets such an equation. (Whoever asks has checked the depth, see `MathDepth`.)
    static func holds(_ list: MTMathList?) -> Bool {
        guard let list else { return false }
        return list.atoms.allSatisfy { atom in
            for script in [atom.superScript, atom.subScript] where script != nil { guard holds(script) else { return false } }
            switch atom {
            case let a as MTFraction: return holds(a.numerator) && holds(a.denominator) && (a.leftDelimiter + a.rightDelimiter).allSatisfy(drawable)
            case let a as MTRadical: return holds(a.radicand) && (a.degree == nil || holds(a.degree))
            case let a as MTInner: return holds(a.innerList) && [a.leftBoundary, a.rightBoundary].allSatisfy { ($0?.nucleus ?? "").allSatisfy(drawable) }
            case let a as MTAccent: return holds(a.innerList) && a.nucleus.allSatisfy(drawable)
            case let a as MTOverLine: return holds(a.innerList)
            case let a as MTUnderLine: return holds(a.innerList)
            case let a as MTMathColor: return holds(a.innerList)
            case let a as MTMathTable: return a.cells.allSatisfy { $0.allSatisfy { holds($0) } }
            case is MTMathTextColor, is MTMathColorbox: return false // MathFix never writes these: the typesetter counts on what stands inside
            case is MTMathSpace, is MTMathStyle: return true
            case is MTLargeOperator where atom.nucleus.count == 1: return atom.nucleus.allSatisfy(drawable)
            default: break
            }
            switch atom.type {
            case .variable, .number: return atom.nucleus.allSatisfy(slants)
            case .boundary: return false
            default: return atom.nucleus.allSatisfy { $0 == " " || $0 == wide || drawable($0) || borrowed($0) }
            }
        }
    }

    /// No width and no ink. After a sign, it makes a text of it: that is drawn with the fonts of the system, too.
    static let wide: Character = "\u{200B}"

    struct Reading {
        /// The equation as the typesetter can take it, or nil: it has to be shown as words.
        var latex: String?
        var list: MTMathList?
        /// The commands it doesn't know, whose names now stand in the equation as words.
        var unknown: [String] = []
    }

    /// Prepared LaTeX, read the way the typesetter does. One command it doesn't know doesn't spoil the rest.
    static func read(_ prepared: String) -> Reading {
        var out = Reading(), tried = prepared
        for _ in 0..<12 {
            let depth = MathDepth(tried)
            guard depth.isSafe else { return out }
            tried = depth.latex
            var error: NSError?
            let list = MTMathListBuilder.build(fromString: tried, error: &error)
            if let why = error?.localizedDescription, why.hasPrefix(invalid), !why.hasSuffix("undrawable"), why.count > invalid.count {
                let name = String(why.dropFirst(invalid.count))
                out.unknown.append(name)
                tried = without(name, in: tried)
                continue
            }
            if error == nil, let list, holds(list) { (out.latex, out.list) = (tried, list) }
            return out
        }
        return out
    }
    private static let invalid = "Invalid command \\"
}
