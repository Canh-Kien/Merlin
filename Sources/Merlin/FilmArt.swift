import AppKit

/// A drawn picture in a video: an SVG that stands before the scenes in the script. Each of its top-level groups is a layer, which
/// the film can show, dim or bring in by its name. 100 units of the SVG are 1 on the stage.
final class FilmArt: Equatable, @unchecked Sendable {
    struct Layer {
        let name: String
        let image: CGImage
        /// Where it stands in the picture, from 0 to 1, from the upper left.
        let box: CGRect
    }

    let svg: String
    /// Its size on the stage at zoom 1.
    let size: CGSize
    /// Nil until it is drawn. Empty: it can't be.
    @MainActor private(set) var layers: [Layer]?
    @MainActor private var drawing: Task<Void, Never>?

    static let most = 4, mostLayers = 14, longest = 120_000

    init(_ svg: String) {
        self.svg = svg
        let units = Self.units(svg)
        var scale = min(0.01, 14.8 / units.width, 7 / units.height)
        if max(units.width, units.height) * scale < 0.5 { scale = 2 / max(units.width, units.height) } // drawn like an icon
        size = CGSize(width: units.width * scale, height: units.height * scale)
    }

    static func == (a: FilmArt, b: FilmArt) -> Bool { a === b || a.svg == b.svg }

