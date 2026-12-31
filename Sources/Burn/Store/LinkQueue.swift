import Foundation

/// Holds `burn://` links until the app is ready for them. When a link is what launches Burn, macOS delivers it before
/// `applicationDidFinishLaunching`, while there is no panel yet to act on.
@MainActor
final class LinkQueue {
    private var waiting: [URL] = []
    private var handle: ((URL) -> Void)?

    func receive(_ urls: [URL]) {
        guard let handle else { waiting += urls; return }
        urls.forEach(handle)
    }

    /// The app is up: runs what came early, in order, and everything after that straight away.
    func open(with handle: @escaping (URL) -> Void) {
        self.handle = handle
        let early = waiting
        waiting = []
        early.forEach(handle)
    }
}
