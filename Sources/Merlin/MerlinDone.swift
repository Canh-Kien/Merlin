import SwiftUI

/// Picked or not. An empty ring closes into a solid disc with a tick, and one ripple leaves the edge. Still when motion is
/// reduced.
struct MerlinDoneBadge: View {
    var on: Bool
    var size: CGFloat = 16
    /// The disc, and the mark's colour on it.
    var ink: Color = Ink.onSurface
    var mark: Color = Theme.canvas.color

    @State private var appeared = Motion.still || Motion.reduceMotion
    @State private var rippleScale: CGFloat = 1
    @State private var rippleOpacity: Double = 0

    private var moving: Bool { !(Motion.still || Motion.reduceMotion) }
    private var lit: Bool { on && appeared }

    var body: some View {
        ZStack {
            Circle().strokeBorder(Ink.outline, lineWidth: 1.2).opacity(lit ? 0 : 1)
            Circle().stroke(ink, lineWidth: 1.2).scaleEffect(rippleScale).opacity(rippleOpacity)
            Circle().fill(ink).scaleEffect(lit ? 1 : 0.15).opacity(lit ? 1 : 0)
            // A plain tick: the logo is two blobs at this size.
            TickShape()
                .stroke(mark, style: StrokeStyle(lineWidth: max(1.4, size * 0.11), lineCap: .round, lineJoin: .round))
                .frame(width: size * 0.46, height: size * 0.34)
                .scaleEffect(lit ? 1 : 0.2)
                .opacity(lit ? 1 : 0)
        }
        .frame(width: size, height: size)
        .animation(moving ? .spring(response: 0.42, dampingFraction: 0.66) : nil, value: lit)
        .onAppear { if !appeared { DispatchQueue.main.async { appeared = true } } }
        .onChange(of: lit) { _, now in if now { ripple() } }
        .accessibilityLabel(on ? "Done" : "Not done")
    }

    private func ripple() {
        guard moving else { return }
        rippleScale = 1; rippleOpacity = 0.55
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.5)) { rippleScale = 1.9; rippleOpacity = 0 }
        }
    }
}

/// Just the mark, for places that are already a filled box (it settles in when the box fills).
struct MerlinSparkMark: View {
    var color: Color
    var size: CGFloat = 11
    @State private var appeared = Motion.still || Motion.reduceMotion

    var body: some View {
        BeingsShape()
            .fill(color, style: FillStyle(eoFill: true))
            .frame(width: size, height: size)
            .scaleEffect(appeared ? 1 : 0.2)
            .opacity(appeared ? 1 : 0)
            .animation(Motion.still || Motion.reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.66), value: appeared)
            .onAppear { DispatchQueue.main.async { appeared = true } }
            .accessibilityHidden(true)
    }
}

private struct TickShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY + r.height * 0.05))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.36, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        return p
    }
}
