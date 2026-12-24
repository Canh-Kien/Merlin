import Foundation

// Everything about which AI answers is in this file: the models, their ids, which one does which job, and how hard it thinks.
// A new model: change it here. The two doors to it are `ClaudeSession` (a chat) and `ClaudeOneShot` (one small job).

enum ModelChoice: String, CaseIterable {
    case sonnet, haiku, opus

    var title: String {
        switch self {
        case .haiku: return "Haiku 5.5"
        case .sonnet: return "Sonnet 5.6"
        case .opus: return "Opus 5.6"
        }
    }

    /// The model every answer comes from, unless you pick another.
    static let answerID = "claude-sonnet-5-6"
    /// What the CLI is started with (`--model`): always the full id, never an alias such as "opus", which can move.
    var cliID: String {
        switch self {
        case .haiku: return "claude-haiku-5-5"
        case .sonnet: return Self.answerID
        case .opus: return "claude-opus-5-6"
        }
    }

    /// The order in menus and settings: from the lightest to the strongest.
    static let inOrder: [ModelChoice] = [.haiku, .sonnet, .opus]

    // Which model does which job.

    /// Chats, until you pick another one.
    static let chat = ModelChoice.sonnet
    /// Small jobs in the background: a chat's name, a sector's description.
    static let smallJob = ModelChoice.haiku
    /// Practice questions and videos need the strongest model. The other tools use Sonnet, whatever the settings say.
    static func forTool(_ tool: StudyTool) -> ModelChoice {
        switch tool {
        case .practice, .video: return .opus
        case .research, .simplify, .mark: return .sonnet
        }
    }
}

/// How long a normal chat thinks before it answers. The study tools choose for themselves.
enum ChatEffort: String, CaseIterable {
    case usual, low, medium, high

    var title: String { self == .usual ? "Automatic" : rawValue.capitalized }
    /// What the CLI gets with `--effort`. Automatic: nothing, so the model's own default counts.
    var cliValue: String? { self == .usual ? nil : rawValue }
}
