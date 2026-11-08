import Foundation

/// Routines and their checks in `routines.json`, written atomically. Every change is saved before it is
/// visible in memory, so a failed write leaves both the file and `routines` as they were.
public final class RoutineStore {
    public let fileURL: URL
    public private(set) var routines: [Routine] = []
    let calendar: Calendar

    private struct Stored: Codable {
        var version: Int
        var routines: [Routine]
    }

    public init(directory: URL, calendar: Calendar = .current) {
        fileURL = directory.appendingPathComponent("routines.json")
        self.calendar = calendar
    }

    /// A missing file is an empty list; a damaged one throws so it is never silently replaced.
    public func load() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { routines = []; return }
        routines = try JSONDecoder().decode(Stored.self, from: Data(contentsOf: fileURL)).routines
    }

    @discardableResult
    public func add(_ draft: RoutineDraft) throws -> (routine: Routine, undo: RoutineUndo) {
        try validate(draft)
        let routine = Routine(id: UUID().uuidString, title: draft.title.trimmingCharacters(in: .whitespaces), recurrence: draft.recurrence,
                              startMinutes: draft.startMinutes, durationMinutes: draft.durationMinutes, firstDay: draft.firstDay, doneDays: [])
        try commit(routines + [routine])
        return (routine, .creation(routineID: routine.id))
    }

    @discardableResult
    public func remove(id: String) throws -> RoutineUndo {
        guard let index = routines.firstIndex(where: { $0.id == id }) else { throw RoutineError.unknownRoutine }
        var next = routines; let removed = next.remove(at: index)
        try commit(next)
        return .removal(removed, index: index)
    }

    /// Checks or unchecks one scheduled day.
    @discardableResult
    public func toggle(id: String, day: String) throws -> RoutineUndo {
        guard let index = routines.firstIndex(where: { $0.id == id }) else { throw RoutineError.unknownRoutine }
        guard let date = RoutineDays.date(day, calendar), occurs(routines[index], on: date) else { throw RoutineError.notScheduled }
        var next = routines; let wasDone = next[index].doneDays.contains(day)
        if wasDone { next[index].doneDays.remove(day) } else { next[index].doneDays.insert(day) }
        try commit(next)
        return .check(routineID: id, day: day, wasDone: wasDone)
    }

    public func undo(_ undo: RoutineUndo) throws {
        var next = routines
        switch undo {
        case let .creation(id):
            next.removeAll { $0.id == id }
        case let .check(id, day, wasDone):
            guard let index = next.firstIndex(where: { $0.id == id }) else { throw RoutineError.unknownRoutine }
            if wasDone { next[index].doneDays.insert(day) } else { next[index].doneDays.remove(day) }
        case let .removal(routine, index):
            guard !next.contains(where: { $0.id == routine.id }) else { return }
            next.insert(routine, at: min(index, next.count))
        }
        try commit(next)
    }

    /// Occurrences overlapping [from, to), ordered by start. Work grows with the range, not with history.
    public func occurrences(from: Date, to: Date) -> [RoutineOccurrence] {
        var result: [RoutineOccurrence] = []
        // Start a day early so a routine crossing midnight into the range is included.
        var day = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: from))!
        while day < to {
            for routine in routines where occurs(routine, on: day) {
                let start = startDate(routine, on: day), end = start.addingTimeInterval(Double(routine.durationMinutes * 60))
                guard end > from && start < to else { continue }
                let key = RoutineDays.key(day, calendar)
                result.append(RoutineOccurrence(routineID: routine.id, title: routine.title, day: key, start: start, end: end,
                                                done: routine.doneDays.contains(key)))
            }
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return result.sorted { ($0.start, $0.title) < ($1.start, $1.title) }
    }

    /// Consecutive scheduled days done, ending today. An unchecked today does not break it yet.
    /// The walk stops at the first missed scheduled day, so it is bounded by the streak, not by history.
    public func streak(id: String, today: Date) -> Int {
        guard let routine = routines.first(where: { $0.id == id }), let first = RoutineDays.date(routine.firstDay, calendar) else { return 0 }
        var day = calendar.startOfDay(for: today), count = 0, isToday = true
        while day >= first {
            if occurs(routine, on: day) {
                if routine.doneDays.contains(RoutineDays.key(day, calendar)) { count += 1 } else if !isToday { break }
            }
            isToday = false
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return count
    }

    func occurs(_ routine: Routine, on day: Date) -> Bool {
        guard let first = RoutineDays.date(routine.firstDay, calendar) else { return false }
        let day = calendar.startOfDay(for: day)
        guard day >= first else { return false }
        switch routine.recurrence {
        case .daily: return true
        case let .weekdays(days): return days.contains(RoutineDays.isoWeekday(day, calendar))
        case let .everyDays(n): return calendar.dateComponents([.day], from: first, to: day).day! % n == 0
        }
    }

    /// The local wall time; a time skipped by a daylight-saving jump moves to the next existing time.
    func startDate(_ routine: Routine, on day: Date) -> Date {
        calendar.date(bySettingHour: routine.startMinutes / 60, minute: routine.startMinutes % 60, second: 0, of: day,
                      matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)!
    }

    private func validate(_ draft: RoutineDraft) throws {
        if draft.title.trimmingCharacters(in: .whitespaces).isEmpty { throw RoutineError.invalid("title") }
        if !(0..<1440).contains(draft.startMinutes) { throw RoutineError.invalid("start") }
        if !(1...1440).contains(draft.durationMinutes) { throw RoutineError.invalid("duration") }
        if RoutineDays.date(draft.firstDay, calendar) == nil { throw RoutineError.invalid("firstDay") }
        switch draft.recurrence {
        case .daily: break
        case let .weekdays(days): if days.isEmpty || !days.isSubset(of: Set(1...7)) { throw RoutineError.invalid("weekdays") }
        case let .everyDays(n): if !(1...365).contains(n) { throw RoutineError.invalid("interval") }
        }
    }

    private func commit(_ next: [Routine]) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(Stored(version: 1, routines: next)).write(to: fileURL, options: .atomic)
        routines = next
    }
}
