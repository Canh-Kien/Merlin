import Network

/// Whether this Mac has a network connection at all, so a chat can say so in seconds instead of waiting for an answer that
/// can't come. It only listens to macOS; it sends nothing.
enum Internet {
    static let offMessage = "No internet connection"
    private static let monitor = NWPathMonitor()
    private static var watching = false

    static func watch() {
        guard !watching else { return }
        watching = true
        monitor.start(queue: .global(qos: .utility))
    }

    static var isOff: Bool { watching && monitor.currentPath.status == .unsatisfied }

    /// Whether an error from the `claude` command means that it could not reach the internet.
    static func isOff(in error: String) -> Bool {
        error.lowercased().range(of: #"enotfound|econnrefused|enetunreach|eai_again|fetch failed|unable to connect|network is unreachable|internet connection|connection error"#,
                                 options: .regularExpression) != nil
    }
}
