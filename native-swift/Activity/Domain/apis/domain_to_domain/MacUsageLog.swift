import Foundation

/// Foreground-app usage on this Mac, cut by idle, sleep and lock, persisted per day.
///
/// Times come from the caller, so the rules are deterministic. `lastInput` is the time of the
/// most recent keyboard/mouse input. After `idleLimit` without input the open interval ends at
/// the last input; idle time never counts. The open interval is checkpointed to `open.json` on
/// every tick, so a crash or restart keeps usage up to the last checkpoint.
public final class MacUsageLog {
    public static let idleLimit: TimeInterval = 5 * 60
    public static let retentionDays = 90

    private struct Open: Codable {
        var app: UsageApp
        var start: Date
        var confirmed: Date
    }

    private let files: UsageDayFiles
    private let checkpointURL: URL
    private var foreground: UsageApp?
    private var open: Open?
    private var idleSince: Date?
    private var suspended = false
    private var prunedDay: Date

    public init(directory: URL, calendar: Calendar = .current, now: Date) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        files = UsageDayFiles(directory: directory, calendar: calendar)
        checkpointURL = directory.appendingPathComponent("open.json")
        prunedDay = calendar.startOfDay(for: now)
        if let data = try? Data(contentsOf: checkpointURL),
           let recovered = try? UsageDayFiles.decode(Open.self, from: data) {
            open = recovered
            try close(at: recovered.confirmed)
        }
        try? FileManager.default.removeItem(at: checkpointURL)
        try files.prune(now: now, keepingDays: Self.retentionDays)
    }

    /// The frontmost app changed (nil when it has no bundle ID).
    public func frontmostChanged(_ app: UsageApp?, at time: Date, lastInput: Date) throws {
        try advance(time, lastInput: lastInput)
        foreground = app
        guard !suspended else { return }
        if let current = open {
            guard current.app.bundleID != app?.bundleID else { return }
            try close(at: time)
            if let app { try begin(app, at: time) }
        } else if idleSince == nil, let app {
            try begin(app, at: time)
        }
    }

    /// Periodic idle check; also refreshes the restart checkpoint.
    public func tick(at time: Date, lastInput: Date) throws {
        try advance(time, lastInput: lastInput)
        let day = files.calendar.startOfDay(for: time)
        if day != prunedDay {
            prunedDay = day
            try files.prune(now: time, keepingDays: Self.retentionDays)
        }
    }

    /// Sleep, screen sleep/lock or session switch: ends the interval; nothing counts until `resume`.
    public func suspend(at time: Date, lastInput: Date) throws {
        try advance(time, lastInput: lastInput)
        try close(at: time)
        suspended = true
        idleSince = nil
    }

    public func resume(_ app: UsageApp?, at time: Date) throws {
        suspended = false
        idleSince = nil
        if let app { foreground = app }
        if open == nil, let app = foreground { try begin(app, at: time) }
    }

    /// Stored intervals plus the open one up to its last confirmed time, clipped to the range.
    public func intervals(from start: Date, to end: Date) throws -> [UsageInterval] {
        var result = try files.intervals(from: start, to: end)
        if let open {
            result.append(UsageInterval(device: .mac, bundleID: open.app.bundleID, appName: open.app.name,
                                        start: open.start, end: open.confirmed))
        }
        return result.compactMap { interval in
            var clipped = interval
            clipped.start = max(interval.start, start)
            clipped.end = min(interval.end, end)
            return clipped.end > clipped.start ? clipped : nil
        }
    }

    private func advance(_ time: Date, lastInput: Date) throws {
        guard !suspended else { return }
        let active = time.timeIntervalSince(lastInput) < Self.idleLimit
        if var current = open {
            if active {
                current.confirmed = max(current.confirmed, time)
                open = current
                try checkpoint()
            } else {
                let cut = max(current.start, lastInput)
                try close(at: cut)
                idleSince = cut
            }
        } else if let since = idleSince, let app = foreground, active, lastInput > since {
            try begin(app, at: lastInput)
            open?.confirmed = time
            try checkpoint()
        }
    }

    private func begin(_ app: UsageApp, at time: Date) throws {
        open = Open(app: app, start: time, confirmed: time)
        idleSince = nil
        try checkpoint()
    }

    private func close(at time: Date) throws {
        guard let current = open else { return }
        open = nil
        try? FileManager.default.removeItem(at: checkpointURL)
        let end = max(current.start, time)
        if end > current.start {
            try files.append(UsageInterval(device: .mac, bundleID: current.app.bundleID, appName: current.app.name,
                                           start: current.start, end: end))
        }
    }

    private func checkpoint() throws {
        guard let open else { return }
        try UsageDayFiles.encode(open).write(to: checkpointURL, options: .atomic)
    }
}
