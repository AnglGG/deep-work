import Foundation

public struct ProgressDay: Sendable {
    public let date: Date
    public let deepMs: Double
    public let shallowMs: Double
    public var totalMs: Double { deepMs + shallowMs }
}
public struct ObjectiveProgress: Sendable {
    public let name: String
    public let deepMs: Double
    public let shallowMs: Double
    public let percent: Double
    public var totalMs: Double { deepMs + shallowMs }
}
public struct ProgressSnapshot: Sendable {
    public let days: [ProgressDay]
    public let objectives: [ObjectiveProgress]
    public let goalMinutes: Int
    public let period: String
    public var totalMs: Double { days.reduce(0) { $0 + $1.totalMs } }
    public var others: ObjectiveProgress? {
        let remaining = objectives.dropFirst(6)
        guard !remaining.isEmpty else { return nil }
        return ObjectiveProgress(name: "Otros (\(remaining.count))", deepMs: remaining.reduce(0) { $0 + $1.deepMs },
            shallowMs: remaining.reduce(0) { $0 + $1.shallowMs }, percent: remaining.reduce(0) { $0 + $1.percent })
    }
}
public protocol ProgressExportDestination {
    func write(_ data: Data, suggestedName: String) throws
}
// A caller-selected directory; never shows a save panel or chooses a personal path.
public struct DirectoryProgressExport: ProgressExportDestination {
    public let directory: URL
    public init(directory: URL) { self.directory = directory }
    public func write(_ data: Data, suggestedName: String) throws {
        try data.write(to: directory.appendingPathComponent(suggestedName), options: .atomic)
    }
}
