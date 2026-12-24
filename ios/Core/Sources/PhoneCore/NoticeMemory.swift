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
    /// Refused while iOS took others: it is a matter of theirs, not of the notices.
    public var odd: Set<String> { Set(defaults?.stringArray(forKey: "raros") ?? []) }
    public func note(odd ids: Set<String>) { if ids != odd { defaults?.set(ids.sorted(), forKey: "raros") } }
}
