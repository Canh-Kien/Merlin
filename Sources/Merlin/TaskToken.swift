import AppKit
import SwiftUI

// Round 22 (R22-L): the task token "Ring and Core (one pen)". ONE view draws every task mark: the strip's token (40 pt
// in a 48 pt slot), the work window's pill (14 pt) and the result card's header (28 pt). The ring shows what the task
// does; the core shows what it left. Live phases keep the core empty with the initials; ended phases mark the core.
// Cut-outs are geometric (the core disc minus the stroked mark, Path.subtracting), so the plate under the token shows
// through in every renderer, a layer snapshot included.
// Motion: a state change is a 0.2 s ease-out cross-fade plus the new face's own short motion (spring 0.25 s, bounce 0;
// a bounce only on done). Only running (the arc model's orbit) and asking (the dot's breathe) move after the change.
// Reduce Motion: a 0.15 s cross-fade to the final drawing. Motion.still: the end state at once.

/// What one phase draws (pure): the ring, the core, the glyph and the colour role. Each phase has its own drawing.
struct TaskTokenDrawing: Equatable {
    enum Ring: String, Equatable { case dashes, orbit, gap, closed, broken, openArc }
    enum Core: String, Equatable { case plate, askPlate, solid, half }
    enum Glyph: String, Equatable { case initials, question, check, exclamation, bar, none }
    enum Role: String, Equatable { case neutral, run, ask, done, fault }

    var ring: Ring
    var core: Core
    var glyph: Glyph
    var role: Role
    /// It keeps moving after the change (the orbit, the breathe). Only running and asking do.
    var moves: Bool

    /// One id per drawing (the tests compare them).
    var id: String { "\(ring.rawValue)/\(core.rawValue)/\(glyph.rawValue)/\(role.rawValue)" }

    static func of(_ phase: TaskTray.Phase) -> TaskTokenDrawing {
        switch phase {
        case .queued: return .init(ring: .dashes, core: .plate, glyph: .initials, role: .neutral, moves: false)
        case .running: return .init(ring: .orbit, core: .plate, glyph: .initials, role: .run, moves: true)
        case .asking: return .init(ring: .gap, core: .askPlate, glyph: .question, role: .ask, moves: true)
        case .done: return .init(ring: .closed, core: .solid, glyph: .check, role: .done, moves: false)
        case .failed: return .init(ring: .broken, core: .solid, glyph: .exclamation, role: .fault, moves: false)
        case .declined: return .init(ring: .closed, core: .plate, glyph: .bar, role: .neutral, moves: false)
        case .stopped: return .init(ring: .openArc, core: .half, glyph: .none, role: .neutral, moves: false)
        }
    }
}

/// The token's geometry as fractions of its size D (from the R22 mock), and its pen per size (a table, not a scale).
enum TaskTokenGeometry {
    /// The ring's centre line and the core disc.
    static let ring: CGFloat = 0.469
    static let core: CGFloat = 0.36
    /// asking: the gap (a share of a turn, centred at 9 o'clock, the side that faces the screen centre) and its dot.
    static let askGap: Double = 0.14
    static let askDot: CGFloat = 0.20
    static let askDotOut: CGFloat = 0.03
    /// failed: the break (centred at 1:30), the loose piece after it and how far it is pushed out.
    static let breakFrom: Double = 0.075
    static let breakTo: Double = 0.175
    static let looseTo: Double = 0.245
    static let loosePush: CGFloat = 0.05
    /// stopped: the open arc from 12 o'clock.
    static let stopArc: Double = 0.62
    /// done: the check knocked out of the core.
    static let check: [CGPoint] = [CGPoint(x: 0.36, y: 0.52), CGPoint(x: 0.455, y: 0.615), CGPoint(x: 0.655, y: 0.40)]
    /// failed: the exclamation knocked out of the core (bar and dot).
    static let bang: [CGPoint] = [CGPoint(x: 0.5, y: 0.31), CGPoint(x: 0.5, y: 0.545)]
    static let bangDot = CGPoint(x: 0.5, y: 0.675)
    static let bangDotSize: CGFloat = 0.085
    /// declined: the bar from ring to ring.
    static let bar: [CGPoint] = [CGPoint(x: 0.08, y: 0.5), CGPoint(x: 0.92, y: 0.5)]

