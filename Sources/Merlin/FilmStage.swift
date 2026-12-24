import AppKit
import SwiftUI

/// Draws one moment of an explainer video. The same picture at every size: all measures are in stage units (16 by 9).
struct FilmStage: View {
    let things: [FilmThing]

    static let ground = Color(.sRGB, red: 0.075, green: 0.073, blue: 0.07)

    var body: some View {
        Canvas(rendersAsynchronously: false) { context, size in
            var painter = Painter(context: context, unit: size.width / 16, size: size, things: things)
            painter.draw()
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .background(Self.ground)
    }

    @MainActor
    struct Painter {
        var context: GraphicsContext
        let unit: CGFloat
        let size: CGSize
        let things: [FilmThing]
        /// The filled paths, made once for a picture: words that lie inside one need no ground of their own.
        private var filled: [Path] = []

        init(context: GraphicsContext, unit: CGFloat, size: CGSize, things: [FilmThing]) {
            (self.context, self.unit, self.size, self.things) = (context, unit, size, things)
        }

        /// No script may make one picture so heavy that the app stands still.
        static let mostCurves = 16, mostPoints = 8000, longestDashed = 400.0

        mutating func draw() {
            filled = things.filter { $0.kind == .path && $0.fill > 0.02 && $0.opacity > 0.05 }.prefix(20).map { curve($0.points.map(spot), smooth: $0.smooth, closed: true) }
            // Words stand on top of lines, whatever the order in the script.
            var curves = 0, points = 0
            for thing in things where !thing.isWords {
                if thing.formula != nil { curves += 1 }
                points += thing.points.count
                if (thing.formula != nil && curves > Self.mostCurves) || (!thing.points.isEmpty && points > Self.mostPoints) { continue }
                shape(thing)
            }
            for thing in things where thing.isWords { words(thing) }
        }

        func spot(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x + 8) * unit, y: (4.5 - p.y) * unit) }
        func colour(_ c: FilmColour, _ opacity: Double = 1) -> Color { Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: opacity) }
        /// Line widths are given for a stage 960 points wide.
        func weight(_ w: Double) -> CGFloat { max(w * unit / 60, 0.75) }

        // MARK: Shapes

        private mutating func shape(_ t: FilmThing) {
            var layer = context
            layer.opacity = t.opacity
            if t.glow > 0 { layer.addFilter(.shadow(color: colour(t.colour, 0.9 * t.glow), radius: 0.25 * unit * t.glow)) }
            let extra = weight(3 * t.glow)
            switch t.kind {
            case .line, .arrow:
                let a = spot(t.from), b = spot(t.to)
                let tip = CGPoint(x: a.x + (b.x - a.x) * t.drawn, y: a.y + (b.y - a.y) * t.drawn)
                var end = tip
                if t.kind == .arrow, t.drawn > 0.02 {
                    let length = hypot(tip.x - a.x, tip.y - a.y), head = min(0.28 * unit + weight(t.line), length)
                    let angle = atan2(b.y - a.y, b.x - a.x)
                    end = CGPoint(x: tip.x - cos(angle) * head * 0.8, y: tip.y - sin(angle) * head * 0.8)
                    var arrow = Path()
                    arrow.move(to: tip)
                    for side in [-0.42, 0.42] { arrow.addLine(to: CGPoint(x: tip.x - cos(angle + side) * head, y: tip.y - sin(angle + side) * head)) }
                    arrow.closeSubpath()
                    layer.fill(arrow, with: .color(colour(t.colour)))
                }
                var path = Path()
                path.move(to: a)
                path.addLine(to: end)
                layer.stroke(path, with: .color(colour(t.colour)), style: stroke(t, extra))
            case .path:
                var t = t
                if t.dashed, Self.long(t.points) { t.dashed = false }
                outline(curve(t.points.map(spot), smooth: t.smooth, closed: t.closed), t, layer, extra)
            case .circle:
                let c = spot(t.at), r = t.radius * unit
                var path = Path() // from the top, clockwise
                path.addArc(center: c, radius: r, startAngle: .degrees(-90), endAngle: .degrees(270), clockwise: false)
                outline(path, t, layer, extra)
            case .dot:
                let c = spot(t.at), r = t.radius * unit * t.drawn * (1 + 0.6 * t.glow)
                layer.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(colour(t.colour)))
            case .rect:
                let c = spot(t.at), w = t.width * unit, h = t.height * unit
                outline(Path(roundedRect: CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h), cornerRadius: min(t.corner * unit, w / 2, h / 2),
                             style: .continuous), t, layer, extra)
            case .axes: axes(t, layer)
            case .plot, .area: plot(t, layer, extra)
            case .picture: picture(t, layer)
            case .text, .math: break
            }
        }

        /// Its layers appear one after another.
        private func picture(_ t: FilmThing, _ layer: GraphicsContext) {
            guard let art = t.art, let all = art.layers else { return }
            let shown = all.filter { t.seen[$0.name] > 0.004 }, middle = spot(t.at)
            let w = art.size.width * t.zoom * unit, h = art.size.height * t.zoom * unit
            for (i, one) in shown.enumerated() {
                let come = min(max(t.drawn * (1 + Double(shown.count - 1) * 0.6) - Double(i) * 0.6, 0), 1)
                var context = layer
                context.opacity = layer.opacity * t.seen[one.name] * t.light[one.name] * come
                guard context.opacity > 0.004 else { continue }
                context.draw(Image(decorative: one.image, scale: 1).interpolation(.high),
                             in: CGRect(x: middle.x - w / 2 + one.box.minX * w, y: middle.y - h / 2 + one.box.minY * h, width: one.box.width * w, height: one.box.height * h))
            }
        }

        private func stroke(_ t: FilmThing, _ extra: CGFloat = 0) -> StrokeStyle {
            StrokeStyle(lineWidth: weight(t.line) + extra, lineCap: .round, lineJoin: .round, dash: t.dashed ? [0.16 * unit, 0.16 * unit] : [])
        }

        /// Too long for dashes: there would be thousands of them.
        private static func long(_ p: [CGPoint]) -> Bool { zip(p, p.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } > longestDashed }

        private func outline(_ path: Path, _ t: FilmThing, _ layer: GraphicsContext, _ extra: CGFloat) {
            if t.fill > 0 { layer.fill(path, with: .color(colour(t.colour, t.fill * t.drawn))) }
            layer.stroke(t.drawn < 1 ? path.trimmedPath(from: 0, to: t.drawn) : path, with: .color(colour(t.colour)), style: stroke(t, extra))
        }

        private func curve(_ p: [CGPoint], smooth: Bool, closed: Bool) -> Path {
            var path = Path()
            guard let first = p.first else { return path }
            path.move(to: first)
            guard smooth, p.count > 2 else {
                path.addLines(p)
                if closed { path.closeSubpath() }
                return path
            }
            // Through every point, with the direction of its two neighbours.
            let n = p.count
            func at(_ i: Int) -> CGPoint { closed ? p[(i + n) % n] : p[min(max(i, 0), n - 1)] }
            for i in 0..<(closed ? n : n - 1) {
                let a = at(i - 1), b = at(i), c = at(i + 1), d = at(i + 2)
                path.addCurve(to: c, control1: CGPoint(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6),
                              control2: CGPoint(x: c.x - (d.x - b.x) / 6, y: c.y - (d.y - b.y) / 6))
            }
            if closed { path.closeSubpath() }
            return path
        }

        // MARK: Graphs

        private func axes(_ t: FilmThing, _ layer: GraphicsContext) {
            guard t.x[0] != t.x[1], t.y[0] != t.y[1] else { return }
            // The axes cross at 0 when 0 is in view, else at the lower left.
            let x0 = t.x[0] <= 0 && t.x[1] >= 0 ? 0 : t.x[0], y0 = t.y[0] <= 0 && t.y[1] >= 0 ? 0 : t.y[0]
            // The arrows go a little past the last number.
            let right = t.place(t.x[1], y0), top = t.place(x0, t.y[1]), past = 0.4
            for (a, b) in [(t.place(t.x[0], y0), CGPoint(x: right.x + past, y: right.y)), (t.place(x0, t.y[0]), CGPoint(x: top.x, y: top.y + past))] {
                var arrow = t
                arrow.kind = .arrow
                (arrow.from, arrow.to) = (a, b)
                var painter = self
                painter.context = layer
                arrow.opacity = t.opacity // the layer's own is replaced, not multiplied
                painter.shape(arrow)
            }
            guard t.drawn > 0.6 else { return }
            var marks = layer
            marks.opacity = t.opacity * (t.drawn - 0.6) / 0.4
            func ticks(_ r: [Double]) -> [Double] {
                guard r[2] > 0, abs(r[1] - r[0]) / r[2] <= 24 else { return [] }
                return Array(stride(from: (min(r[0], r[1]) / r[2]).rounded(.up) * r[2], through: max(r[0], r[1]) + r[2] * 0.001, by: r[2]))
            }
            func name(_ v: Double) -> String { abs(v - v.rounded()) < 1e-9 ? String(Int(v.rounded())) : String(format: "%g", (v * 1000).rounded() / 1000) }
            let small = t.size * unit, tint = GraphicsContext.Shading.color(colour(t.colour))
            for v in ticks(t.x) where v != 0 || x0 != 0 || y0 == t.y[0] {
                let p = spot(t.place(v, y0))
                marks.stroke(Path { $0.move(to: CGPoint(x: p.x, y: p.y - 0.07 * unit)); $0.addLine(to: CGPoint(x: p.x, y: p.y + 0.07 * unit)) }, with: tint, lineWidth: weight(1.5))
                marks.draw(marks.resolve(Text(name(v)).font(.geist(small)).foregroundStyle(colour(t.colour))), at: CGPoint(x: p.x, y: p.y + 0.12 * unit), anchor: .top)
            }
            for v in ticks(t.y) where v != 0 {
                let p = spot(t.place(x0, v))
                marks.stroke(Path { $0.move(to: CGPoint(x: p.x - 0.07 * unit, y: p.y)); $0.addLine(to: CGPoint(x: p.x + 0.07 * unit, y: p.y)) }, with: tint, lineWidth: weight(1.5))
                marks.draw(marks.resolve(Text(name(v)).font(.geist(small)).foregroundStyle(colour(t.colour))), at: CGPoint(x: p.x - 0.14 * unit, y: p.y), anchor: .trailing)
            }
            let label = max(t.size * 1.15, 0.36) * unit
            if !t.xLabel.isEmpty {
                // Under the numbers; when the axis runs through the middle, under the whole graph, clear of the curves.
                let low = lowest(t), middle = right.y - low > 0.5, end = spot(CGPoint(x: right.x, y: middle ? low : right.y))
                marks.draw(marks.resolve(Text(FilmStage.plain(t.xLabel)).font(.geist(label)).foregroundStyle(colour(.white))),
                           at: CGPoint(x: end.x + past * unit, y: end.y + (t.x[2] > 0 && !middle ? 0.56 : 0.16) * unit), anchor: .topTrailing)
            }
            if !t.yLabel.isEmpty {
                // Above the arrow, clear of the curves; beside it when there is no room above.
                let words = marks.resolve(Text(FilmStage.plain(t.yLabel)).font(.geist(label)).foregroundStyle(colour(.white)))
                let box = words.measure(in: size), tip = spot(CGPoint(x: top.x, y: top.y + past))
                if tip.y - box.height > 0.1 * unit {
                    marks.draw(words, at: CGPoint(x: max(tip.x - box.width / 2, 0.2 * unit), y: tip.y - 0.04 * unit), anchor: .bottomLeading)
                } else {
                    marks.draw(words, at: CGPoint(x: tip.x + 0.24 * unit, y: tip.y), anchor: .topLeading)
                }
            }
        }

        private func lowest(_ t: FilmThing) -> Double { t.at.y - t.height / 2 }

        private func plot(_ t: FilmThing, _ layer: GraphicsContext, _ extra: CGFloat) {
            guard let axes = things.first(where: { $0.id == t.on && $0.kind == .axes }) else { return }
            let low = min(axes.x[0], axes.x[1]), high = max(axes.x[0], axes.x[1])
            let a = max(min(t.span?[0] ?? low, t.span?[1] ?? high), low), b = min(max(t.span?[0] ?? low, t.span?[1] ?? high), high)
            guard b > a else { return }
            var clipped = layer
            let box = CGRect(x: axes.at.x - axes.width / 2, y: axes.at.y - axes.height / 2, width: axes.width, height: axes.height)
            let corner = spot(CGPoint(x: box.minX, y: box.maxY))
            clipped.clip(to: Path(CGRect(x: corner.x, y: corner.y, width: box.width * unit, height: box.height * unit).insetBy(dx: -weight(t.line), dy: -weight(t.line))))
            let steps = 240, end = t.kind == .area ? a + (b - a) * t.drawn : b
            guard end > a else { return }
            let bottom = min(axes.y[0], axes.y[1]), top = max(axes.y[0], axes.y[1])
            let runs = FilmStage.runs(from: a, to: end, steps: steps, bottom: bottom, top: top, t.value)
            if t.kind == .area {
                let zero = min(max(0, bottom), top)
                for run in runs { // each piece stands on the axis by itself
                    var path = Path()
                    path.addLines(([CGPoint(x: run[0].x, y: zero)] + run + [CGPoint(x: run[run.count - 1].x, y: zero)]).map { spot(axes.place($0.x, $0.y)) })
                    path.closeSubpath()
                    clipped.fill(path, with: .color(colour(t.colour, t.fill)))
                }
            } else {
                var path = Path(), t = t
                for run in runs { path.addLines(run.map { spot(axes.place($0.x, $0.y)) }) }
                if t.dashed, runs.reduce(0, { $0 + ($1.count > 1 ? 1 : 0) }) > 30 || Self.long(runs.flatMap { $0 }.map { axes.place($0.x, $0.y) }) { t.dashed = false }
                clipped.stroke(t.drawn < 1 ? path.trimmedPath(from: 0, to: t.drawn) : path, with: .color(colour(t.colour)), style: stroke(t, extra))
            }
        }

        // MARK: Words

        private mutating func words(_ t: FilmThing) {
            let margin = 0.3 * unit
            var layer = context
            layer.opacity = t.opacity
            if t.glow > 0 { layer.addFilter(.shadow(color: colour(t.colour, 0.9 * t.glow), radius: 0.3 * unit * t.glow)) }
            var image: GraphicsContext.ResolvedImage?
            var text: GraphicsContext.ResolvedText?
            var box = CGSize.zero
            if t.kind == .math, let picture = MathRender.render(t.words, size: 96, display: true, dark: true).image, picture.size.width > 0 {
                let scale = t.size * unit / 96
                image = layer.resolve(Image(nsImage: picture))
                box = CGSize(width: picture.size.width * scale, height: picture.size.height * scale)
            } else {
                let shown = t.kind == .math ? MathRender.fallbackText(t.words) : FilmStage.plain(t.words)
                let made = layer.resolve(Text(shown).font(.geist(t.size * unit, t.bold ? .semibold : .regular)).foregroundStyle(colour(t.colour)))
                text = made
                box = made.measure(in: CGSize(width: 15.4 * unit, height: 9 * unit))
            }
            let fit = min(1, (size.width - 2 * margin) / max(box.width, 1), (size.height - 2 * margin) / max(box.height, 1))
            box = CGSize(width: box.width * fit, height: box.height * fit)
            // Always whole inside the picture, also when the script puts it too near an edge.
            let p = spot(t.at)
            let x = min(max(t.left ? p.x : p.x - box.width / 2, margin), size.width - margin - box.width)
            let y = min(max(p.y - box.height / 2, margin), size.height - margin - box.height)
            let rect = CGRect(x: x, y: y, width: box.width, height: box.height)
            if !insideAShape(rect) { // lines behind it make way
                var plate = layer
                for dot in things where dot.kind == .dot && dot.opacity > 0.05 { // …but the point that a letter names stays whole
                    let c = spot(dot.at), r = 0.17 * unit
                    plate.clip(to: Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), options: .inverse)
                }
                plate.fill(Path(roundedRect: rect.insetBy(dx: -0.08 * unit, dy: -0.04 * unit), cornerRadius: 0.08 * unit), with: .color(FilmStage.ground.opacity(0.78 * min(1, t.drawn * 2))))
            }
            if t.drawn < 1 { // written from left to right
                let edge = rect.minX + (rect.width + 0.8 * unit) * t.drawn
                layer.clipToLayer { mask in
                    mask.fill(Path(CGRect(x: rect.minX - unit, y: rect.minY - unit, width: edge - rect.minX + unit, height: rect.height + 2 * unit)),
                              with: .linearGradient(Gradient(colors: [.white, .clear]), startPoint: CGPoint(x: edge - 0.8 * unit, y: 0), endPoint: CGPoint(x: edge, y: 0)))
                }
            }
            if let image {
                layer.drawLayer { ink in
                    ink.draw(image, in: rect)
                    ink.blendMode = .sourceAtop
                    ink.fill(Path(rect.insetBy(dx: -1, dy: -1)), with: .color(colour(t.colour)))
                }
            } else if let text {
                layer.draw(text, in: rect)
            }
        }

        private func insideAShape(_ r: CGRect) -> Bool {
            things.contains { t in
                guard t.fill > 0.02, t.opacity > 0.05 else { return false }
                let c = spot(t.at)
                switch t.kind {
                case .rect: return CGRect(x: c.x - t.width * unit / 2, y: c.y - t.height * unit / 2, width: t.width * unit, height: t.height * unit).insetBy(dx: -4, dy: -4).contains(r)
                case .circle: return hypot(r.midX - c.x, r.midY - c.y) + r.width / 2 < t.radius * unit * 1.05
                default: return false
                }
            } || filled.contains { path in
                path.boundingRect.contains(r)
                    && [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)].allSatisfy { path.contains($0) }
            }
        }
    }

    /// A curve as unbroken pieces, in the numbers of its axes. A new piece begins where it has no value, and where it jumps
    /// from one side to the other through infinity (tan x). Far outside the picture it runs along a line just out of sight.
    static func runs(from a: Double, to b: Double, steps: Int, bottom: Double, top: Double, _ value: (Double) -> Double) -> [[CGPoint]] {
        let tall = top - bottom
        var runs: [[CGPoint]] = [], open = false, before = (x: 0.0, y: 0.0)
        for i in 0...steps {
            let x = a + (b - a) * Double(i) / Double(steps), y = value(x)
            guard y.isFinite else { open = false; continue }
            if open, abs(y - before.y) > tall / 2, !((y > top && before.y > top) || (y < bottom && before.y < bottom)) {
                // A steep part, or a pole? Look closer and closer at the jump: a steep part gets smaller, a pole gets larger.
                var l = before, r = (x: x, y: y)
                for _ in 0..<10 {
                    let m = (x: (l.x + r.x) / 2, y: value((l.x + r.x) / 2))
                    guard m.y.isFinite else { open = false; break }
                    if abs(m.y - l.y) > abs(r.y - m.y) { r = m } else { l = m }
                }
                if abs(r.y - l.y) > abs(y - before.y) * 1.01 { open = false }
            }
            let p = CGPoint(x: x, y: min(max(y, bottom - tall), top + tall))
            if open { runs[runs.count - 1].append(p) } else { runs.append([p]) }
            (open, before) = (true, (x, y))
        }
        return runs
    }

    /// Words with a stray `$…$` or `**` in them, as they should read.
    static func plain(_ s: String) -> String {
        let bare = s.replacingOccurrences(of: "**", with: "")
        guard bare.contains("\\") || bare.contains("$") else { return bare }
        return MathRender.inlinePieces(bare).map { piece in
            switch piece {
            case .text(let t): // a command without dollar signs, like \theta
                return t.replacing(#/\\[A-Za-z]+/#) { MathRender.fallbackText(String($0.output)) }
            case .inline(let m), .block(let m): return MathRender.fallbackText(m)
            case .auto(let m, _): return MathRender.fallbackText(m)
            }
        }.joined()
    }
}