    private static func units(_ svg: String) -> CGSize {
        let whole = CGSize(width: 1480, height: 700)
        guard let r = svg.range(of: #"viewBox\s*=\s*["'][^"']*["']"#, options: .regularExpression) else { return whole }
        let n = svg[r].drop { $0 != "\"" && $0 != "'" }.dropFirst().dropLast().split { $0 == " " || $0 == "," }.compactMap { Double($0) }
        guard n.count == 4, n[2].isFinite, n[3].isFinite, n[2] > 0, n[3] > 0, n[2] < 1e5, n[3] < 1e5, n[2] / n[3] < 40, n[3] / n[2] < 40 else { return whole }
        return CGSize(width: n[2], height: n[3])
    }

    /// Takes the pictures out of a script: what is left are the lines of the scenes.
    static func take(from script: String) -> (art: [String: FilmArt], rest: String) {
        guard script.contains("<svg") else { return ([:], script) }
        let ns = script as NSString
        var art: [String: FilmArt] = [:], rest = script as NSString
        for m in block.matches(in: script, range: NSRange(location: 0, length: ns.length)).reversed() {
            rest = rest.replacingCharacters(in: m.range, with: "\n") as NSString
        }
        for m in block.matches(in: script, range: NSRange(location: 0, length: ns.length)).prefix(most) where m.range.length <= longest {
            let svg = ns.substring(with: m.range), open = svg.prefix { $0 != ">" }
            let id = open.range(of: #"\sid\s*=\s*["'][^"']+["']"#, options: .regularExpression).map { String(open[$0].drop { $0 != "\"" && $0 != "'" }.dropFirst().dropLast()) }
            art[id ?? "picture \(art.count + 1)"] = FilmArt(svg)
        }
        return (art, rest as String)
    }

    /// One that never ends stops where the scenes begin.
    private static let block = try! NSRegularExpression(pattern: #"<svg\b[\s\S]*?(?:</svg\s*>|(?=\n\s*\{\s*"(?:say|do|title)"))"#, options: .caseInsensitive)

    // MARK: Its layers

    /// The same picture once for each layer, with the others hidden, so that every layer keeps its gradients and its place.
    static func split(_ svg: String) -> [(name: String, svg: String)] {
        guard let cleaned = Drawing.clean(svg), let doc = try? XMLDocument(xmlString: cleaned, options: [.nodePreserveWhitespace]), let root = doc.rootElement() else { return [] }
        func parts(_ e: XMLElement) -> [XMLElement] {
            (e.children ?? []).compactMap { $0 as? XMLElement }.filter { !["defs", "style", "title", "desc"].contains(($0.localName ?? "").lowercased()) }
        }
        var all = parts(root)
        while all.count == 1, all[0].localName == "g", parts(all[0]).contains(where: { $0.attribute(forName: "id") != nil }) { all = parts(all[0]) } // one group round everything
        var groups: [(name: String, parts: [XMLElement])] = []
        for e in all {
            let name = e.localName == "g" ? e.attribute(forName: "id")?.stringValue ?? "" : ""
            if groups.count == mostLayers || (name.isEmpty && groups.last?.name.isEmpty == true) { groups[groups.count - 1].parts.append(e) } else { groups.append((name, [e])) }
        }
        return groups.map { group in
            let hidden = all.filter { e in !group.parts.contains { $0 === e } }
            var before: [String?] = []
            for e in hidden {
                before.append(e.attribute(forName: "style")?.stringValue)
                e.removeAttribute(forName: "style")
                if let off = XMLNode.attribute(withName: "style", stringValue: "display:none") as? XMLNode { e.addAttribute(off) }
            }
            defer {
                for (e, style) in zip(hidden, before) {
                    e.removeAttribute(forName: "style")
                    if let style, let old = XMLNode.attribute(withName: "style", stringValue: style) as? XMLNode { e.addAttribute(old) }
                }
            }
            return (group.name, root.xmlString(options: [.nodeCompactEmptyElement]))
        }
    }

    /// Draws the layers, unless they are there. About 30 ms for each.
    @MainActor func load() async {
        if layers != nil { return }
        let task = drawing ?? Task {
            var made: [Layer] = []
            for part in Self.split(svg) {
                let side = min(max(max(size.width, size.height) * 100, 300), 1300)
                guard let image = await DrawingRenderer.clear.image(for: part.svg, side: side), let whole = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                      let cut = Self.trim(whole) else { continue }
                made.append(Layer(name: part.name, image: cut.image, box: cut.box))
            }
            layers = made
            drawing = nil
        }
        drawing = task
        await task.value
    }

    @MainActor func unload() { if drawing == nil { layers = nil } }

    /// Only the part that isn't empty: ten layers as large as the stage would take far too much memory.
    static func trim(_ image: CGImage) -> (image: CGImage, box: CGRect)? {
        let step = 4, w = (image.width + step - 1) / step, h = (image.height + step - 1) / step
        guard w > 0, h > 0, let small = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return nil }
        small.interpolationQuality = .medium
        small.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = small.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var left = w, right = -1, top = h, bottom = -1
        for y in 0..<h { for x in 0..<w where data[y * w + x] > 1 { (left, right, top, bottom) = (min(left, x), max(right, x), min(top, y), max(bottom, y)) } }
        guard right >= left else { return nil } // nothing in it
        let box = CGRect(x: (left - 1) * step, y: (top - 1) * step, width: (right - left + 3) * step, height: (bottom - top + 3) * step)
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let cut = image.cropping(to: box), let own = CGContext(data: nil, width: cut.width, height: cut.height, bitsPerComponent: 8, bytesPerRow: 0,
                                                                     space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        own.draw(cut, in: CGRect(x: 0, y: 0, width: cut.width, height: cut.height))
        let W = CGFloat(image.width), H = CGFloat(image.height)
        return own.makeImage().map { ($0, CGRect(x: box.minX / W, y: box.minY / H, width: box.width / W, height: box.height / H)) }
    }
}

/// How bright each layer of a picture is: one value for all, and the layers that have their own.
struct FilmLights: Equatable {
    var rest = 1.0
    var own: [String: Double] = [:]

    subscript(_ name: String) -> Double { own[name] ?? rest }

    static func only(_ names: [String], others: Double) -> FilmLights { FilmLights(rest: others, own: Dictionary(names.map { ($0, 1) }, uniquingKeysWith: { a, _ in a })) }

    static func between(_ a: FilmLights, _ b: FilmLights, _ p: Double) -> FilmLights {
        guard a != b else { return b }
        var out = FilmLights(rest: a.rest + (b.rest - a.rest) * p)
        for name in Set(a.own.keys).union(b.own.keys) { out.own[name] = a[name] + (b[name] - a[name]) * p }
        return out
    }
}
