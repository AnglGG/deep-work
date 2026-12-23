import Foundation

/// Which notices of blocks the Mac gives. The iPhone gives them all; the Mac keeps one only if Ángel is at it shortly before, and says so in the photo. Pure: the
/// clock and whether he is there come from outside.
public struct SyncAlertDuty: Sendable {
    /// A notice of today: the block, its hour, and when to speak of it.
    public struct Moment: Hashable, Sendable {
        public var block: String, start: Date, at: Date
        /// He is working on something else: it waits for the end of that, here and on the iPhone. It is not given.
        public var waits: Bool
        public init(block: String, start: Date, at: Date, waits: Bool = false) { self.block = block; self.start = start; self.at = at; self.waits = waits }
        fileprivate var alert: SyncAlert { SyncAlert(block: block, start: start) }
    }
    /// How long before each notice the Mac looks, once; how long without touching it still counts as being there; and how late a notice can come out.
    public static let ahead: TimeInterval = 300, still: TimeInterval = 180, grace: TimeInterval = 60

    /// What the photo carries.
    public private(set) var alerts: [SyncAlert] = []
    private var looked = Set<SyncAlert>(), showing = Set<SyncAlert>(), waiting = Set<SyncAlert>()
    /// When what it waited for ended: its hour is that one.
    private var freed: [SyncAlert: Date] = [:]
    public init() {}

    /// `idle`: seconds since he last touched the Mac; nil when it cannot show anything (locked, asleep, notices off). Returns what to show now; `answered` says how it went.
    public mutating func look(_ day: [Moment], now: Date, idle: TimeInterval?) -> [Moment] {
        let there = idle.map { $0 < Self.still } ?? false, moments = Dictionary(day.map { ($0.alert, $0) }, uniquingKeysWith: { a, _ in a })
        looked.formIntersection(moments.keys); showing.formIntersection(moments.keys); waiting.formIntersection(moments.keys); freed = freed.filter { moments[$0.key] != nil }
        for moment in day { if moment.waits { waiting.insert(moment.alert) } else if waiting.remove(moment.alert) != nil { freed[moment.alert] = now } }
        alerts.removeAll { alert in
            guard let moment = moments[SyncAlert(block: alert.block, start: alert.start)] else { return true }
            // He has left, or this wakes up late: the iPhone's again.
            return !alert.given && (!there || !moment.waits && now >= max(moment.at, freed[moment.alert] ?? moment.at).addingTimeInterval(Self.grace))
        }
        for moment in day where moment.at > now && now >= moment.at.addingTimeInterval(-Self.ahead) && looked.insert(moment.alert).inserted && there { alerts.append(moment.alert) }
        var show: [Moment] = []
        for index in alerts.indices where !alerts[index].given {
            guard let moment = moments[alerts[index]], now >= moment.at, !moment.waits else { continue }
            if showing.insert(alerts[index]).inserted { show.append(moment) }
        }
        return show
    }
    /// Only what was really shown is said: refused by the system, it goes back to the iPhone.
    public mutating func answered(_ moment: Moment, shown: Bool) {
        alerts.removeAll { $0.block == moment.block && $0.start == moment.alert.start }
        if shown { var alert = moment.alert; alert.given = true; alerts.append(alert) }
    }
    /// The Mac sleeps, is locked or closes. True: the photo has to say so.
    public mutating func leave() -> Bool { let before = alerts; alerts.removeAll { !$0.given }; return alerts != before }
    /// When to look again; nil: nothing ahead.
    public func next(_ day: [Moment], after now: Date, idle: TimeInterval?) -> Date? {
        let kept = day.filter { alerts.contains($0.alert) && $0.at > now }
        // Before the hour, once he could have been away for long enough.
        let gone = kept.isEmpty ? [] : idle.map { [now.addingTimeInterval(max(1, Self.still - $0))] } ?? []
        return (day.map { $0.at.addingTimeInterval(-Self.ahead) }.filter { $0 > now } + kept.map(\.at) + gone).min()
    }
}
