import AppKit
import SwiftUI

/// The chat card's look, for the Library window: a warm dark frosted surface, pill and round outline buttons, and the
/// pill composer. The Library is dark in light mode too, as the card is.
extension View {
    /// Dark inks, the card's colours for tables and code, and the card's tint. `frost` off: pictures (no blur to draw).
    func libraryLook(frost: Bool = true) -> some View {
        foregroundStyle(Theme.ink.color)
            .background {
                ZStack {
                    if frost { FrostedBackdrop() }
                    Theme.libraryTint.color
                }
                .ignoresSafeArea()
            }
            .environment(\.colorScheme, .dark)
            .environment(\.onCard, true)
    }

    /// A round outline button's face, like the card's header buttons.
    func roundOutline(size: CGFloat = 24, hovering: Bool = false) -> some View {
        frame(width: size, height: size)
            .background(Circle().fill(hovering ? Theme.cardFill.color : Color.clear))
            .overlay(Circle().strokeBorder(Theme.cardOutline.color, lineWidth: 1))
            .contentShape(Circle())
    }

    /// A pill button's face: an outline, or filled white with dark text (the one that is on, or the main action).
    func pillLook(height: CGFloat = 28, filled: Bool = false, hovering: Bool = false) -> some View {
        foregroundStyle(filled ? Theme.cardSolid.color : Theme.ink.color)
            .padding(.horizontal, 12)
            .frame(height: height)
            .background(Capsule(style: .circular).fill(filled ? Theme.ink.color : (hovering ? Theme.cardFill.color : Color.clear)))
            .overlay(Capsule(style: .circular).strokeBorder(filled ? Color.clear : Theme.cardOutline.color, lineWidth: 1))
            .contentShape(Capsule(style: .circular))
    }

    /// The card's composer: a soft filled pill whose outline brightens with focus.
    func composerPill(focused: Bool) -> some View {
        background(Capsule(style: .circular).fill(Theme.cardFill.color))
            .overlay(Capsule(style: .circular)
                .strokeBorder(focused ? Theme.cardOutline.color : Theme.cardBorder.color, lineWidth: 1))
    }
}

/// The card's send button: a white circle with a dark arrow; dim when there is nothing to send.
struct CardSendFace: View {
    let enabled: Bool

    var body: some View {
        Image(systemName: "arrow.up")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(enabled ? Theme.cardSolid.color : Theme.inkTertiary.color)
            .frame(width: 28, height: 28)
            .background(Circle().fill(enabled ? Theme.ink.color : Theme.cardFill.color))
            .contentShape(Circle())
    }
}

/// The blur behind the window.
struct FrostedBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        return effect
    }
    func updateNSView(_ effect: NSVisualEffectView, context: Context) {}
}