    /// One pen for every ring and mark: 2.5 pt on the 40 pt token, 2 pt on the 28 pt card token, 1.25 pt on the pill.
    static func pen(_ size: CGFloat) -> CGFloat { size >= 36 ? 2.5 : (size >= 24 ? 2 : 1.25) }
    /// The running track (thinner than the pen); the pill's 14 pt token has none.
    static func track(_ size: CGFloat) -> CGFloat { size >= 36 ? 1.5 : (size >= 24 ? 1.2 : 0) }
}

/// The token's colours for a plate (the R22 spec's roles, light and dark). Each role is held at 3:1 or more against the
/// plate by its lightness only (the accent on the light plate needs it; the spec's hex values pass as they are).
struct TaskTokenPalette {
    let dark: Bool
    var accent: NSColor = DockPalette.standard.accent

    static func hex(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }

    /// The plate under a strip token: the dock's own dark base, or a light plate in light mode.
    var plate: NSColor { dark ? DockPalette.standard.baseDark : Self.hex(0xF5F5F7) }
    var ink: NSColor { dark ? Self.hex(0xF5F5F7) : Self.hex(0x1D1D1F) }

    func raw(_ role: TaskTokenDrawing.Role) -> NSColor {
        switch role {
        case .neutral: return dark ? Self.hex(0xA1A1A6) : Self.hex(0x6E6E73)
        case .run: return accent
        case .ask: return dark ? Self.hex(0xFFB340) : Self.hex(0xB86E00)
        case .done: return dark ? Self.hex(0x4CD080) : Self.hex(0x1F8A4C)
        case .fault: return dark ? Self.hex(0xFF6257) : Self.hex(0xC9342B)
        }
    }

    /// The darkest light surface a token or its pill words sit on (the result card, the tinted pill), so a state colour
    /// that holds 3:1 here holds it on the plate too. Dark mode: the plate (the dark surfaces are no darker).
    var backdrop: NSColor { dark ? plate : Self.hex(0xE4E5E9) }
    func role(_ role: TaskTokenDrawing.Role) -> NSColor { Self.legible(Self.legible(raw(role), on: backdrop), on: plate) }
    /// R22-L2: a role colour as small text: it holds 4.5:1 on the card and pill backdrop (and so on the plate).
    func text(_ role: TaskTokenDrawing.Role) -> NSColor { Self.legible(self.role(role), on: backdrop, minimum: 4.5) }
    func color(_ r: TaskTokenDrawing.Role) -> Color { Color(nsColor: role(r)) }
    var inkColor: Color { Color(nsColor: ink) }
    var plateColor: Color { Color(nsColor: plate) }

