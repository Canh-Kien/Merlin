import Foundation

/// The app is called Askling (2026-12-24); before that it was Merlin, and before that Margin. Only the name you see changed.
/// Its data folder, its settings, its identifier and "Documents/Merlin Notes" keep the old name, so nothing you saved moves.
enum AppName {
    static let shown = "Askling"

    /// The name in macOS's own permission lists: the app file's name, so the words here match what you see there.
    static var inSystemSettings: String {
        Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main.bundleURL.deletingPathExtension().lastPathComponent : shown
    }
}
