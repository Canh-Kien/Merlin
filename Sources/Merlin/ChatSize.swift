import CoreGraphics

/// The four sizes of a chat. You pick one from the header; nothing is dragged. The first three have a fixed width and grow
/// with their answer up to a limit, then the answer area scrolls. Full screen takes the whole visible screen.
enum ChatSize: String, CaseIterable {
    case small, regular, large, full

    var title: String {
        switch self {
        case .small: return "Small"
        case .regular: return "Default"
        case .large: return "Large"
        case .full: return "Full Screen"
        }
    }

    var symbol: String {
        switch self {
        case .small: return "rectangle.compress.vertical"
        case .regular: return "rectangle.portrait"
        case .large: return "rectangle.expand.vertical"
        case .full: return "arrow.up.left.and.arrow.down.right"
        }
    }

    /// Full screen takes the window's width; this is only what it starts from.
    var width: CGFloat {
        switch self {
        case .small: return 350
        case .regular, .full: return 420
        case .large: return 620
        }
    }

    /// How tall the answer area grows before it scrolls, on a screen this tall (the header and the question box need the rest).
    func threadHeight(screen: CGFloat) -> CGFloat {
        let most: CGFloat
        switch self {
        case .small: most = 240
        case .regular, .full: most = 380
        case .large: most = 560
        }
        return max(160, min(most, screen - 240))
    }

    /// What a double-click on the header does. Leaving full screen always goes back to the default size.
    var toggled: ChatSize { self == .full ? .regular : .full }

    /// What new chats start at: the last size you picked, but never the full screen.
    static func start(saved: String?) -> ChatSize {
        guard let size = saved.flatMap(ChatSize.init(rawValue:)), size != .full else { return .regular }
        return size
    }
}

/// Where a chat may sit. Pure (no AppKit). Frames are in screen points, origin bottom-left.
enum ChatFrame {
    /// The strip along the top of the chat that moves the window.
    static let header: CGFloat = 56

    /// `frame` made to fit `screen`: no larger than it, and moved inside it, `margin` points from its edges when there is
    /// room (flush with the edge when there isn't).
    static func fit(_ frame: CGRect, into screen: CGRect, margin: CGFloat = 0) -> CGRect {
        let w = min(frame.width, screen.width), h = min(frame.height, screen.height)
        func place(_ v: CGFloat, _ size: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
            let m = hi - lo - size >= 2 * margin ? margin : 0
            return min(max(v, lo + m), max(lo + m, hi - size - m))
        }
        return CGRect(x: place(frame.minX, w, screen.minX, screen.maxX),
                      y: place(frame.maxY - h, h, screen.minY, screen.maxY), width: w, height: h)
    }
}
