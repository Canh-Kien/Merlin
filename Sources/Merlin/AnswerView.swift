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
                }
            }
        }
    }
}
