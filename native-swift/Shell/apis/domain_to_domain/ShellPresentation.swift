import Foundation

public struct ShellPresentation: Equatable {
    public let phase: String
    public let clock: String
    public let objective: String
    public let worked: String
    public let mode: String
    public let today: String
    /// Worked of planned («10:42 de 60:00», or «10:42» in stopwatch mode) and its folded form («10 / 60 min»).
    public var progress = "", progressMinutes = ""
    /// While on a break: «quedan 3:12», then «fin del descanso» until the session continues.
    public var rest: String?
    public var statusTitle: String {
        phase == "finished" ? "✓ " + worked : phase == "ready" ? "◒" : (phase == "paused" ? "Ⅱ " : "") + clock
    }
    public var tooltip: String {
        if phase == "ready" { return "Deep Work · " + today }
        if phase == "finished" { return "Sesión guardada · Llevas " + worked + " · " + today }
        return "\(mode == "stopwatch" ? "Transcurrido" : "Quedan") \(clock) · Llevas \(worked) · \(today)" + (phase == "paused" ? " · En pausa" : "")
    }
    public init(phase: String, clock: String, objective: String, worked: String, mode: String, today: String) {
        self.phase = phase; self.clock = clock; self.objective = objective
        self.worked = worked; self.mode = mode; self.today = today
    }
}
enum ShellFormatting {
    static func clock(_ ms: Double, stopwatch: Bool = false) -> String {
        let seconds = max(0, Int(stopwatch ? floor(ms / 1000) : ceil(ms / 1000)))
        if stopwatch && seconds >= 3600 { return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60) }
        return stopwatch ? String(format: "%d:%02d", seconds / 60, seconds % 60) : String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
    static func miniClock(_ ms: Double) -> String {
        let seconds = max(0, Int(ceil(ms / 1000)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
    static func worked(_ ms: Double) -> String {
        let minutes = max(0, Int(ms / 60000))
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) h" + (minutes % 60 > 0 ? String(format: " %02d", minutes % 60) : "")
    }
    static func totals(_ records: [ShellRecord], active: ShellSnapshot, now: Double, visit: () -> Void = {}) -> (Int, Int) {
        let calendar = Calendar.current, date = Date(timeIntervalSince1970: now / 1000)
        let iso = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        let plain = Date.ISO8601FormatStyle()
        let values = records + (active.active.map { [$0] } ?? [])
        var total = 0.0, deep = 0.0
        for record in values {
            visit()
            guard let start = (try? iso.parse(record.startedAt)) ?? (try? plain.parse(record.startedAt)),
                  calendar.isDate(start, inSameDayAs: date) else { continue }
            let time = record.id == active.active?.id ? active.elapsedMs : record.elapsedMs
            total += time
            if record.kind == "deep" { deep += time }
        }
        return (Int(deep / 60000), Int(total / 60000))
    }
}
