import AppKit
import SwiftUI

/// The pair in the chats: two equal beings side by side. The yellow one is you, the off-white one is
/// Merlin. Drawn in code on a 64-point grid, so it is sharp at every size. The app's own logo is `LogoA`.
///
/// Keep: the flat base, level eyes, two solid halves and the wide gap (a narrow gap reads as one ghost).
enum Beings {
    static let grid: CGFloat = 64
    /// The left being. The right one is its mirror image.
    static let body = CGRect(x: 3, y: 12, width: 25, height: 40)
    static let eye = CGPoint(x: 18.5, y: 30)

    /// White on yellow is faint, so the eye is larger where the mark is small.
    static func eyeRadius(size: CGFloat) -> CGFloat { size <= 32 ? 6.4 : 5.2 }

    /// The left being on the 64 grid (y down): a quarter-round top, a straight inner side, a flat base.
    static func bodyPath(mirrored: Bool = false) -> CGPath {
        let b = body, path = CGMutablePath()
        path.move(to: CGPoint(x: b.minX, y: b.maxY))
        path.addLine(to: CGPoint(x: b.minX, y: b.minY + b.width))
        path.addArc(tangent1End: CGPoint(x: b.minX, y: b.minY), tangent2End: CGPoint(x: b.maxX, y: b.minY), radius: b.width)
        path.addLine(to: CGPoint(x: b.maxX, y: b.maxY))
        path.closeSubpath()
        guard mirrored else { return path }
        var flip = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: grid, ty: 0)
        return path.copy(using: &flip) ?? path
    }

    static func eyeRect(mirrored: Bool = false, size: CGFloat) -> CGRect {
        let r = eyeRadius(size: size), x = mirrored ? grid - eye.x : eye.x
        return CGRect(x: x - r, y: eye.y - r, width: r * 2, height: r * 2)
    }

    /// App icon artwork: logo A on its dark tile.
    static func appIconPNG(pixels: Int) -> Data? {
        guard let rep = NSBitmapImageRep.rgba(pixelsWide: pixels, pixelsHigh: pixels) else { return nil }
        rep.size = NSSize(width: pixels, height: pixels)
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx

        let s = CGFloat(pixels)
        // macOS icon grid: the tile is ~80% of the canvas, leaving room for its shadow.
        let tile = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
        let shape = NSBezierPath(roundedRect: tile, xRadius: s * 0.18, yRadius: s * 0.18)

        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowOffset = NSSize(width: 0, height: -s * 0.012)
        shadow.shadowBlurRadius = s * 0.03
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        Theme.beingGround.dark.setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()

        LogoA.drawTile(in: ctx.cgContext, rect: tile, yUp: true)

        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    /// `Merlin --render-icon <dir>`: writes a complete .iconset for `iconutil`.
    static func renderIconset(to directory: String) -> Never {
        let dir = URL(fileURLWithPath: directory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
                try? appIconPNG(pixels: points * scale)?.write(to: dir.appendingPathComponent(name))
            }
        }
        exit(0)
    }
}

/// What the two beings act out.
enum BeingsState: Equatable, CaseIterable {
    /// Waiting for you: still, with a blink now and then.
    case ready
    /// They rise and sink in turns.
    case thinking
    /// They move apart, and lines pass up between them.
    case searching
    /// Merlin's being sinks and turns red, with a dash for an eye.
    case failed

    /// `activity` is what Claude reports it is doing ("Searching the web").
    init(working: Bool, failed: Bool, activity: String?) {
        if working {
            self = activity?.hasPrefix("Searching") == true ? .searching : .thinking
        } else {
            self = failed ? .failed : .ready
        }
    }

    var isWorking: Bool { self == .thinking || self == .searching }
}

/// Both beings as one shape with holes for the eyes, for places with a single colour.
struct BeingsShape: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        var path = Path()
        for mirrored in [false, true] {
            path.addPath(Path(Beings.bodyPath(mirrored: mirrored)))
            path.addEllipse(in: Beings.eyeRect(mirrored: mirrored, size: side))
        }
        return path.applying(CGAffineTransform(translationX: rect.midX - side / 2, y: rect.midY - side / 2)
            .scaledBy(x: side / Beings.grid, y: side / Beings.grid))
    }
}

