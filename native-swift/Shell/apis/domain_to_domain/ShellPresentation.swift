import Foundation

public struct ShellPresentation: Equatable {
    public let phase: String
    public let clock: String
    public let objective: String
    public let worked: String
    public let mode: String
    /// Worked of planned («10:42 de 60:00», or «10:42» in stopwatch mode).
    public var progress = ""
    /// The planned length («60 min»); empty in stopwatch mode.
    public var planned = ""
    /// Worked over planned (0…1); nil in stopwatch mode, where nothing is planned.
    public var fraction: Double?
    /// A timer past its target still counting: the clock reads «+3:12».
    public var overtime = false
    public init(phase: String, clock: String, objective: String, worked: String, mode: String) {
        self.phase = phase; self.clock = clock; self.objective = objective
        self.worked = worked; self.mode = mode
    }
}
enum ShellFormatting {
    static func clock(_ ms: Double, stopwatch: Bool = false) -> String {
        let seconds = max(0, Int(stopwatch ? floor(ms / 1000) : ceil(ms / 1000)))
        if stopwatch && seconds >= 3600 { return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60) }
        return stopwatch ? String(format: "%d:%02d", seconds / 60, seconds % 60) : String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
    static func worked(_ ms: Double) -> String {
        let minutes = max(0, Int(ms / 60000))
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) h" + (minutes % 60 > 0 ? String(format: " %02d", minutes % 60) : "")
    }
}
public protocol ShellNotchPreferences: AnyObject {
    var notchEnabled: Bool { get set }
}
