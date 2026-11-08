import Foundation
import ActivityDomain

/// The Mac usage log on its own serial queue: opening it (recovery and prune), the recorder's writes and the
/// planner's reads all run there, never on the main thread. The opened log is handed over on the main thread.
final class OrganizerUsageLog: @unchecked Sendable {
    let queue = DispatchQueue(label: "deepwork.organizer.mac-usage", qos: .utility)
    /// Touched only on `queue`.
    private var log: MacUsageLog?
    @MainActor private var opened: MacUsageLog?
    @MainActor private var handler: ((MacUsageLog) -> Void)?

    init(directory: URL, now: @escaping @Sendable () -> Date = Date.init) {
        queue.async { [self] in
            guard let value = try? MacUsageLog(directory: directory, now: now()) else { return }
            log = value
            DispatchQueue.main.async { MainActor.assumeIsolated { self.deliver(value) } }
        }
    }

    /// `handler` runs on the main thread once the log is open (now, if it already is).
    @MainActor func onOpen(_ handler: @escaping (MacUsageLog) -> Void) {
        if let opened { handler(opened) } else { self.handler = handler }
    }
    @MainActor private func deliver(_ value: MacUsageLog) { opened = value; handler?(value); handler = nil }

    /// Called by the planner's detached reads; it waits only for this queue.
    func intervals(_ start: Date, _ end: Date) -> [UsageInterval] {
        assert(!Thread.isMainThread, "Mac usage is read off the main thread")
        return queue.sync { (try? log?.intervals(from: start, to: end)) ?? [] }
    }
}
