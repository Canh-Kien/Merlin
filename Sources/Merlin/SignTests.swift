import AppKit
import SwiftMath

/// No sign of an equation is ever left out in silence, and none stops the app: each one is drawn, or the equation says it in words.
extension FeatureTests {
    static func signChecks(_ check: (String, Bool) -> Void) {
        let begin = Date()
        /// Every sign in what the typesetter read, in order.
        func signs(_ list: MTMathList?) -> String {
            (list?.atoms ?? []).map { atom -> String in
                let inside: String = switch atom {
                case let a as MTFraction: a.leftDelimiter + signs(a.numerator) + signs(a.denominator) + a.rightDelimiter
                case let a as MTRadical: "√" + signs(a.degree) + signs(a.radicand)
                case let a as MTInner: (a.leftBoundary?.nucleus ?? "") + signs(a.innerList) + (a.rightBoundary?.nucleus ?? "")
                case let a as MTAccent: signs(a.innerList) + a.nucleus
                case let a as MTOverLine: signs(a.innerList)
                case let a as MTUnderLine: signs(a.innerList)
                case let a as MTMathColor: signs(a.innerList)
                case let a as MTMathTable: a.cells.flatMap { $0 }.map { signs($0) }.joined()
                default: atom.nucleus
                }
                return inside + signs(atom.superScript) + signs(atom.subScript)
            }.joined()
        }
        func ink(_ image: NSImage?) -> Bool {
            guard let image, let map = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: max(1, Int(image.size.width)), pixelsHigh: max(1, Int(image.size.height)), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return false }
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: map)
            image.draw(in: NSRect(origin: .zero, size: image.size))
            guard let bytes = map.bitmapData else { return false }
            return stride(from: 3, to: map.bytesPerRow * map.pixelsHigh, by: 4).contains { bytes[$0] > 40 }
        }
        var tried = 0
        /// Drawn: what the typesetter got holds the sign, and no command went in as a word. Else the words have to hold it (or its name).
        func fate(_ latex: String, holds sign: String?, name: String? = nil, display: Bool = false) -> String? {
            tried += 1
            let image = MathRender.render(latex, size: 15, display: display, dark: true).image
            guard image != nil else {
                let words = MathRender.fallbackText(latex)
                return [sign, name].compactMap { $0 }.contains(where: words.contains) ? nil : "\(latex) → words: \(words)"
            }
            let read = MathFix.read(MathRender.prepared(latex, display: display).latex)
            guard read.unknown.isEmpty else { return "\(latex) → the words \(read.unknown)" }
            let got = signs(read.list)
            if let sign, got.range(of: sign, options: .literal) == nil { return "\(latex) → \(got), without \(sign)" }
            return sign == nil && !ink(image) ? "\(latex) → no ink" : nil
        }
        func report(_ what: String, _ lost: [String]) { check("signs: \(what) (\(lost.isEmpty ? "all" : "\(lost.count) lost: " + lost.prefix(12).joined(separator: " | ")))", lost.isEmpty) }

        // The one that stopped the app, wherever it stands.
        report("a letter the typesetter can't slant doesn't stop the app", [#"x + \digamma"#, "ϝ", #"\mathbf{\digamma}"#, #"\mathcal{\digamma ϝ}"#, #"\text{ϝ}"#, #"\hat{\digamma}"#, #"\sum_\digamma^{ϝ}"#, #"\overset{a}{\digamma}"#, #"\arc{\digamma}"#].compactMap { fate($0, holds: "ϝ") })
        // All that were once left out: with ink, and not as the word for it.
        report("the \(once.count) that were once left out", once.filter { !blank.contains($0) }.compactMap { fate($0, holds: nil) })
        report("the ones without ink of their own stay quiet", blank.filter { MathRender.fallbackText($0).contains("\\") || MathRender.render("x" + $0 + " y", size: 15, display: false, dark: true).image == nil })
        // Every sign the app knows, by its command, in both kinds of line.
        report("each command draws its own sign", MathFix.signs.compactMap { fate("a \\\($0.0) b", holds: $0.1, name: $0.1, display: true) } + MathFix.large.compactMap { fate("\\\($0.0)_a^b x", holds: $0.1, name: $0.1) })
        report("the typesetter's own", MTMathAtomFactory.textToLatexSymbolName.filter { !$0.value.hasPrefix("zz") && $0.value.allSatisfy(\.isLetter) && $0.key != " " && $0.value != "surd" }.compactMap { fate("a \\\($0.value) b", holds: $0.key) }
               + MTMathAtomFactory.accents.compactMap { fate("\\\($0.key){x}", holds: $0.value) } + MTMathAtomFactory.aliases.keys.filter { $0.count > 1 }.compactMap { fate("a \\\($0) b", holds: nil) })
        // Typed as themselves. (Some have another form in maths: ∗ is *, ½ is a fraction. Then ink is enough.)
        let ranges: [ClosedRange<UInt32>] = [0xA1...0x17F, 0x370...0x3FF, 0x401...0x45F, 0x1D2C...0x1D6A, 0x1E00...0x1E99, 0x2010...0x205F, 0x2070...0x209C, 0x20A0...0x20BF, 0x2100...0x22FF, 0x2308...0x230B, 0x25A0...0x26FF, 0x2701...0x27BF, 0x27C0...0x27FF, 0x2A00...0x2AFF, 0x1D400...0x1D7FF]
        let typed = ranges.flatMap { $0 }.compactMap(UnicodeScalar.init).filter { u in
            switch u.properties.generalCategory { case .unassigned, .control, .format, .spaceSeparator, .lineSeparator, .paragraphSeparator, .privateUse: false; default: true }
        }
        let worded = typed.filter { MathRender.render(String($0), size: 15, display: false, dark: true).image == nil }
        print("     shown as words: \(String(String.UnicodeScalarView(worded)))")
        report("\(typed.count) typed signs, \(worded.count) of them as words", typed.compactMap { u in
            guard fate("a \(u) b", holds: String(u)) != nil else { return nil }
            let left = MathRender.render(String(u), size: 15, display: false, dark: true).image
            return ink(left) ? nil : "\(u) U+\(String(u.value, radix: 16))"
        })
        for (typed, wanted) in [("ŷ", "y\u{302}"), ("ẋ", "x\u{307}"), ("ẍ", "x\u{308}"), ("a\u{20D7}", "a\u{20D7}"), ("Aᵀ", "AT"), ("∛x", "√3x"), ("⅕", "15"), ("✔\u{FE0E}", "✔"), (#"\overset{\frown}{AB}"#, "AB⏜"), (#"\arc{AB}"#, "AB⏜"), (#"\ket{\psi}"#, "|ψ\u{232A}"), (#"\braket{a|b}"#, "\u{2329}a|b\u{232A}"),
                                (#"\norm{x}"#, "‖x‖"), (#"\pdv{f}{x}{y}"#, "𝜕2f𝜕x𝜕y"), (#"\dv[2]{y}{x}"#, "d2ydx2"), (#"20\degreeCelsius"#, "20∘C"), (#"\left\llbracket x \right\rrbracket"#, "⟦x⟧"), (#"R\&D"#, "R&D"), (#"\text{R&D}"#, "R&D"), (#"x\'e"#, "xe\u{301}"), (#"\left\lparen x \right\rparen"#, "(x)"),
                                (#"\tensor{T}{^a_b}"#, "Tab"), (#"\prescript{14}{6}{C}"#, "146C"), (#"a \not\prec b"#, "a⊀b"), (#"{\bf x y} z"#, "xyz"), ("→", "→"), (#"\xrightarrow{k} → \overset{a}{→}"#, "→")] {
            let read = MathFix.read(MathRender.prepared(typed).latex), got = signs(read.list).replacingOccurrences(of: String(MathFix.wide), with: "")
            let same = got.contains(wanted) && read.unknown.isEmpty
            check("signs: \(typed) is \(wanted)\(same ? "" : ", got \(got) \(read.unknown)")", same)
        }
        // Every letter in every alphabet.
        let letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.".map(String.init) + ["ϝ", "Ϝ", "ϰ", "ς", "ϕ", "ϑ", "ϱ", "ϖ", "ϵ", "Σ", "ω", "é", "ß", "Ж", "ı", "ℏ"]
        report("every letter in every alphabet", ["mathnormal", "mathrm", "mathbf", "mathcal", "mathscr", "mathtt", "mathit", "mathsf", "mathfrak", "mathbb", "bm", "boldsymbol", "text", "textbf", "textit", "rm", "bf", "cal"].flatMap { style in letters.map { "\\\(style){\($0)}" } }.compactMap { fate($0, holds: nil) })
        // What can't be drawn is said, by its sign or its name.
        func words(_ latex: String) -> String { MathRender.render(latex, size: 15, display: false, dark: true).image == nil ? MathRender.fallbackText(latex) : "drawn" }
        for (latex, said) in [(#"价 \succsim \mystery{x}{y} + \hat{z}"#, ["价", "≿", "mystery(x)(y)", "z\u{302}"]), (#"价 = \arc{AB} + \pdv{y}{x}"#, ["arc(AB)", "pdv(y)(x)"]), (#"价 \sqrt[3]{x} \color{red}{y}"#, ["root 3 of x", "y"]), ("价 ⚡ ϝ", ["⚡", "ϝ"]), (#"\underrightarrow{\frac{a}{b}}"#, ["underrightarrow"]), (#"\enclose{longdiv}{12}"#, ["enclose", "longdiv", "12"])] {
            let got = words(latex)
            check("signs: words that name them: \(got)", said.allSatisfy(got.contains) && !got.contains("red") && !got.contains("\\"))
        }
        check("signs: a mark over a mark, deep or many, is safe", { () -> Bool in
            for n in [3, 30, 300] { _ = MathRender.render(String(repeating: #"\arc{"#, count: n) + "x" + String(repeating: "}", count: n), size: 15, display: true, dark: true) }
            for k in 0..<1100 { _ = MathRender.prepared("\\arc{x_{\(k)}}") }
            return ink(MathRender.render(#"\arc{AB} = \arc{CD} + \arc{\arc{x}}"#, size: 15, display: true, dark: true).image) && signs(MathFix.read(MathRender.prepared(#"\arc{AB} = \arc{CD}"#).latex).list) == "AB⏜=CD⏜"
        }())
        check("signs: a price inside an equation is part of it", MathRender.inlinePieces(#"so $p = \$5$ now"#) == [.text("so "), .inline(#"p = \$5"#), .text(" now")] && MathRender.inlinePieces(#"\$5 and \$6"#).count == 1)
        let took = Date().timeIntervalSince(begin)
        check("signs: \(tried) tried, enough and quickly (\(String(format: "%.1f", took)) s)", tried > 3000 && took < 40)
    }

    /// Only a distance: nothing to draw.
    private static let blank: Set<String> = [#"\enskip"#, #"\negthinspace"#]
    private static let once: [String] = #"""
        \Alpha
        \And
        \Bbbk
        \Bbb{R}
        \Beta
        \Bra{x}
        \Bumpeq
        \C
        \Cap
        \Complex
        \Cup
        \Doteq
        \Game
        \Join
        \Ket{x}
        \LaTeX
        \Lleftarrow
        \Lsh
        \N
        \Overrightarrow{AB}
        \Q
        \R
        \Rrightarrow
        \Rsh
        \SIrange{1}{2}{m}
        \Set{x|y}
        \Subset
        \Supset
        \TeX
        \Tr
        \Vdash
        \Vvdash
        \Z
        \abs{x}
        \arc{AB}
        \argmax
        \argmin
        \asterisk
        \backepsilon
        \backprime
        \backsim
        \backsimeq
        \barwedge
        \begin{array}{c}1\\\cdashline{1-1}2\end{array}
        \between
        \bigtriangledown
        \bigtriangleup
        \blacklozenge
        \blacktriangledown
        \blacktriangleleft
        \bold{x}
        \boxdot
        \boxminus
        \braket{x|y}
        \bra{x}
        \bumpeq
        \celsius
        \centerdot
        \ce{A\bond{~}B}
        \char65
        \chemfig{A-B}
        \circeq
        \circledR
        \circledS
        \circledcirc
        \circleddash
        \clubsuit
        \coloneq
        \corr
        \cov
        \curl
        \curlyvee
        \curlywedge
        \curvearrowleft
        \daleth
        \dashleftarrow
        \dashrightarrow
        \dblcolon
        \dd{x}
        \degreeCelsius
        \derivative{y}{x}
        \diagdown
        \diagup
        \diamondsuit
        \divideontimes
        \doteqdot
        \doublebarwedge
        \doublecup
        \downdownarrows
        \downharpoonleft
        \downharpoonright
        \dv{x}
        \dv{y}{x}
        \empty
        \enclose{circle}{x}
        \enskip
        \eqcirc
        \eqqcolon
        \eqslantgtr
        \eqslantless
        \ev{x}
        \fallingdotseq
        \fcolorbox{red}{blue}{x}
        \female
        \frown
        \genfrac{(}{)}{0pt}{}{n}{r}
        \gimel
        \gneq
        \gneqq
        \grad
        \grad{x}
        \gtrless
        \hdots
        \heartsuit
        \href{a}{x}
        \hslash
        \htmlClass{a}{x}
        \iddots
        \idotsint
        \iiiint
        \infin
        \injlim
        \intop
        \ip{x}{y}
        \isin
        \it{x}
        \ket{x}
        \lBrace\
        \ldotp
        \leftarrowtail
        \leftleftarrows
        \leftrightsquigarrow
        \leftthreetimes
        \lesseqgtr
        \lessgtr
        \lhd
        \lightning
        \llap{x}
        \llbracket\
        \llcorner
        \lmoustache
        \lneq
        \lneqq
        \looparrowleft
        \looparrowright
        \lrcorner
        \male
        \maltese
        \mathbbm{1}
        \mathclose{x}
        \mathellipsis
        \mathinner{x}
        \mathllap{x}
        \mathopen{x}
        \mathpunct{x}
        \mathring{a}
        \mathrlap{x}
        \multimap
        \nLeftarrow
        \natnums
        \negthinspace
        \ngeqslant
        \nleftrightarrow
        \nleqslant
        \norm{x}
        \nprec
        \nshortmid
        \nsucc
        \ntriangleleft
        \nvDash
        \nvdash
        \odv{y}{x}
        \ohm
        \oiiint
        \overarc{AB}
        \overgroup{AB}
        \overleftarrow{AB}
        \overleftrightarrow{AB}
        \overparen{AB}
        \overrightharpoon{AB}
        \overset{\frown}{AB}
        \owns
        \pdv[2]{y}{x}
        \pdv{y}{x}
        \permil
        \perthousand
        \pitchfork
        \plim
        \preccurlyeq
        \precsim
        \prescript{14}{6}{C}
        \projlim
        \raisebox{1pt}{x}
        \reals
        \rhd
        \rightarrowtail
        \rightrightarrows
        \risingdotseq
        \rlap{x}
        \rmoustache
        \root3\of{x}
        \rule{1em}{1pt}
        \set{x|y}
        \sf{x}
        \shortmid
        \shortparallel
        \sideset{_a^b}{_c^d}\sum
        \smallint
        \smile
        \spadesuit
        \subseteqq
        \subsetneqq
        \succcurlyeq
        \succsim
        \supseteqq
        \supsetneqq
        \tensor{T}{^a_b}
        \textasciitilde
        \textbackslash
        \textdegree
        \texteuro
        \textmu
        \textsc{abc}
        \texttrademark
        \thetasym
        \thickapprox
        \thicksim
        \triangleleft
        \trianglelefteq
        \triangleright
        \trianglerighteq
        \tt{x}
        \twoheadleftarrow
        \underbar{X}
        \undergroup{AB}
        \underleftarrow{AB}
        \underparen{AB}
        \underrightarrow{AB}
        \unlhd
        \unrhd
        \upharpoonleft
        \upuparrows
        \url{x}
        \utilde{ab}
        \var
        \varDelta
        \varGamma
        \varLambda
        \varOmega
        \varinjlim
        \varliminf
        \varlimsup
        \varpropto
        \varsubsetneq
        \vartriangle
        \vartriangleleft
        \va{x}
        \vb{x}
        \vcentcolon=
        \veebar
        \verb|x|
        \vu{x}
        \widecheck{ab}
        \wideparen{AB}
        \xLeftrightarrow{k}
        \xhookrightarrow{k}
        """#.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
}
