import AppKit
import SwiftUI

/// Every maths and science sign an answer is likely to hold, as the chat draws it: to check by eye.
enum MathSheet {
    static let groups: [(title: String, items: [String])] = [
        ("Greek", ["\\alpha \\beta \\gamma \\delta \\epsilon \\varepsilon \\zeta \\eta", "\\theta \\vartheta \\iota \\kappa \\lambda \\mu \\nu \\xi", "\\pi \\varpi \\rho \\varrho \\sigma \\varsigma \\tau \\upsilon", "\\phi \\varphi \\chi \\psi \\omega",
                   "\\Gamma \\Delta \\Theta \\Lambda \\Xi \\Pi", "\\Sigma \\Upsilon \\Phi \\Psi \\Omega", "\\hbar \\ell \\Re \\Im \\aleph \\partial \\nabla"]),
        ("Relations", ["a = b \\neq c \\ne d", "a < b > c \\leq d \\geq e \\le f \\ge g", "a \\ll b \\gg c", "a \\approx b \\equiv c \\sim d \\simeq e \\cong f", "a \\propto b", "a \\leqslant b \\geqslant c", "a \\perp b \\parallel c \\mid d \\nmid e", "a \\doteq b", "a \\coloneqq b", "a := b", "a \\triangleq b"]),
        ("Operators", ["a \\pm b \\mp c", "a \\times b \\cdot c \\div d", "a \\ast b \\star c \\circ d \\bullet e", "a \\oplus b \\otimes c \\odot d", "\\sqrt{x} + \\sqrt[3]{x}", "|x| + \\lvert y \\rvert + \\|v\\| + \\lVert w \\rVert", "\\lfloor x \\rfloor \\lceil y \\rceil", "\\langle x, y \\rangle", "5! \\% \\degree 30^\\circ", "x \\bmod n", "a \\equiv b \\pmod{n}"]),
        ("Sets and logic", ["x \\in A \\notin B \\ni c", "A \\subset B \\subseteq C \\supset D \\supseteq E \\nsubseteq F", "A \\cup B \\cap C \\setminus D", "\\emptyset \\varnothing \\infty", "\\forall x \\exists y \\nexists z", "p \\land q \\lor r \\neg s \\lnot t", "p \\wedge q \\vee r", "p \\implies q \\iff r \\Rightarrow s \\Leftrightarrow t \\impliedby u", "\\therefore x \\because y", "\\mathbb{R} \\mathbb{N} \\mathbb{Z} \\mathbb{Q} \\mathbb{C}", "\\{ x \\mid x > 0 \\}", "A^c \\quad A' \\quad \\overline{A} \\quad \\complement A"]),
        ("Arrows", ["a \\to b \\rightarrow c \\leftarrow d \\leftrightarrow e", "a \\mapsto b \\longrightarrow c", "a \\uparrow b \\downarrow c \\updownarrow d", "A \\rightleftharpoons B", "A \\xrightarrow{\\text{heat}} B", "A \\xrightarrow[\\text{cat}]{\\Delta} B", "a \\nearrow b \\searrow c", "a \\hookrightarrow b \\rightharpoonup c", "A \\longleftrightarrow B \\Longrightarrow C"]),
        ("Calculus", ["\\frac{dy}{dx} = \\dfrac{d}{dx} x^2 = \\tfrac{1}{2}", "\\frac{\\partial^2 f}{\\partial x^2}", "\\int_0^1 x^2 \\, dx", "\\iint \\iiint \\oint_C F \\cdot dr", "\\int \\frac{1}{x} dx = \\ln|x| + C", "\\lim_{h \\to 0} \\frac{f(x+h) - f(x)}{h}", "\\sum_{i=1}^{n} i = \\frac{n(n+1)}{2}", "\\prod_{k=1}^n k", "\\left[ \\frac{x^3}{3} \\right]_0^1", "\\left. \\frac{dy}{dx} \\right|_{x=2}", "\\Bigl( x \\Bigr) \\big( y \\big)", "\\dot{x} \\ddot{x} f'(x) f''(x) f^{(n)}(x)"]),
        ("Functions", ["\\sin x \\cos x \\tan x \\sec x \\csc x \\cot x", "\\arcsin x \\arccos x \\arctan x \\sin^{-1} x", "\\sinh x \\cosh x \\tanh x", "\\log_2 x \\ln x \\exp x \\lg x", "\\max \\min \\sup \\inf \\arg \\det \\gcd \\dim \\ker", "\\operatorname{Var}(X) \\quad \\operatorname{cosec} x", "\\binom{n}{r} = {}^nC_r = {}_nC_r", "\\Pr(A \\mid B)"]),
        ("Accents", ["\\vec{a} \\hat{x} \\bar{x} \\tilde{x} \\overline{AB}", "\\overrightarrow{AB} \\widehat{ABC} \\underline{x}", "\\mathbf{F} = m\\mathbf{a} \\quad \\boldsymbol{\\mu}", "\\mathrm{kg} \\mathcal{L} \\mathfrak{g} \\mathsf{T} \\mathit{x} \\mathscr{F}", "\\overbrace{a+b}^{n} \\underbrace{c+d}_{m}", "\\boxed{x = 2}", "\\cancel{x} + \\bcancel{y}", "\\underset{x}{\\max} \\overset{?}{=} \\stackrel{!}{=}", "\\color{red}{x} \\textcolor{blue}{y}", "\\angle ABC \\quad \\triangle ABC \\quad \\square \\quad \\measuredangle"]),
        ("Layouts", ["\\begin{pmatrix} 1 & 2 \\\\ 3 & 4 \\end{pmatrix}", "\\begin{bmatrix} a \\\\ b \\end{bmatrix} \\begin{vmatrix} a & b \\\\ c & d \\end{vmatrix}", "f(x) = \\begin{cases} x^2 & x \\geq 0 \\\\ -x & \\text{otherwise} \\end{cases}", "\\begin{aligned} 2x + 1 &= 7 \\\\ x &= 3 \\end{aligned}", "\\begin{align*} a &= b \\\\ &= c \\end{align*}", "\\left( \\begin{array}{c|c} 1 & 2 \\\\ 3 & 4 \\end{array} \\right)", "1, 2, \\ldots, n \\quad \\cdots \\vdots \\ddots \\dots", "a \\, b \\; c \\: d \\! e \\quad f \\qquad g ~ h"]),
        ("Physics", ["F = 9.81 \\ \\text{m s}^{-2}", "E = 3.0 \\times 10^{8} \\, \\mathrm{J}", "\\Delta E = \\frac{hc}{\\lambda}", "R = 10 \\, \\Omega \\quad 5\\,\\mu\\text{m} \\quad 20^\\circ\\text{C}", "{}^{238}_{92}\\text{U} \\rightarrow {}^{234}_{90}\\text{Th} + {}^{4}_{2}\\alpha", "^{14}_{6}C \\to ^{14}_{7}N + e^- + \\bar{\\nu}_e", "\\vec{F} = q(\\vec{E} + \\vec{v} \\times \\vec{B})", "\\SI{5}{m/s} \\quad \\unit{kg}", "\\phi = B A \\cos\\theta \\quad \\mathcal{E} = -\\frac{d\\Phi}{dt}"]),
        ("Chemistry", ["\\ce{2H2 + O2 -> 2H2O}", "\\ce{CH3COOH <=> CH3COO- + H+}", "\\text{H}_2\\text{SO}_4 \\quad \\text{Ca}^{2+} \\quad \\text{SO}_4^{2-}", "\\Delta H^\\circ = -286 \\text{ kJ mol}^{-1}", "K_c = \\frac{[C]^c[D]^d}{[A]^a[B]^b}", "\\ce{^{235}_{92}U}", "\\ce{SO4^2- + Ba^{2+} -> BaSO4 v}", "\\ce{N2 + 3H2 <=>[Fe][450 °C] 2NH3}", "\\ce{CuSO4*5H2O(aq)}", "\\ce{CH3-CH2-OH ->[H2SO4] CH2=CH2 + H2O}", "\\ce{1/2 O2} \\quad \\ce{Cl.} \\quad \\ce{CO2 ^}", "\\text{Cl}^{\\bullet}", "\\mathrm{pH} = -\\log_{10}[\\mathrm{H^+}]"]),
        ("Economics and statistics", ["MC = MR \\quad \\text{PED} = \\frac{\\%\\Delta Q_d}{\\%\\Delta P}", "\\£5 \\quad \\text{£}5 \\quad \\pounds 5 \\quad \\text{€}5 \\quad 50%", "\\text{long-run average cost, don't} \\quad \\textbf{two words}", "X \\sim N(\\mu, \\sigma^2) \\quad X \\sim B(n, p)", "\\bar{x} = \\frac{\\sum x}{n} \\quad s^2 = \\frac{1}{n-1}\\sum (x_i - \\bar{x})^2", "H_0: \\mu = 5 \\quad H_1: \\mu \\neq 5", "P(A \\cap B) = P(A)\\,P(B)"]),
        ("Typed signs", ["θ = 30° \\quad x ≥ 3 \\quad y ≤ 4", "Δx × 5 ≠ −2 · π", "x² + y³ = 10⁻³ \\quad v₀ + aₙ", "A ⇌ B → C ⇒ D ⇔ E", "∠ABC = 90° ∴ AB ⊥ BC", "∀x ∈ ℝ, ∃y ∉ ∅", "∫₀¹ x² dx = ⅓ \\quad ∑ x ∏ y", "£5 \\quad €5 \\quad 5 µm \\quad 3 Å \\quad 4 Ω", "p ∧ q ∨ ¬r \\quad A ∪ B ∩ C ⊂ D ⊆ E", "\\text{Größe é ñ} \\quad \\text{до}", "\\text{价格} = 5", "\\mystery{x} + \\unknown + 1"]),
        ("From the review", [#"\ce{Ag+(aq) + Cl-(aq) -> AgCl(s)}"#, #"\ce{H+/H2} \quad \ce{CH3-(CH2)4-CH3} \quad \ce{Cl.}"#, #"\ce{C2H5OH ->[conc. H2SO4] C2H4 + H2O}"#, #"x^2 = 4 \not\implies x = 2 \not\iff y \not\perp z"#, #"\begin{gather*} A = \begin{pmatrix} 1 & 2 \\ 3 & 4 \end{pmatrix} \\ x = 1 \end{gather*}"#,
                             #"\pu{1.5 mol} \quad \pu{-285.8 kJ mol^-1} \quad \pu{8.31 J K-1 mol-1}"#, #"\SI{1.01e5}{\newton\per\square\metre} \quad \unit{\cubic\centi\metre}"#, #"\sqrt{\color{red} x} + \frac{\color{blue} 2x}{3} + 1"#, #"\cosec{x} = \frac{1}{\sin x} \quad \sech^2 x \quad \arsinh{x}"#, #"\dddot{x} + \overset{a}{x} + \underset{b}{\alpha} + 1"#, #"\mystery{x} + 1"#]),
        ("Marks", ["\\checkmark", "x = 2 \\checkmark", "\\text{QED} \\ \\blacksquare \\ \\Box", "\\dagger \\ddagger \\S \\P \\copyright", "\\tag{1} x = 1", "\\text{so } x \\text{ is } \\textbf{large} \\text{ and } \\textit{red}", "x_{\\text{max}} \\quad v_{0}^{2} \\quad a_{ij}", "\\not= \\quad \\not\\in", "\\displaystyle \\frac{a}{b} \\quad \\cfrac{1}{1 + \\cfrac{1}{x}}", "\\hspace{1em} x \\phantom{y} z", "\\mathrm{d}x \\quad \\mathrm e^x", "\\prime \\quad \\surd \\quad \\bot \\top \\vdash \\models"]),
    ]
    /// Signs written straight into the words, without LaTeX.
    static let plain = ["α β γ δ ε ζ η θ ι κ λ μ ν ξ π ρ σ τ υ φ χ ψ ω Γ Δ Θ Λ Ξ Π Σ Φ Ψ Ω", "≤ ≥ ≠ ≈ ≡ ∝ ± × ÷ · √ ∛ ∞ ∂ ∇ ∫ ∮ ∑ ∏", "∈ ∉ ⊂ ⊆ ∪ ∩ ∅ ∀ ∃ ¬ ∧ ∨ ⇒ ⇔ → ← ↔ ↦ ⇌ ⟶ ↑ ↓ ∴ ∵", "x² y³ aⁿ x₁ x₂ aₙ 10⁻³ ½ ¼ ¾ ⅓ °C ° ′ ″ µ Å Ω ℏ ℓ", "⟂ ∥ ∠ △ □ ■ ✓ ✗ ⊕ ⊗ ⟨x⟩ ⌊x⌋ ⌈x⌉ ‖v‖", "ℝ ℕ ℤ ℚ ℂ ℒ ℰ £ € ¥ ₽ § ¶ † ‡ • … — –", "H₂O CO₂ SO₄²⁻ Ca²⁺ NH₄⁺ ²³⁸U Cl• ΔH° pKₐ"]

    /// Random mixes of pieces of LaTeX, always the same ones. An answer can hold anything, and none of it may stop the app.
    static func mixes(_ count: Int) -> [String] {
        let bits = ["x", "2", "+", "=", "^", "_", "{", "}", "{}", "&", #"\\"#, " ", "(", ")", "[", "]", "|", "'", "≥", "²", "₁", "π", "√", "é", "价", "%", "$", #"\frac"#, #"\sqrt"#, #"\hat"#, #"\vec"#, #"\overline"#, #"\text{a b}"#, #"\cancel"#, #"\color{red}"#,
                    #"\left("#, #"\right)"#, #"\left."#, #"\sum"#, #"\int"#, #"\lim"#, #"\limits"#, #"\ce{H2 -> }"#, #"\ce"#, #"\begin{cases}"#, #"\end{cases}"#, #"\begin{aligned}"#, #"\end{aligned}"#, #"\begin{pmatrix}"#, #"\end{pmatrix}"#, #"\overset"#, #"\xrightarrow"#,
                    #"\mathbf"#, #"\mathrm"#, #"\operatorname{Var}"#, #"\binom"#, #"\over"#, #"\quad"#, #"\displaystyle"#, #"\not"#, #"\tag{1}"#, #"\underbrace"#, #"\boxed"#, #"\alpha"#, #"\geq"#, #"\to"#,
                    #"\digamma"#, "ϝ", "ŷ", "ᵀ", #"\arc"#, #"\overset{\frown}{AB}"#, #"\underrightarrow"#, #"\ket"#, #"\dv{y}"#, #"\pdv"#, #"\left\llbracket"#, #"\genfrac{(}{)}{0pt}"#, #"\tensor{T}"#, #"\sideset{_a}{^b}"#, #"\root3\of"#, #"\verb|"#, #"\char"#, #"\bf"#, #"\kern"#, #"\&"#, #"\mystery"#, "\u{338}", "★"]
        var seed: UInt64 = 7
        func next(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
        return (0..<count).map { _ in (0..<(2 + next(12))).map { _ in bits[next(bits.count)] }.joined() }
    }

    /// The items that can't be typeset, so that the chat shows them as plain words.
    static func failing() -> [String] { groups.flatMap(\.items).filter { MathRender.render($0, size: 15, display: false, dark: true).image == nil } }

    /// One line of LaTeX after another: what the typesetter gets, and what the chat shows. The line is written first, so that a crash names it.
    /// With a folder: a picture of them all, too.
    @MainActor static func lines(of file: String, to dir: URL?) {
        let all = ((try? String(contentsOfFile: file, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        for line in all {
            FileHandle.standardOutput.write(Data((line + "   →   ").utf8))
            let drawn = MathRender.render(line, size: 15, display: false, dark: true).image != nil
            FileHandle.standardOutput.write(Data(((drawn ? "drawn: " + MathRender.prepared(line, display: false).latex : "words: " + MathRender.fallbackText(line)) + "\n").utf8))
        }
        guard let dir else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let pages = stride(from: 0, to: all.count, by: 120).map { Array(all[$0..<min($0 + 120, all.count)]) }
        for (n, page) in pages.enumerated() {
            let columns = stride(from: 0, to: page.count, by: 20).map { Array(page[$0..<min($0 + 20, page.count)]) }
            save(HStack(alignment: .top, spacing: 14) {
                ForEach(columns, id: \.self) { column in
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(column, id: \.self) { line in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(line).font(.system(size: 8, design: .monospaced)).foregroundStyle(.gray).lineLimit(1)
                                MarkdownText(text: "x $" + line + "$ y")
                            }
                        }
                    }
                    .frame(width: 165, alignment: .leading)
                }
            }, dir.appendingPathComponent("signs-\(n + 1).png"))
        }
    }

    @MainActor static func render(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        print("not typeset, shown as plain words:")
        for item in failing() { print("  \(item)   →   \(MathRender.fallbackText(item))") }
        let sheets = stride(from: 0, to: groups.count, by: 3).map { Array(groups[$0..<min($0 + 3, groups.count)]) }
        for (i, sheet) in sheets.enumerated() { save(rows(sheet), dir.appendingPathComponent("math-\(i + 1).png")) }
        save(AnyView(VStack(alignment: .leading, spacing: 10) { ForEach(plain, id: \.self) { MarkdownText(text: $0) } }), dir.appendingPathComponent("math-plain.png"))
    }

    @MainActor private static func rows(_ sheet: [(title: String, items: [String])]) -> AnyView {
        AnyView(HStack(alignment: .top, spacing: 30) {
            ForEach(sheet, id: \.title) { group in
                VStack(alignment: .leading, spacing: 9) {
                    Text(group.title).font(.geist(16, .semibold)).foregroundStyle(Theme.beingYou.color)
                    ForEach(group.items, id: \.self) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item).font(.system(size: 8, design: .monospaced)).foregroundStyle(.gray).lineLimit(1)
                            MarkdownText(text: "$" + item + "$")
                        }
                    }
                }
                .frame(width: 380, alignment: .leading)
            }
        })
    }

    @MainActor private static func save(_ view: some View, _ url: URL) {
        let r = ImageRenderer(content: view.padding(24).foregroundStyle(Theme.ink.color).background(Theme.cardSolid.color).environment(\.colorScheme, .dark))
        r.scale = 1.6
        guard let image = r.cgImage, let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return print("no picture: \(url.lastPathComponent)") }
        try? data.write(to: url)
        print(url.path)
    }
}