    /// WCAG relative luminance (sRGB).
    static func luminance(_ c: NSColor) -> CGFloat {
        let s = c.usingColorSpace(.sRGB) ?? c
        func lin(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(s.redComponent) + 0.7152 * lin(s.greenComponent) + 0.0722 * lin(s.blueComponent)
    }

    static func contrast(_ a: NSColor, _ b: NSColor) -> CGFloat {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// The colour with its HSL lightness moved away from the plate until it reaches `minimum` contrast (hue and
    /// saturation kept). A colour that already passes comes back as it is.
    static func legible(_ c: NSColor, on plate: NSColor, minimum: CGFloat = 3) -> NSColor {
        guard contrast(c, plate) < minimum, let s = c.usingColorSpace(.sRGB) else { return c }
        let r = s.redComponent, g = s.greenComponent, b = s.blueComponent
        let mx = max(r, g, b), mn = min(r, g, b)
        var l = (mx + mn) / 2
        let d = mx - mn
        let sat = d == 0 ? 0 : d / (1 - abs(2 * l - 1))
        var h: CGFloat = 0
        if d != 0 {
            if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h /= 6
            if h < 0 { h += 1 }
        }
        let darken = luminance(plate) > 0.5
        var out = c
        for _ in 0..<100 {
            l = min(1, max(0, l + (darken ? -0.01 : 0.01)))
            out = fromHSL(h, sat, l, alpha: s.alphaComponent)
            if contrast(out, plate) >= minimum || l <= 0 || l >= 1 { break }
        }
        return out
    }

    private static func fromHSL(_ h: CGFloat, _ s: CGFloat, _ l: CGFloat, alpha: CGFloat) -> NSColor {
        let c = (1 - abs(2 * l - 1)) * s
        let x = c * (1 - abs((h * 6).truncatingRemainder(dividingBy: 2) - 1))
        let m = l - c / 2
        let (r, g, b): (CGFloat, CGFloat, CGFloat)
        switch Int(h * 6) % 6 {
        case 0: (r, g, b) = (c, x, 0)
        case 1: (r, g, b) = (x, c, 0)
        case 2: (r, g, b) = (0, c, x)
        case 3: (r, g, b) = (0, x, c)
        case 4: (r, g, b) = (x, 0, c)
        default: (r, g, b) = (c, 0, x)
        }
        return NSColor(srgbRed: r + m, green: g + m, blue: b + m, alpha: alpha)
    }
}

/// The task token. `initials`: shown in queued and running only (nil: none, as on the pill and the card). `arc`: the
/// running orbit's model (its clock, live flag and Reduce Motion); nil: a resting arc.
struct TaskToken: View {
    let phase: TaskTray.Phase
    let size: CGFloat
    var initials: String? = nil
    var arc: AgentArcModel? = nil
    var accent: NSColor = DockPalette.standard.accent
    @Environment(\.colorScheme) private var scheme

    /// The per-face motion runs (not under Reduce Motion, never in the pictures).
    static var animates: Bool { !Motion.reduceMotion && !Motion.still }
    /// The cross-fade between two faces.
    static var change: Animation? {
        Motion.still ? nil : (Motion.reduceMotion ? .easeOut(duration: 0.15) : .easeOut(duration: 0.2))
    }

    var body: some View {
        let colors = TaskTokenPalette(dark: scheme == .dark, accent: accent)
        ZStack {
            TaskTokenFace(phase: phase, size: size, initials: initials, arc: arc, colors: colors)
                .id(phase)
                .transition(.opacity)
        }
        .frame(width: size, height: size)
        .animation(Self.change, value: phase)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One phase's drawing, with its own short motion when it appears.
private struct TaskTokenFace: View {
    let phase: TaskTray.Phase
    let size: CGFloat
    let initials: String?
    let arc: AgentArcModel?
    let colors: TaskTokenPalette
    /// The face's entry motion is over (always true when nothing animates).
    @State private var on = false
    @State private var late = false
    @State private var breath = false

    private typealias G = TaskTokenGeometry

    var body: some View {
        let d = size, pen = G.pen(d), drawing = TaskTokenDrawing.of(phase)
        let tint = colors.color(drawing.role)
        let shown = on || !TaskToken.animates, after = late || !TaskToken.animates
        ZStack {
            switch phase {
            case .queued:
                let dash = 2 * .pi * G.ring * d / 24
                TokenArc(from: 0, to: 1).stroke(tint, style: StrokeStyle(lineWidth: pen, lineCap: .butt, dash: [dash, dash]))
                corePlate(d)
                initialsText(d, colors.color(.neutral))
            case .running:
                if G.track(d) > 0 { TokenArc(from: 0, to: 1).stroke(colors.inkColor.opacity(0.18), lineWidth: G.track(d)) }
                AgentArcView(model: (arc ?? AgentArcModel.of(phase: .running, live: false, reduceMotion: Motion.reduceMotion, small: true)).token(pen: pen),
                             palette: .standard, size: d, ringDiameter: 2 * G.ring * d, tint: tint)
                corePlate(d)
                initialsText(d, colors.inkColor)
            case .asking:
                let g = shown ? G.askGap : 0
                TokenArc(from: 0.75 + g / 2, to: 1.75 - g / 2).stroke(tint, style: StrokeStyle(lineWidth: pen, lineCap: .butt))
                Circle().fill(tint).frame(width: G.askDot * d, height: G.askDot * d)
                    .scaleEffect(breath ? 0.85 : 1).opacity(shown ? (breath ? 0.5 : 1) : 0)
                    .offset(x: -(G.ring + G.askDotOut) * d)
                Circle().fill(tint.opacity(colors.dark ? 0.20 : 0.22)).frame(width: 2 * G.core * d, height: 2 * G.core * d)
                TokenQuestion().stroke(tint, style: StrokeStyle(lineWidth: pen, lineCap: .round, lineJoin: .round))
                Circle().fill(tint).frame(width: 0.07 * d, height: 0.07 * d).position(x: 0.5 * d, y: 0.655 * d)
            case .done:
                TokenArc(from: 0, to: shown ? 1 : 0.25).stroke(tint, style: StrokeStyle(lineWidth: pen, lineCap: .round))
                TokenCutCore(points: G.check, pen: pen, cut: after ? 1 : 0)
                    .fill(tint)
                    .frame(width: d, height: d)
                    .scaleEffect(shown ? 1 : 0.92).opacity(shown ? 1 : 0)
            case .failed:
                TokenArc(from: G.looseTo, to: 1 + G.breakFrom).stroke(tint, style: StrokeStyle(lineWidth: pen, lineCap: .butt))
                let mid = ((G.breakTo + G.looseTo) / 2 - 0.25) * 2 * .pi, push = after ? G.loosePush * d : 0
                TokenArc(from: G.breakTo, to: G.looseTo).stroke(tint, style: StrokeStyle(lineWidth: pen, lineCap: .butt))
                    .offset(x: cos(mid) * push, y: sin(mid) * push)
                TokenCutCore(points: G.bang, pen: pen * 1.2, cut: 1, dot: G.bangDot, dotSize: G.bangDotSize)
                    .fill(tint)
                    .frame(width: d, height: d)
                    .opacity(shown ? 1 : 0)
            case .declined:
                TokenArc(from: 0, to: 1).stroke(tint, lineWidth: pen)
                corePlate(d)
                TokenLines(points: G.bar).trim(from: shown ? 0 : 0.5, to: shown ? 1 : 0.5)
                    .stroke(tint, style: StrokeStyle(lineWidth: pen, lineCap: .round))
            case .stopped:
                TokenArc(from: 0, to: shown ? G.stopArc : 0.25).stroke(tint, style: StrokeStyle(lineWidth: pen, lineCap: .butt))
                corePlate(d)
                TokenHalf().fill(tint)
                    .mask(alignment: .bottom) { Rectangle().frame(height: shown ? d / 2 : 0) }
            }
        }
        .frame(width: d, height: d)
        .onAppear(perform: play)
    }

    private func corePlate(_ d: CGFloat) -> some View {
        Circle().fill(colors.inkColor.opacity(0.08)).frame(width: 2 * G.core * d, height: 2 * G.core * d)
    }

    @ViewBuilder private func initialsText(_ d: CGFloat, _ color: Color) -> some View {
        if let initials, !initials.isEmpty {
            Text(String(initials.prefix(2))).font(.system(size: (12 * d / 40).rounded(), weight: .semibold)).tracking(0.3)
                .foregroundStyle(color).lineLimit(1).fixedSize()
        }
    }

    private func play() {
        guard TaskToken.animates else { on = true; late = true; return }
        switch phase {
        case .asking:
            withAnimation(.spring(duration: 0.25, bounce: 0)) { on = true }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true).delay(0.25)) { breath = true }
        case .done:
            withAnimation(.spring(duration: 0.28, bounce: 0.15)) { on = true }
            withAnimation(.easeOut(duration: 0.2).delay(0.1)) { late = true }
        case .failed:
            withAnimation(.easeOut(duration: 0.12)) { on = true }
            withAnimation(.spring(duration: 0.22, bounce: 0).delay(0.12)) { late = true }
        case .declined:
            withAnimation(.easeOut(duration: 0.2)) { on = true }
        case .stopped:
            withAnimation(.easeOut(duration: 0.25)) { on = true }
        case .queued, .running:
            on = true; late = true
        }
    }
}

/// An arc of the token's ring in turns (0 = 12 o'clock, clockwise; `to` may pass 1), on the ring's centre line.
struct TokenArc: Shape {
    var from: Double
    var to: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(from, to) }
        set { from = newValue.first; to = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        guard to > from else { return p }
        let radius = min(r.width, r.height) * TaskTokenGeometry.ring
        p.addRelativeArc(center: CGPoint(x: r.midX, y: r.midY), radius: radius,
                         startAngle: .radians((from - 0.25) * 2 * .pi), delta: .radians((to - from) * 2 * .pi))
        return p
    }
}

/// Straight strokes through points given as fractions of the token's size.
/// done and failed: the core disc with the mark cut out of it as geometry. `cut` trims the mark (0 = no cut, 1 = the whole mark).
struct TokenCutCore: Shape {
    let points: [CGPoint]
    let pen: CGFloat
    var cut: CGFloat
    var dot: CGPoint? = nil
    var dotSize: CGFloat = 0
    var animatableData: CGFloat { get { cut } set { cut = newValue } }
    func path(in r: CGRect) -> Path {
        let d = min(r.width, r.height), c = CGPoint(x: r.midX, y: r.midY), rad = TaskTokenGeometry.core * d
        let disc = Path(ellipseIn: CGRect(x: c.x - rad, y: c.y - rad, width: 2 * rad, height: 2 * rad))
        var hole = Path()
        if cut > 0.001 {
            hole.addPath(TokenLines(points: points).path(in: r).trimmedPath(from: 0, to: min(cut, 1))
                .strokedPath(StrokeStyle(lineWidth: pen, lineCap: .round, lineJoin: .round)))
        }
        if let dot, dotSize > 0 {
            let s = dotSize * d
            hole.addEllipse(in: CGRect(x: r.minX + dot.x * r.width - s / 2, y: r.minY + dot.y * r.height - s / 2, width: s, height: s))
        }
        return hole.isEmpty ? disc : disc.subtracting(hole)
    }
}

struct TokenLines: Shape {
    let points: [CGPoint]
    func path(in r: CGRect) -> Path {
        var p = Path()
        guard let first = points.first else { return p }
        func at(_ q: CGPoint) -> CGPoint { CGPoint(x: r.minX + q.x * r.width, y: r.minY + q.y * r.height) }
        p.move(to: at(first))
        points.dropFirst().forEach { p.addLine(to: at($0)) }
        return p
    }
}

/// asking: the question mark's hook and stem, drawn with the pen (its dot is a separate disc).
struct TokenQuestion: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width
        p.addRelativeArc(center: CGPoint(x: r.minX + 0.5 * w, y: r.minY + 0.41 * w), radius: 0.085 * w,
                         startAngle: .degrees(162), delta: .degrees(216))
        p.addLine(to: CGPoint(x: r.minX + 0.5 * w, y: r.minY + 0.56 * w))
        return p
    }
}

