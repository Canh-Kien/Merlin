import AppKit
import SwiftUI
import WebKit

// Pictures in answers. Claude can't paint pixels: it draws by writing SVG, and an answer that holds one shows the picture.

// MARK: - Finding and cleaning

enum Drawing {
    enum Part: Equatable {
        case prose(String)
        case code(String)
        /// `done` false: it is still being written.
        case picture(svg: String, done: Bool)
    }

    /// An SVG written straight into the text: it starts a line and has attributes, so a sentence about the <svg> tag is left alone.
    private static let bare = try! NSRegularExpression(pattern: #"^[ \t]*(<svg\s[^>]*>.*?</svg\s*>)"#,
                                                       options: [.anchorsMatchLines, .dotMatchesLineSeparators, .caseInsensitive])
    private static let bareOpen = try! NSRegularExpression(pattern: #"^[ \t]*<svg\s.*\z"#,
                                                           options: [.anchorsMatchLines, .dotMatchesLineSeparators, .caseInsensitive])

    /// An answer's text cut into prose, code and pictures.
    static func parts(_ text: String, streaming: Bool = false) -> [Part] {
        let pieces = text.components(separatedBy: "```")
        var out: [Part] = []
        for (i, piece) in pieces.enumerated() {
            let isLast = i == pieces.count - 1
            guard i % 2 == 1 else {
                let words = piece.trimmingCharacters(in: .newlines)
                if !words.isEmpty { out += prose(words, streaming: streaming && isLast) }
                continue
            }
            if isLast && streaming && !piece.contains("\n") { continue } // the block's language is still being typed
            guard let code = MarkdownText.segments("```" + piece).first?.text else { continue }
            let body = afterPreamble(code)
            if isPicture(body) {
                out.append(.picture(svg: body, done: true)) // (also when the answer ended before the block's last line)
            } else if isLast && streaming, "<svg".hasPrefix(body.prefix(4).lowercased()) {
                // Held back until its first tag is whole: then its shape is known.
                if opens(body) { out.append(.picture(svg: body, done: false)) } else if body.count > 4, !startsTag(body) { out.append(.code(code)) }
            } else {
                out.append(.code(code))
            }
        }
        return out
    }

