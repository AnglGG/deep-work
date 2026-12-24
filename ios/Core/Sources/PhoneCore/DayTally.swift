import Foundation

/// How a day went: what he worked in his blocks against what they were meant to last. Only what is known: a plan that was not kept is not guessed, and what
/// went by without being measured is told apart, never as if it had not been done.
public struct DayTally: Equatable, Sendable {
    public struct Part: Equatable, Sendable, Identifiable {
        public var id: String { project }
        public var project: String, worked: TimeInterval, planned: TimeInterval?, unmeasured: TimeInterval
        /// «2 h de 3 h», «2 h», or that it was not measured.
        public var said: String { worked == 0 && unmeasured > 0 ? Spanish.duration(unmeasured) + " sin medir" : Spanish.duration(worked) + (planned.map { " de " + Spanish.duration($0) } ?? "") }
    }
    public var all: Part, parts: [Part]
}
extension Block {
    /// How long it was meant to last. nil: it was being measured already when this phone first saw it.
    var length: TimeInterval? { work == nil ? end.timeIntervalSince(start) : planned }
}
extension Agenda {
    /// nil: a day still to come, with something left to do in it or still being measured (the Mac goes on past the hour, and a night past midnight), or with nothing to say.
    public func tally(of day: Day, now: Date, _ calendar: Calendar) -> DayTally? {
        let today = Day(now, calendar), own = blocks(on: day, calendar).filter { !$0.isEvent }
        guard !own.isEmpty, day < today || day == today && own.allSatisfy({ [.done, .missed].contains($0.phase(at: now)) }),
              !own.contains(where: { $0.work.map { $0.end == nil && $0.onMac == true } == true || [.running, .paused].contains($0.phase(at: now)) }) else { return nil }
        func part(_ name: String, _ list: [Block]) -> DayTally.Part {
            let lengths = list.compactMap(\.length)
            return DayTally.Part(project: name, worked: list.reduce(0) { $0 + $1.workedTime(at: now) }, planned: lengths.count == list.count ? lengths.reduce(0, +) : nil,
                                 unmeasured: list.filter { $0.phase(at: now) == .missed }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) })
        }
        let parts = Dictionary(grouping: own, by: \.project).map { part($0, $1) }.sorted { ($1.worked, $1.unmeasured, $0.project) < ($0.worked, $0.unmeasured, $1.project) }
        let all = part("", own); return all.worked + all.unmeasured < 60 ? nil : DayTally(all: all, parts: parts)
    }
}
