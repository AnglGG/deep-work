import Foundation

public final class ProgressController {
    let reading: any ProgressSessionsReading
    let storage: any ProgressStorage
    let exporter: (any ProgressRecordExporting)?
    let now: () -> Date
    let calendar: Calendar
    public init(reading: any ProgressSessionsReading, storage: any ProgressStorage,
                exporter: (any ProgressRecordExporting)? = nil, calendar: Calendar = .current, now: @escaping () -> Date = Date.init) {
        self.reading = reading; self.storage = storage; self.exporter = exporter; self.calendar = calendar; self.now = now
    }
    public func snapshot() throws -> ProgressSnapshot {
        let settings = try storage.load()
        let goal = Self.goal(settings["dailyGoalMin"])
        let period: String
        if case .string(let value) = settings["objectivePeriod"], ["today", "week", "month"].contains(value) { period = value }
        else { period = "week" }
        let records = reading.records(), active = reading.snapshot(), instant = now()
        return ProgressSnapshot(days: ProgressAggregation.days(records, active.elapsedMs,
            kind: active.active?.kind ?? "deep", now: instant, calendar: calendar),
            objectives: ProgressAggregation.objectives(records, period: period, now: instant, calendar: calendar),
            goalMinutes: goal, period: period)
    }
    public func changeGoal(by delta: Int) throws {
        let goal = Self.goal(try storage.load()["dailyGoalMin"])
        try storage.apply(ProgressPatch(["dailyGoalMin": .integer(Int64(max(30, min(600, goal + max(-600, min(600, delta))))))]))
    }
    public func changePeriod(_ period: String) throws {
        guard ["today", "week", "month"].contains(period) else { throw ProgressFailure.invalidPeriod }
        try storage.apply(ProgressPatch(["objectivePeriod": .string(period)]))
    }
    public func export(to destination: any ProgressExportDestination) throws {
        guard let exporter else { throw ProgressFailure.exporterRequired }
        try destination.write(ProgressExport.data(records: reading.records(), exporter: exporter, now: now()), suggestedName: "deep-work.json")
    }
    public func recentObjectives() -> [String] {
        var seen = Set<String>()
        return Array(reading.records().map(\.objective).filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(8))
    }
    static func goal(_ value: ProgressValue?) -> Int {
        switch value {
        case .integer(let amount): return Int(max(30, min(600, amount)))
        case .number(let amount) where amount.isFinite: return Int(max(30, min(600, amount)))
        default: return 180
        }
    }
}
public enum ProgressFailure: Error { case invalidPeriod, exporterRequired }