/// The mark, alive. An answer that finishes plays "done" once (the two touch) and then it is Ready again.
/// Reduce Motion and the headless pictures show one still frame of each state.
struct BeingsMark: View {
    var state: BeingsState = .ready
    var size: CGFloat = 22
    /// Never moves (a name plate, or an earlier answer).
    var still = false

    @State private var blink = false
    @State private var touches = 0

    private var moving: Bool { !still && !Motion.still && !Motion.reduceMotion }
    private var k: CGFloat { size / Beings.grid }

    var body: some View {
        ZStack {
            if state == .searching { lines.transition(.opacity) }
            being(mirrored: false)
            being(mirrored: true)
        }
        .frame(width: size, height: size)
        .animation(moving ? .spring(duration: 0.4, bounce: 0) : nil, value: state)
        .onChange(of: state) { old, new in
            if old.isWorking, new == .ready { touches += 1 }
        }
        .task(id: state) {
            blink = false
            guard moving, state == .ready else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.09)) { blink = true }
                try? await Task.sleep(for: .milliseconds(110))
                withAnimation(.easeInOut(duration: 0.12)) { blink = false }
            }
        }
        .accessibilityHidden(true) // the words beside it say the state
    }

    @ViewBuilder private func being(mirrored: Bool) -> some View {
        let figure = figure(mirrored: mirrored)
            .offset(x: apart(mirrored), y: mirrored && state == .failed ? 7 * k : 0)
            // Done: they touch and part again.
            .keyframeAnimator(initialValue: CGFloat(0), trigger: touches) { view, x in
                view.offset(x: (mirrored ? -x : x) * k)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(4, duration: moving ? 0.28 : 0)
                    CubicKeyframe(0, duration: moving ? 0.32 : 0)
                }
            }
        if state == .thinking && moving {
            // Taking turns: one is up while the other is down.
            figure.phaseAnimator([mirrored, !mirrored]) { view, up in
                view.offset(y: (up ? -5 : 3) * k)
            } animation: { _ in .easeInOut(duration: 0.9) }
        } else {
            figure.offset(y: state == .thinking ? (mirrored ? 3 : -5) * k : 0)
        }
    }

    private func apart(_ mirrored: Bool) -> CGFloat {
        guard state == .searching else { return 0 }
        return (mirrored ? 3 : -3) * k
    }

    private func figure(mirrored: Bool) -> some View {
        let failed = mirrored && state == .failed
        let fill = failed ? Theme.beingFailed.color : (mirrored ? Theme.beingMerlin.color : Theme.beingYou.color)
        let eye = Beings.eyeRect(mirrored: mirrored, size: size)
        let ink = mirrored && !failed ? Theme.beingYou.color : Theme.beingMerlin.color
        return ZStack(alignment: .topLeading) {
            Path(Beings.bodyPath(mirrored: mirrored)).applying(CGAffineTransform(scaleX: k, y: k)).fill(fill)
            // An eye, or the dash of a failed being: the same capsule, so it can close into it.
            Capsule()
                .fill(ink)
                .frame(width: eye.width * k, height: (failed ? 3.8 : eye.height) * k)
                .scaleEffect(y: blink ? 0.12 : 1)
                .position(x: eye.midX * k, y: eye.midY * k)
        }
        .frame(width: size, height: size)
    }

    /// Lines of text, passing up through the gap.
    private var lines: some View {
        ForEach(0..<3, id: \.self) { i in
            SearchLine(k: k, index: i, moving: moving)
        }
    }

    private struct SearchLine: View {
        let k: CGFloat, index: Int, moving: Bool

        var body: some View {
            let colour = index == 1 ? Theme.beingMerlin.color : Theme.beingYou.color
            let bar = RoundedRectangle(cornerRadius: k).fill(colour).frame(width: 8 * k, height: 4 * k)
            if moving {
                bar.keyframeAnimator(initialValue: 0.0, repeating: true) { view, t in
                    let p = (t + Double(index) / 3).truncatingRemainder(dividingBy: 1)
                    view.offset(y: (22 - 44 * p) * k).opacity(min(1, min(p, 1 - p) * 5))
                } keyframes: { _ in
                    KeyframeTrack { LinearKeyframe(1.0, duration: 1.8) }
                }
            } else {
                bar.offset(y: CGFloat(index - 1) * 16 * k)
            }
        }
    }
}
