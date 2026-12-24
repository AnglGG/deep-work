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
    /// How long after showing one it matters whether he touches the Mac: by then the iPhone has spoken.
    public static let wait: TimeInterval = 120

    /// What the photo carries.
    public private(set) var alerts: [SyncAlert] = []
    private var looked = Set<SyncAlert>(), showing = Set<SyncAlert>(), waiting = Set<SyncAlert>()
    /// When what it waited for ended: its hour is that one.
    private var freed: [SyncAlert: Date] = [:]
    /// On screen, and since when. That he has seen it only his hands say: until then it is not given.
    private var shown: [SyncAlert: Date] = [:]
    public init() {}

    /// `idle`: seconds since he last touched the Mac; nil when it cannot show anything (locked, asleep, notices off). Returns what to show now; `answered` says how it went.
    public mutating func look(_ day: [Moment], now: Date, idle: TimeInterval?) -> [Moment] {
        let there = idle.map { $0 < Self.still } ?? false, moments = Dictionary(day.map { ($0.alert, $0) }, uniquingKeysWith: { a, _ in a })
        looked.formIntersection(moments.keys); showing.formIntersection(moments.keys); waiting.formIntersection(moments.keys); freed = freed.filter { moments[$0.key] != nil }; shown = shown.filter { moments[$0.key] != nil }
        _ = confirm(now: now, idle: idle)
        for moment in day { if moment.waits { waiting.insert(moment.alert) } else if waiting.remove(moment.alert) != nil { freed[moment.alert] = now } }
        alerts.removeAll { alert in
            guard let moment = moments[SyncAlert(block: alert.block, start: alert.start)] else { return true }
            // On screen it stays the Mac's, unless it can no longer be seen: the iPhone speaks by itself if nobody says that it was.
            if shown[moment.alert] != nil { return !alert.given && idle == nil }
            // He has left, or this wakes up late: the iPhone's again.
            return !alert.given && (!there || !moment.waits && now >= max(moment.at, freed[moment.alert] ?? moment.at).addingTimeInterval(Self.grace))
        }
        for moment in day where moment.at > now && now >= moment.at.addingTimeInterval(-Self.ahead) && looked.insert(moment.alert).inserted && there { alerts.append(moment.alert) }
        var show: [Moment] = []
        for index in alerts.indices where !alerts[index].given {
            guard let moment = moments[alerts[index]], now >= moment.at, !moment.waits else { continue }
            if showing.insert(moment.alert).inserted { show.append(moment) }
        }
        return show
    }
    /// `shown`: it is on screen; not that he has seen it. Refused by the system, it goes back to the iPhone.
    public mutating func answered(_ moment: Moment, shown: Bool, now: Date) {
        guard let index = index(moment.block, moment.start) else { return }
        guard shown else { alerts.remove(at: index); return }
        self.shown[moment.alert] = now
        // Late, after a session: the iPhone counts from here.
        if now.timeIntervalSince(moment.at) >= 1 { alerts[index].since = syncSecond(now) }
    }
    /// He has touched the Mac after one was shown; what he was typing until then says nothing. True: the photo has to say so.
    public mutating func confirm(now: Date, idle: TimeInterval?) -> Bool {
        guard let idle else { return false }
        let seen = shown.filter { now <= $0.value.addingTimeInterval(Self.wait) && now.addingTimeInterval(-idle) > $0.value }
        return seen.reduce(false) { give($1.key.block, $1.key.start) || $0 }
    }
    /// He pressed it, opened it or closed it.
    public mutating func give(_ block: String, _ start: Date) -> Bool {
        guard let index = index(block, start), !alerts[index].given, shown.removeValue(forKey: SyncAlert(block: block, start: start)) != nil else { return false }
        alerts[index].given = true; alerts[index].since = nil; return true
    }
    /// One is on screen and it is worth looking whether he is there.
    public func awaits(_ now: Date) -> Bool { shown.values.contains { now <= $0.addingTimeInterval(Self.wait) } }
    private func index(_ block: String, _ start: Date) -> Int? { let alert = SyncAlert(block: block, start: start); return alerts.firstIndex { $0.block == block && $0.start == alert.start } }
    /// The Mac sleeps, is locked or closes. True: the photo has to say so.
    public mutating func leave() -> Bool { let before = alerts; alerts.removeAll { !$0.given }; shown = [:]; return alerts != before }
    /// When to look again; nil: nothing ahead.
    public func next(_ day: [Moment], after now: Date, idle: TimeInterval?) -> Date? {
        let kept = day.filter { alerts.contains($0.alert) && $0.at > now }
        // Before the hour, once he could have been away for long enough.
        let gone = kept.isEmpty ? [] : idle.map { [now.addingTimeInterval(max(1, Self.still - $0))] } ?? []
        return (day.map { $0.at.addingTimeInterval(-Self.ahead) }.filter { $0 > now } + kept.map(\.at) + gone).min()
    }
}
