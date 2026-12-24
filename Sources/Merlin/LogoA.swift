import AppKit
import SwiftUI

/// Logo A, the app's own logo: two equal beings on a dark tile, the yellow one upside down on the left, the off-white one
/// upright on the right. It stands on the app icon, in the menu bar, in the Library and beside highlighted words. The pair
/// in the chats (`Beings`) acts out what the answer is doing, so it keeps its own shape.
///
/// Every number is the drawing's own, on a 100 grid with y down. The eyes are not each other's mirror image: don't derive one
/// from the other.
enum LogoA {
    static let grid: CGFloat = 100
    /// The tile's corner. A plain round corner, not a "continuous" one.
    static let corner: CGFloat = 22.5
    /// What the two beings cover: the same margin on all four sides.
    static let beings = CGRect(x: 14, y: 14, width: 72, height: 72)
    static let eyeRadius: CGFloat = 8.6
    static let leftEye = CGPoint(x: 32.76, y: 29.41), rightEye = CGPoint(x: 72.6, y: 59.72)

    /// One being: a flat top, a straight inner side and a quarter-round foot. The right one is the left one, turned round.
    static func body(right: Bool) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 14, y: 14))
        path.addLine(to: CGPoint(x: 47.5, y: 14))
        path.addLine(to: CGPoint(x: 47.5, y: 30.9))
        path.addArc(center: CGPoint(x: 14, y: 30.9), radius: 33.5, startAngle: 0, endAngle: .pi / 2, clockwise: false)
        path.closeSubpath()
        guard right else { return path }
        var turn = CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: grid, ty: grid)
        return path.copy(using: &turn) ?? path
    }

    static func eye(right: Bool) -> CGRect {
        let c = right ? rightEye : leftEye
        return CGRect(x: c.x - eyeRadius, y: c.y - eyeRadius, width: eyeRadius * 2, height: eyeRadius * 2)
    }

    /// Draws on the 100 grid (y down). `oneColour`: only the beings, with holes for eyes, so whatever is behind shows through.
    private static func draw(in ctx: CGContext, oneColour: NSColor? = nil) {
        if oneColour == nil {
            ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: grid, height: grid), cornerWidth: corner, cornerHeight: corner, transform: nil))
            ctx.setFillColor(Theme.beingGround.dark.cgColor)
            ctx.fillPath()
        }
        for right in [false, true] {
            let you = Theme.beingYou.dark, merlin = Theme.beingMerlin.dark
            ctx.addPath(body(right: right))
            if oneColour != nil { ctx.addEllipse(in: eye(right: right)) }
            ctx.setFillColor((oneColour ?? (right ? merlin : you)).cgColor)
            ctx.fillPath(using: .evenOdd)
            guard oneColour == nil else { continue }
            ctx.setFillColor((right ? you : merlin).cgColor)
            ctx.fillEllipse(in: eye(right: right))
        }
    }

    /// The whole tile in `rect`. `yUp`: the context counts upwards, as AppKit images do.
    static func drawTile(in ctx: CGContext, rect: CGRect, yUp: Bool) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: yUp ? rect.maxY : rect.minY)
        ctx.scaleBy(x: rect.width / grid, y: (yUp ? -1 : 1) * rect.height / grid)
        draw(in: ctx)
        ctx.restoreGState()
    }

    /// The menu bar's version, tinted by macOS: no tile, one colour.
    static func menuBarImage() -> NSImage {
        let side: CGFloat = 16 // the beings without the tile's margin, so they are as tall as the other menu bar icons
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let k = side / beings.width
            ctx.translateBy(x: rect.midX - side / 2 - beings.minX * k, y: rect.midY + side / 2 + beings.minY * k)
            ctx.scaleBy(x: k, y: -k)
            draw(in: ctx, oneColour: .black)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = AppName.shown
        return image
    }

    /// The bare tile, edge to edge, for comparing it with the drawing.
    static func tileRep(pixels: Int) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep.rgba(pixelsWide: pixels, pixelsHigh: pixels),
              let ctx = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else { return nil }
        drawTile(in: ctx, rect: CGRect(x: 0, y: 0, width: pixels, height: pixels), yUp: true)
        ctx.flush()
        return rep
    }
}

/// Logo A in SwiftUI: the tile with both beings, never moving.
struct LogoATile: View {
    var size: CGFloat

    var body: some View {
        Canvas { context, area in
            context.withCGContext { LogoA.drawTile(in: $0, rect: CGRect(origin: .zero, size: area), yUp: false) }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true) // the words beside it, or the button around it, say what it is
    }
}
