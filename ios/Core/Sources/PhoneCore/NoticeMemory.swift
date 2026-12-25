import Foundation

/// What is remembered of the notices between one time and the next, in the defaults the app and its extensions share.
public struct NoticeMemory {
    private let defaults: UserDefaults?
    public init(_ defaults: UserDefaults?) { self.defaults = defaults }
    /// The blocks' notices ever scheduled, by their name.
    public var known: Set<String> { Set(defaults?.stringArray(forKey: "avisados") ?? []) }
    /// Kept for a day after their hour, that their name says.
    public func remember(_ keys: [String], now: Date) {
        let old = now.timeIntervalSince1970 - 86400, all = known.union(keys).filter { $0.split(separator: "@").last.flatMap { Double($0) }.map { $0 > old } ?? false }
        if all != known { defaults?.set(all.sorted(), forKey: "avisados") }
    }
    /// The blocks' notices still to give that iOS does not have: refused, or kept quiet by a session that would last longer than the block.
    public var owed: Set<String> { Set(defaults?.stringArray(forKey: "pendientes") ?? []) }
    public func owe(_ keys: Set<String>) { if keys != owed { defaults?.set(keys.sorted(), forKey: "pendientes") } }
    /// The dates said before they came, and on what morning; the ones still to be said, too.
    public var said: [String: Day] { (defaults?.dictionary(forKey: "adelantados") as? [String: String] ?? [:]).compactMapValues { Day($0) } }
    /// Those of the mornings gone by stay for good: who does not answer in two years is not asked again.
    /// `kept`: the ones still to come that were not looked at this time, and stay as they were.
    func say(_ new: [String: Day], from now: Date, _ calendar: Calendar, keeping kept: (String) -> Bool = { _ in false }) {
        let today = Day(now, calendar), first = NoticePlan.nine(today, calendar) > now ? today : today.adding(1, calendar), old = said
        let all = old.filter { $0.value < first || kept($0.key) }.merging(new) { a, _ in a }
        if all != old { defaults?.set(all.mapValues(\.description), forKey: "adelantados") }
    }
    /// Refused while iOS took others: it is a matter of theirs, not of the notices.
    public var odd: Set<String> { Set(defaults?.stringArray(forKey: "raros") ?? []) }
    public func note(odd ids: Set<String>) { if ids != odd { defaults?.set(ids.sorted(), forKey: "raros") } }
}
