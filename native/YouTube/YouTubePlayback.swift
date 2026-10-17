import Foundation

/// Operations supplied by the player host; the shuffle policy has no WebKit dependency.
struct YouTubePlayback {
    let connectionTimeout: TimeInterval
    let load: (String) -> Void
    let evaluate: (String, @escaping @MainActor @Sendable (Any?, Error?) -> Void) -> Void
    let stop: () -> Void
}
