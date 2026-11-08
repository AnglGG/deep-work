import AppKit

/// Feeds `MacUsageLog` from NSWorkspace notifications and the system idle time.
///
/// Needs no Accessibility permission: it reads only the frontmost app's bundle ID and name and
/// the seconds since the last input event. Idle is polled every 30 s, only while recording and
/// awake; sleep, screen sleep, screen lock and session switches suspend the log. With a `queue`, every
/// log write runs there (the queue that also reads the log); the system values are taken on the caller.
public final class MacUsageRecorder {
    public static let pollInterval: TimeInterval = 30

    private enum Pause: Hashable { case sleep, screens, lock, session }

    public private(set) var lastError: Error?
    private let log: MacUsageLog
    private let clock: () -> Date
    private let secondsSinceInput: () -> TimeInterval
    private let frontmostApp: () -> UsageApp?
    private let workspace: NotificationCenter
    private let system: NotificationCenter
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var pauses: Set<Pause> = []
    private var timer: Timer?
    private let queue: DispatchQueue?

    public init(log: MacUsageLog,
                clock: @escaping () -> Date = Date.init,
                secondsSinceInput: @escaping () -> TimeInterval = MacUsageRecorder.systemSecondsSinceInput,
                frontmostApp: @escaping () -> UsageApp? = MacUsageRecorder.systemFrontmostApp,
                workspaceNotifications: NotificationCenter = NSWorkspace.shared.notificationCenter,
                systemNotifications: NotificationCenter = DistributedNotificationCenter.default(),
                queue: DispatchQueue? = nil) {
        self.log = log; self.queue = queue
        self.clock = clock
        self.secondsSinceInput = secondsSinceInput
        self.frontmostApp = frontmostApp
        workspace = workspaceNotifications
        system = systemNotifications
    }

    deinit { stop() }

    public var isRecording: Bool { !observers.isEmpty }

    public func start() {
        guard !isRecording else { return }
        observe(workspace, NSWorkspace.didActivateApplicationNotification) { [unowned self] note in
            let running = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let app = running.map(Self.usageApp) ?? self.frontmostApp()
            self.record { log, now, input in try log.frontmostChanged(app, at: now, lastInput: input) }
        }
        let pairs: [Pause: (pause: Notification.Name, resume: Notification.Name)] = [
            .sleep: (NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification),
            .screens: (NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification),
            .session: (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification),
            .lock: (Notification.Name("com.apple.screenIsLocked"), Notification.Name("com.apple.screenIsUnlocked"))
        ]
        for (reason, names) in pairs {
            let center = reason == .lock ? system : workspace
            observe(center, names.pause) { [unowned self] _ in self.pause(reason) }
            observe(center, names.resume) { [unowned self] _ in self.resume(reason) }
        }
        let now = clock(), app = frontmostApp()
        attempt { try $0.resume(app, at: now) }
        schedule()
    }

    public func stop() {
        guard isRecording else { return }
        for (center, observer) in observers { center.removeObserver(observer) }
        observers = []
        timer?.invalidate()
        timer = nil
        if pauses.isEmpty { record { log, now, input in try log.suspend(at: now, lastInput: input) } }
        pauses = []
    }

    /// One idle check now; the timer calls it every `pollInterval` seconds.
    public func poll() {
        guard isRecording, pauses.isEmpty else { return }
        record { log, now, input in try log.tick(at: now, lastInput: input) }
    }

    public static func systemSecondsSinceInput() -> TimeInterval {
        // kCGAnyInputEventType: keyboard, mouse, trackpad and tablet; no Accessibility needed.
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    public static func systemFrontmostApp() -> UsageApp? {
        NSWorkspace.shared.frontmostApplication.flatMap(usageApp)
    }

    private static func usageApp(_ running: NSRunningApplication) -> UsageApp? {
        running.bundleIdentifier.map { UsageApp(bundleID: $0, name: running.localizedName) }
    }

    private func pause(_ reason: Pause) {
        if pauses.isEmpty {
            record { log, now, input in try log.suspend(at: now, lastInput: input) }
            timer?.invalidate()
            timer = nil
        }
        pauses.insert(reason)
    }

    private func resume(_ reason: Pause) {
        guard pauses.remove(reason) != nil, pauses.isEmpty else { return }
        let now = clock(), app = frontmostApp()
        attempt { try $0.resume(app, at: now) }
        schedule()
    }

    private func schedule() {
        timer?.invalidate()
        let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in self?.poll() }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name,
                         _ handler: @escaping (Notification) -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: nil, using: handler)))
    }

    private func record(_ work: @escaping (MacUsageLog, Date, Date) throws -> Void) {
        let now = clock(), input = now.addingTimeInterval(-max(0, secondsSinceInput()))
        attempt { try work($0, now, input) }
    }

    private func attempt(_ work: @escaping (MacUsageLog) throws -> Void) {
        let log = self.log
        guard let queue else {
            do { try work(log); lastError = nil } catch { lastError = error }
            return
        }
        queue.async { [weak self] in
            var failure: Error?
            do { try work(log) } catch { failure = error }
            DispatchQueue.main.async { self?.lastError = failure }
        }
    }
}