/// stopped: the core's lower half (a flat top on the centre line).
struct TokenHalf: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let radius = r.width * TaskTokenGeometry.core
        p.addRelativeArc(center: CGPoint(x: r.midX, y: r.midY), radius: radius, startAngle: .degrees(0), delta: .degrees(180))
        p.closeSubpath()
        return p
    }
}

/// The plate under a strip token or the orb: the dock's surface for the token's knock-outs (light or dark with the
/// system appearance). No shadow, glow or gradient; a faint hairline on the light plate only.
struct TaskTokenPlate: View {
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let colors = TaskTokenPalette(dark: scheme == .dark)
        Circle().fill(colors.plateColor.opacity(0.96))
            .overlay(Circle().strokeBorder(colors.inkColor.opacity(colors.dark ? 0 : 0.10), lineWidth: 0.5))
            .frame(width: size, height: size)
            .allowsHitTesting(false)
    }
}

/// The work window's state pill (R22-L): a 22 pt capsule with the 14 pt task token (no initials, no track) and the state
/// label in the state colour. The fill is the state colour at 12% (light) or 18% (dark). Only the running and asking
/// pills move (the same orbit and breathe as the strip).
struct TaskStatePill: View {
    let phase: TaskTray.Phase
    var arc: AgentArcModel? = nil
    @Environment(\.colorScheme) private var scheme

    static let height: CGFloat = 22
    static let token: CGFloat = 14

    var body: some View {
        let colors = TaskTokenPalette(dark: scheme == .dark)
        let tint = colors.color(TaskTokenDrawing.of(phase).role)
        HStack(spacing: 6) {
            TaskToken(phase: phase, size: Self.token, arc: arc)
            Text(TaskWorkView.pillLabel(phase)).font(.system(size: 12, weight: .medium)).foregroundStyle(tint).lineLimit(1)
        }
        .padding(.leading, 4).padding(.trailing, 10)
        .frame(height: Self.height)
        .background(tint.opacity(colors.dark ? 0.18 : 0.12), in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(TaskWorkView.pillLabel(phase))
    }
}
