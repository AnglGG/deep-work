import Foundation

/// The hours Ángel really concentrates, from his recent deep sessions: one or two windows of whole hours.
public struct FocusHours: Encodable, Equatable, Sendable {
    public struct Window: Encodable, Equatable, Sendable { public let start: Int, end: Int }
    public let windows: [Window]
    /// What the windows come from: deep sessions and the days they were on.
    public let sessions: Int, days: Int

    /// Below this there is not enough to say when he concentrates.
    public static let minSessions = 10, minDays = 5
    /// An hour belongs to a window when it holds at least this share of the busiest hour's deep minutes.
    static let share = 0.6

    public static func compute(_ byHour: [AssistantHourMinutes], sessions: Int, days: Int) -> FocusHours? {
        guard sessions >= minSessions, days >= minDays, let top = byHour.map(\.minutes).max(), top > 0 else { return nil }
        let strong = Set(byHour.filter { Double($0.minutes) >= Double(top) * share }.map(\.hour))
        let minutes = Dictionary(byHour.map { ($0.hour, $0.minutes) }, uniquingKeysWith: +)
        var runs: [(start: Int, end: Int, total: Int)] = []
        for hour in strong.sorted() {
            if let last = runs.last, last.end == hour { runs[runs.count - 1].end = hour + 1; runs[runs.count - 1].total += minutes[hour] ?? 0 }
            else { runs.append((hour, hour + 1, minutes[hour] ?? 0)) }
        }
        let kept = runs.sorted { $0.total > $1.total }.prefix(2).sorted { $0.start < $1.start }
        return FocusHours(windows: kept.map { Window(start: $0.start, end: $0.end) }, sessions: sessions, days: days)
    }

    public func contains(hour: Int) -> Bool { windows.contains { hour >= $0.start && hour < $0.end } }

    /// «11–12 y 15–17».
    public var text: String {
        let parts = windows.map { "\($0.start)–\($0.end)" }
        return parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " y " + parts.last! : parts.first ?? ""
    }
}

/// What one task took: the minutes planned in its blocks and the minutes really worked on it.
public struct AssistantTaskWork: Equatable, Sendable {
    public var taskID: String, plannedMinutes: Int, realMinutes: Int
    public init(taskID: String, plannedMinutes: Int, realMinutes: Int) {
        self.taskID = taskID; self.plannedMinutes = plannedMinutes; self.realMinutes = realMinutes
    }
}

/// How far Ángel's plans run over in one project: real minutes over estimated ones, from his finished tasks.
public struct EstimateDrift: Encodable, Equatable, Sendable {
    public let project: String
    /// 1.6 means he takes 1.6 times what he plans.
    public let ratio: Double
    public let tasks: Int

    /// Finished tasks a project needs before its drift is said or used.
    public static let minTasks = 5
    /// Closer to 1 than this, plans are right: nothing is said or stretched.
    static let tolerance = 0.15

    /// The project as Ángel names it: the top level of «Universidad 4º / 📅 Fechas».
    public static func project(_ name: String) -> String {
        name.components(separatedBy: " / ").first?.trimmingCharacters(in: .whitespaces) ?? name
    }

    /// The estimate is the task's own (`estimateMinutes`) or, without one, the length of the blocks planned for it.
    public static func compute(tasks: [AssistantTask], work: [AssistantTaskWork]) -> [EstimateDrift] {
        let byTask = Dictionary(grouping: work, by: \.taskID)
        var sums: [String: (estimate: Int, real: Int, count: Int)] = [:]
        for task in tasks where task.done {
            let project = project(task.project)
            guard !project.isEmpty, let entries = byTask[task.id] else { continue }
            let real = entries.reduce(0) { $0 + $1.realMinutes }
            let estimate = task.estimateMinutes ?? entries.reduce(0) { $0 + $1.plannedMinutes }
            guard real > 0, estimate > 0 else { continue }
            sums[project, default: (0, 0, 0)].estimate += estimate
            sums[project, default: (0, 0, 0)].real += real
            sums[project, default: (0, 0, 0)].count += 1
        }
        return sums.filter { $0.value.count >= minTasks }.map { project, sum in
            EstimateDrift(project: project, ratio: Double(sum.real) / Double(sum.estimate), tasks: sum.count)
        }.sorted { $0.project < $1.project }
    }

    /// Off by enough to stretch or shorten what is planned.
    public var matters: Bool { ratio >= 1 + Self.tolerance || ratio <= 1 - Self.tolerance }

    /// «1,6×».
    public var ratioText: String { String(format: "%.1f", ratio).replacingOccurrences(of: ".", with: ",") + "×" }
}
