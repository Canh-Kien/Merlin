import SwiftUI

/// An answer: markdown text.
struct AnswerView: View {
    let text: String
    let streaming: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(Answer.pieces(text, hidePartial: streaming).enumerated()), id: \.offset) { _, piece in
                switch piece {
                case .text(let t):
                    MarkdownText(text: t.trimmingCharacters(in: .newlines), streaming: streaming)
                case .covered(let t, let done):
                    CoveredAnswer(text: t, done: done)
                case .film(let script, let done):
                    FilmCard(script: script, done: done)
                }
            }
        }
    }
}

/// The answer to a practice question, covered until you ask for it, so that you try first.
struct CoveredAnswer: View {
    let text: String
    let done: Bool
    @State private var open: Bool
    @Environment(\.answerToggled) private var toggled

    init(text: String, done: Bool, open: Bool = false) {
        self.text = text
        self.done = done
        _open = State(initialValue: open)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                toggled()
                withAnimation(Motion.animation(Motion.functional)) { open.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(open ? 90 : 0))
                        .frame(width: 12)
                    Text(!done ? "Writing the answer…" : open ? "Hide answer" : "Show answer").font(.geist(12.5, .medium))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(done ? Theme.ink.color : Theme.inkSecondary.color)
                .padding(.horizontal, 12).frame(height: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .disabled(!done)
            if open && done {
                AnswerView(text: text, streaming: false)
                    .padding(.horizontal, 12).padding(.top, 2).padding(.bottom, 12)
                    .transition(.opacity)
            }
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.cardFill.color))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.cardBorder.color, lineWidth: 1))
    }
}

/// Called just before a covered answer opens or closes, so the chat stays where you are reading.
private struct AnswerToggledKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    var answerToggled: () -> Void {
        get { self[AnswerToggledKey.self] }
        set { self[AnswerToggledKey.self] = newValue }
    }
}