    private static func prose(_ text: String, streaming: Bool) -> [Part] {
        guard text.range(of: "<svg", options: .caseInsensitive) != nil else { return [.prose(text)] }
        let ns = text as NSString
        var out: [Part] = []
        var from = 0
        func add(upTo end: Int) {
            let piece = ns.substring(with: NSRange(location: from, length: end - from)).trimmingCharacters(in: .newlines)
            if !piece.isEmpty { out.append(.prose(piece)) }
        }
        for m in bare.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            add(upTo: m.range.location)
            out.append(.picture(svg: ns.substring(with: m.range(at: 1)), done: true))
            from = NSMaxRange(m.range)
        }
        if streaming, let m = bareOpen.firstMatch(in: text, range: NSRange(location: from, length: ns.length - from)) {
            add(upTo: m.range.location)
            out.append(.picture(svg: ns.substring(with: m.range).trimmingCharacters(in: .whitespaces), done: false))
            return out
        }
        add(upTo: ns.length)
        return out
    }

    /// Without the XML line, DOCTYPE and comments an SVG file may start with.
    private static func afterPreamble(_ code: String) -> String {
        var rest = code[...].drop(while: \.isWhitespace)
        while true {
            let end: String
            if rest.hasPrefix("<?xml") { end = "?>" } else if rest.hasPrefix("<!--") { end = "-->" } else if rest.lowercased().hasPrefix("<!doctype svg") { end = ">" } else { break }
            guard let r = rest.range(of: end) else { break }
            rest = rest[r.upperBound...].drop(while: \.isWhitespace)
        }
        return rest.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func startsTag(_ body: String) -> Bool {
        body.prefix(4).lowercased() == "<svg" && (body.dropFirst(4).first.map { $0.isWhitespace || $0 == ">" } ?? true)
    }

    private static func opens(_ body: String) -> Bool { startsTag(body) && body.contains(">") }

    /// The whole block is one SVG, not a web page that has one in it.
    private static func isPicture(_ body: String) -> Bool {
        startsTag(body) && body.suffix(12).lowercased().range(of: #"</svg\s*>\z"#, options: .regularExpression) != nil
    }

    /// The answer is a picture with a sentence or two, and not much more.
    static func isMostlyPicture(_ answer: String, streaming: Bool) -> Bool {
        guard answer.range(of: "<svg", options: .caseInsensitive) != nil else { return false }
        var pictures = 0, words = 0
        for part in parts(answer, streaming: streaming) {
            switch part {
            case .picture: pictures += 1
            case .prose(let t), .code(let t): words += t.count
            }
        }
        return pictures > 0 && words < 300
    }

    /// The text with each picture as a few words, for prompts, search and copying: "[Picture: A cat with a heart]".
    static func withoutPictures(_ text: String) -> String {
        guard text.range(of: "<svg", options: .caseInsensitive) != nil else { return text }
        if Answer.pieces(text).contains(where: { if case .film = $0 { return true } else { return false } }) { return Answer.plainText(text) } // (a video's pictures belong to its script)
        return parts(text).map { part in
            switch part {
            case .prose(let t): return t
            case .code(let t): return "```\n\(t)\n```"
            case .picture(let svg, _): return "[Picture\(title(svg).map { ": " + $0 } ?? "")]"
            }
        }.joined(separator: "\n\n")
    }

    /// What the picture is called, from its <title>.
    static func title(_ svg: String) -> String? {
        guard let r = svg.range(of: #"<title[^>]*>[^<]+"#, options: [.regularExpression, .caseInsensitive]),
              let start = svg[r].firstIndex(of: ">") else { return nil }
        var t = String(svg[svg.index(after: start)..<r.upperBound])
        for (code, sign) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"), ("&amp;", "&")] { t = t.replacingOccurrences(of: code, with: sign) }
        t = t.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return t.isEmpty ? nil : String(t.prefix(80))
    }

    /// Width ÷ height, from the opening tag (so it is known long before the picture is finished). Square when it doesn't say.
    static func aspect(_ svg: String) -> CGFloat {
        guard let tag = svg.range(of: #"<svg\b[^>]*>?"#, options: [.regularExpression, .caseInsensitive]).map({ String(svg[$0]) }) else { return 1 }
        func value(_ name: String) -> String? {
            guard let r = tag.range(of: "\\s\(name)\\s*=\\s*[\"'][^\"']*[\"']", options: [.regularExpression, .caseInsensitive]) else { return nil }
            return tag[r].split(whereSeparator: { "\"'".contains($0) }).dropFirst().first.map(String.init)
        }
        let box = (value("viewBox") ?? "").split(whereSeparator: { " ,\n\t".contains($0) }).compactMap { Double($0) }
        var w = 0.0, h = 0.0
        if box.count == 4 { (w, h) = (box[2], box[3]) } else {
            w = Double((value("width") ?? "").replacingOccurrences(of: "px", with: "")) ?? 0
            h = Double((value("height") ?? "").replacingOccurrences(of: "px", with: "")) ?? 0
        }
        guard w > 0, h > 0, w.isFinite, h.isFinite else { return 1 }
        return CGFloat(min(max(w / h, 0.25), 4))
    }

    /// All that a picture may hold. Anything else is dropped: scripts, pages, images, animation, and HTML such as <meta>, which
    /// could send the page somewhere. (<title> and <desc> too: HTML may stand in them, and they don't draw anything.)
    private static let shapes: Set<String> = [
        "svg", "g", "defs", "symbol", "use", "a", "switch", "path", "rect", "circle", "ellipse", "line", "polyline", "polygon",
        "text", "tspan", "textpath", "marker", "lineargradient", "radialgradient", "stop", "pattern", "clippath", "mask", "style", "filter",
        "feblend", "fecolormatrix", "fecomponenttransfer", "fecomposite", "feconvolvematrix", "fediffuselighting", "fedisplacementmap",
        "fedistantlight", "fedropshadow", "feflood", "fefunca", "fefuncb", "fefuncg", "fefuncr", "fegaussianblur", "femerge", "femergenode",
        "femorphology", "feoffset", "fepointlight", "fespecularlighting", "fespotlight", "fetile", "feturbulence",
    ]

    /// HTML's names for signs, which XML doesn't know.
    private static let signs: [String: String] = [
        "nbsp": "\u{A0}", "rarr": "→", "larr": "←", "uarr": "↑", "darr": "↓", "harr": "↔", "rArr": "⇒", "deg": "°", "times": "×", "divide": "÷",
        "minus": "−", "plusmn": "±", "middot": "·", "bull": "•", "ndash": "–", "mdash": "—", "hellip": "…", "le": "≤", "ge": "≥", "ne": "≠",
        "asymp": "≈", "infin": "∞", "radic": "√", "sum": "∑", "int": "∫", "pi": "π", "theta": "θ", "alpha": "α", "beta": "β", "gamma": "γ",
        "delta": "δ", "Delta": "Δ", "lambda": "λ", "mu": "μ", "sigma": "σ", "omega": "ω", "Omega": "Ω", "sup2": "²", "sup3": "³", "frac12": "½",
        "pound": "£", "euro": "€", "copy": "©", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "eacute": "é",
    ]

    /// Reads the SVG as XML (no DTD, no outside entities) and keeps only `shapes`, without on… attributes and without any link
    /// or url(…) that isn't to a part of the picture itself.
    /// Nil when it isn't well-formed, or isn't an SVG.
    static func clean(_ svg: String) -> String? {
        guard svg.utf8.count < 600_000 else { return nil }
        var text = svg.trimmingCharacters(in: .whitespacesAndNewlines)
        for (name, sign) in signs where text.contains("&\(name);") { text = text.replacingOccurrences(of: "&\(name);", with: sign) }
        // What Claude writes isn't always strict XML: a comment with "--" in it, or a bare & or < in a label ("x < 5").
        for (pattern, to) in [(#"<!--[\s\S]*?-->"#, ""), (#"<\?xml[^>]*\?>"#, ""), (#"<!DOCTYPE[^>\[]*(\[[\s\S]*?\])?\s*>"#, ""), (#"<(?=[\s\d=])"#, "&lt;"),
                              (#"&(?!(?:amp|lt|gt|quot|apos|#\d+|#x[0-9a-fA-F]+);)"#, "&amp;")] {
            text = text.replacingOccurrences(of: pattern, with: to, options: [.regularExpression, .caseInsensitive])
        }
        if text.contains("xlink:"), !text.contains("xmlns:xlink"), let r = text.range(of: "<svg", options: .caseInsensitive) {
            text.insert(contentsOf: " xmlns:xlink=\"http://www.w3.org/1999/xlink\"", at: r.upperBound)
        }
        guard let doc = try? XMLDocument(xmlString: text, options: [.nodeLoadExternalEntitiesNever, .nodePreserveWhitespace]),
              let root = doc.rootElement(), root.localName?.lowercased() == "svg" else { return nil }
        func reachesOut(_ value: String) -> Bool {
            let v = value.lowercased()
            return v.contains("javascript:") || v.contains("@import") || v.contains("\\") // (an escape can spell either)
                || v.contains("image-set(") || v.contains("src(")
                || v.range(of: #"url\(\s*(?!\s*['"]?#)"#, options: .regularExpression) != nil
        }
        func scrub(_ element: XMLElement) {
            for child in element.children ?? [] {
                if let e = child as? XMLElement {
                    if shapes.contains((e.localName ?? "").lowercased()) { scrub(e) } else { e.detach() }
                } else if child.kind == .text { // (written again as plain text: CDATA reads differently in a web page)
                    let words = XMLNode.text(withStringValue: child.stringValue ?? "") as? XMLNode
                    let place = child.index
                    child.detach()
                    if let words { element.insertChild(words, at: place) }
                } else {
                    child.detach()
                }
            }
            for attribute in element.attributes ?? [] {
                guard let name = attribute.name else { continue }
                let local = (attribute.localName ?? name).lowercased()
                let value = (attribute.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if local.hasPrefix("on") || reachesOut(value) || (["href", "src"].contains(local) && !value.hasPrefix("#")) {
                    element.removeAttribute(forName: name)
                }
            }
            if (element.localName ?? "").lowercased() == "style", reachesOut(element.stringValue ?? "") { element.setChildren(nil) }
        }
        scrub(root)
        // It fills whatever box it is drawn in, so it needs a viewBox: made from its width and height when it has none.
        func number(_ name: String) -> Double? {
            root.attribute(forName: name)?.stringValue.flatMap { Double($0.replacingOccurrences(of: "px", with: "")) }.flatMap { $0 > 0 ? $0 : nil }
        }
        if root.attribute(forName: "viewBox") == nil, let w = number("width"), let h = number("height"),
           let box = XMLNode.attribute(withName: "viewBox", stringValue: "0 0 \(w) \(h)") as? XMLNode {
            root.addAttribute(box)
        }
        root.removeAttribute(forName: "width")
        root.removeAttribute(forName: "height")
        return root.xmlString(options: [.nodeCompactEmptyElement])
    }

    /// The page the picture is drawn on. The policy lets nothing load, whatever `clean` may have missed.
    /// `clear`: no paper under it (for a picture in a video).
    static func page(_ cleaned: String, clear: Bool = false) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8">\
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">\
        <style>html,body{margin:0;background:\(clear ? "transparent" : "#fff");overflow:hidden}body{font-family:system-ui}\
        body>svg{display:block;width:100vw!important;height:100vh!important;max-width:none!important;max-height:none!important}\
        *{animation:none!important;transition:none!important}</style></head><body>\(cleaned)</body></html>
        """
    }

    static func png(_ image: NSImage) -> Data? {
        image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])
    }

    /// "A cat with a heart.png"
    static func fileName(_ title: String?) -> String {
        let safe = (title ?? "").components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>\n")).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return (safe.isEmpty ? "\(AppName.shown) picture" : safe) + ".png"
    }
}

// MARK: - Drawing it

/// Turns an SVG into a picture in a web view that is never on screen: scripts off, nothing loaded, one at a time.
/// (NSImage reads SVG too, but loses arrowheads, fonts and shadows.)
@MainActor
final class DrawingRenderer {
    static let shared = DrawingRenderer(clear: false)
    /// Without paper, and without a cache: the layers of the pictures in a video (`FilmArt` keeps those).
    static let clear = DrawingRenderer(clear: true)
    private let isClear: Bool
    /// The longest side in points. The picture has the screen's pixels, so twice that on a Retina display.
    nonisolated static let side: CGFloat = 900

    private let cache = NSCache<NSString, NSImage>()
    private var running: [String: Task<NSImage?, Never>] = [:]
    private var last: Task<NSImage?, Never>?
    private var web: WKWebView?
    private let loader = PageLoader() // for as long as there is a web view: it refuses every other page
    private var idle: Task<Void, Never>?

    private init(clear: Bool) {
        isClear = clear
        cache.countLimit = 12
    }

    func cached(_ svg: String) -> NSImage? { cache.object(forKey: svg as NSString) }

    /// Nil when it can't be drawn (the caller shows the code instead).
    func image(for svg: String, side: CGFloat = DrawingRenderer.side) async -> NSImage? {
        if let done = cached(svg) { return done }
        if let task = running[svg] { return await task.value }
        let before = last
        let task = Task<NSImage?, Never> { [weak self] in
            _ = await before?.value
            let image = await self?.draw(svg, side)
            if let image, self?.isClear == false { self?.cache.setObject(image, forKey: svg as NSString) }
            self?.running[svg] = nil
            return image
        }
        running[svg] = task
        last = task
        return await task.value
    }

    private func draw(_ svg: String, _ side: CGFloat) async -> NSImage? {
        guard let cleaned = Drawing.clean(svg) else { return nil }
        idle?.cancel()
        let aspect = Drawing.aspect(svg)
        let size = aspect >= 1 ? CGSize(width: side, height: (side / aspect).rounded()) : CGSize(width: (side * aspect).rounded(), height: side)
        let view = web ?? Self.makeWebView()
        if isClear { view.setValue(false, forKey: "drawsBackground") }
        web = view
        view.navigationDelegate = loader
        view.frame = CGRect(origin: .zero, size: size)
        var image: NSImage?
        if await loader.load(Drawing.page(cleaned, clear: isClear), in: view) {
            image = await loader.snapshot(of: view)
            if image == nil { web = nil }
        } else {
            web = nil // stuck or crashed: the next picture gets a new one
        }
        idle = Task { [weak self] in // the web process is only kept for a while
            try? await Task.sleep(for: .seconds(30))
            if !Task.isCancelled { self?.web = nil }
        }
        return image
    }

    private static func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        return WKWebView(frame: .zero, configuration: config)
    }
}

/// Waits for one page. False when it fails, crashes, or takes more than 15 seconds.
@MainActor
private final class PageLoader: NSObject, WKNavigationDelegate {
    private var waiting: CheckedContinuation<Bool, Never>?
    private var shot: CheckedContinuation<NSImage?, Never>?
    private var shots = 0
    /// The page we are about to give it may load, once.
    private var mayLoad = false

    func load(_ html: String, in view: WKWebView) async -> Bool {
        let limit = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled { self?.finish(false) }
        }
        defer { limit.cancel() }
        return await withCheckedContinuation { c in
            waiting = c
            mayLoad = true
            view.loadHTMLString(html, baseURL: nil)
        }
    }

    /// Also given up after 15 seconds, or every later picture would wait behind it.
    func snapshot(of view: WKWebView) async -> NSImage? {
        await withCheckedContinuation { (c: CheckedContinuation<NSImage?, Never>) in
            shot = c
            shots += 1
            let mine = shots
            view.takeSnapshot(with: nil) { [weak self] image, _ in self?.finish(mine, image) }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(15))
                self?.finish(mine, nil)
            }
        }
    }

    private func finish(_ number: Int, _ image: NSImage?) {
        guard number == shots else { return }
        shot?.resume(returning: image)
        shot = nil
    }

    private func finish(_ ok: Bool) {
        waiting?.resume(returning: ok)
        waiting = nil
    }

    /// Only the page we gave it: it can't go anywhere else.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        let ours = mayLoad && action.request.url?.absoluteString == "about:blank"
        if ours { mayLoad = false }
        decisionHandler(ours ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(true) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(false) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(false) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { finish(false) }
}

// MARK: - In the answer

private let raised = Theme.surfaceRaised.color
private let hair = Theme.hairline.color
private let inkColor = Theme.ink.color

/// What the window around an answer can do with a picture in it.
struct PictureActions {
    /// Shows it large. Nil: there is no room for that here.
    var zoom: ((NSImage) -> Void)?
    var save: (NSImage, String) -> Void = { image, name in
        NSApp.activate() // or the file name may not get the keyboard
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [.png]
        if panel.runModal() == .OK, let url = panel.url { PictureActions.write(image, to: url) }
    }

    static func write(_ image: NSImage, to url: URL) {
        do { try Drawing.png(image)?.write(to: url) } catch { NSAlert(error: error).runModal() }
    }
}

private struct PictureActionsKey: EnvironmentKey {
    static let defaultValue = PictureActions()
}

extension EnvironmentValues {
    var pictureActions: PictureActions {
        get { self[PictureActionsKey.self] }
        set { self[PictureActionsKey.self] = newValue }
    }
}

/// A picture Claude drew, with Copy, Save and its code. Its space is held from the first line on, so nothing jumps when it is ready.
struct DrawingCard: View {
    let svg: String
    let done: Bool
    @Environment(\.pictureActions) private var actions
    @State private var image: NSImage?
    @State private var failed = false
    @State private var showsCode = false
    @State private var copied = false

    /// As wide as the answer, but no more than 560 wide or 440 high.
    static func width(aspect: CGFloat) -> CGFloat { min(560, 440 * aspect) }

    var body: some View {
        let shown = image ?? (done ? DrawingRenderer.shared.cached(svg) : nil)
        let title = Drawing.title(svg)
        VStack(alignment: .leading, spacing: 10) {
            if !failed {
                picture(shown, title: title)
            }
            if let shown {
                HStack(spacing: 16) {
                    Button { copy(shown) } label: { Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") }
                        .help("Copy the picture")
                    Button { actions.save(shown, Drawing.fileName(title)) } label: { Label("Save", systemImage: "square.and.arrow.down") }
                        .help("Save the picture as a PNG file")
                    Button { showsCode.toggle() } label: { Label(showsCode ? "Hide code" : "Code", systemImage: "chevron.left.forwardslash.chevron.right") }
                        .help("The SVG code of the picture")
                }
                .buttonStyle(GhostStyle())
            }
            if failed || showsCode { CodeBox(text: svg) }
        }
        .task(id: done ? svg : "") {
            guard done else { return }
            let drawn = await DrawingRenderer.shared.image(for: svg)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.still ? nil : Motion.animation(Motion.functional)) {
                image = drawn
                failed = drawn == nil
            }
        }
    }

    @ViewBuilder private func picture(_ shown: NSImage?, title: String?) -> some View {
        let aspect = Drawing.aspect(svg)
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
        let face = ZStack {
            shape.fill(Theme.cardInset.color)
            if let shown {
                Image(nsImage: shown).resizable().interpolation(.high).transition(.opacity)
            } else {
                ShimmerText(text: "Drawing…")
            }
        }
        .aspectRatio(aspect, contentMode: .fit)
        .frame(maxWidth: Self.width(aspect: aspect))
        .clipShape(shape)
        .overlay(shape.strokeBorder(hair, lineWidth: 1))
        .contentShape(shape)

        if let shown, let zoom = actions.zoom {
            Button { zoom(shown) } label: { face }
                .buttonStyle(.plain).focusable(false)
                .help("Click to see it larger")
                .accessibilityLabel("Picture: \(title ?? "drawn by Claude")").accessibilityHint("Shows it larger")
        } else {
            face.accessibilityElement(children: .ignore)
                .accessibilityLabel(shown == nil ? "Drawing a picture" : "Picture: \(title ?? "drawn by Claude")")
        }
    }

    private func copy(_ image: NSImage) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }
}

/// Code in an answer.
struct CodeBox: View {
    let text: String
    @Environment(\.onCard) private var onCard

    var body: some View {
        Text(text)
            .font(.mCode)
            .foregroundStyle(inkColor)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous).fill(onCard ? Theme.cardInset.color : raised))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous).strokeBorder(hair, lineWidth: 1))
    }
}
