import Foundation

/// A work session; `blockID` is the block it was started from, or nil.
public struct UsageSession: Equatable, Sendable {
    public var id: String
    public var blockID: String?
    public var start: Date
    public var end: Date

    public init(id: String, blockID: String?, start: Date, end: Date) {
        self.id = id
        self.blockID = blockID
        self.start = start
        self.end = end
    }
}

/// A planned block, half-open [start, end).
public struct UsageBlock: Equatable, Sendable {
    public var id: String
    public var start: Date
    public var end: Date

    public init(id: String, start: Date, end: Date) {
        self.id = id
        self.start = start
        self.end = end
    }
}

public struct AppUsage: Equatable, Sendable {
    public var device: UsageDevice
    public var bundleID: String
    public var appName: String?
    public var seconds: TimeInterval

    public init(device: UsageDevice, bundleID: String, appName: String?, seconds: TimeInterval) {
        self.device = device
        self.bundleID = bundleID
        self.appName = appName
        self.seconds = seconds
    }
}

public struct BlockUsage: Equatable, Sendable {
    public var blockID: String
    /// Time of the sessions started from this block (overrun included) minus iPhone time inside them.
    public var real: TimeInterval
    /// iPhone time inside those sessions plus iPhone time outside sessions that starts in this block.
    public var iphone: TimeInterval
    /// Mac usage inside the block but outside any session («sin sesión · app · minutos»).
    public var withoutSession: [AppUsage]
}

/// Planned-vs-real attribution (docs/ORGANIZER-VERIFICATION.md, «Atribución del uso»).
///
/// - Real time is assigned by the session's block id, never by matching hours.
/// - iPhone outside sessions counts whole in the block where it starts; a time point belongs to
///   one block only (half-open blocks; on overlap the latest-starting block wins).
/// - Where Mac and iPhone overlap, the iPhone wins, so nothing is counted twice.
/// - Mac usage outside sessions and blocks goes to `unplanned` («sin planificar»).
public struct UsageAttribution: Equatable, Sendable {
    public var blocks: [BlockUsage]
    public var unplanned: [AppUsage]

    public init(sessions: [UsageSession], blocks: [UsageBlock], intervals: [UsageInterval]) {
        let iphone = Spans.union(intervals.filter { $0.device == .iphone }.map { Span(start: $0.start, end: $0.end) })
        let sessionSpans = Spans.union(sessions.map { Span(start: $0.start, end: $0.end) })
        let index = BlockIndex(blocks)
        var real: [String: TimeInterval] = [:], phone: [String: TimeInterval] = [:]
        for session in sessions {
            guard let id = session.blockID else { continue }
            let span = Span(start: session.start, end: session.end)
            let inside = Spans.overlap(iphone, span)
            real[id, default: 0] += span.length - inside
            phone[id, default: 0] += inside
        }
        // Each use keeps its own start (a union would move a later use into an earlier block);
        // time already counted (sessions or an overlapping earlier use) is not counted again.
        var counted = sessionSpans
        for interval in intervals.filter({ $0.device == .iphone }).sorted(by: { $0.start < $1.start }) {
            let span = Span(start: interval.start, end: interval.end)
            for piece in Spans.subtract([span], counted) {
                if let block = index.block(at: piece.start) { phone[block.id, default: 0] += piece.length }
            }
            Spans.insert(span, into: &counted)
        }
        var withoutSession: [String: [AppUsage]] = [:], unplanned: [AppUsage] = []
        for interval in intervals where interval.device == .mac {
            let span = Span(start: interval.start, end: interval.end)
            let outside = Spans.subtract(Spans.subtract([span], sessionSpans), iphone)
            for piece in outside.flatMap(index.split) {
                let usage = AppUsage(device: .mac, bundleID: interval.bundleID, appName: interval.appName,
                                     seconds: piece.length)
                if let block = index.block(at: piece.start) {
                    Self.add(usage, to: &withoutSession[block.id, default: []])
                } else {
                    Self.add(usage, to: &unplanned)
                }
            }
        }
        self.blocks = blocks.map {
            BlockUsage(blockID: $0.id, real: real[$0.id] ?? 0, iphone: phone[$0.id] ?? 0,
                       withoutSession: Self.sorted(withoutSession[$0.id] ?? []))
        }
        self.unplanned = Self.sorted(unplanned)
    }


    static func add(_ usage: AppUsage, to list: inout [AppUsage]) {
        if let index = list.firstIndex(where: { $0.device == usage.device && $0.bundleID == usage.bundleID }) {
            list[index].seconds += usage.seconds
            list[index].appName = list[index].appName ?? usage.appName
        } else {
            list.append(usage)
        }
    }

    static func sorted(_ list: [AppUsage]) -> [AppUsage] {
        list.filter { $0.seconds > 0 }
            .sorted { $0.seconds != $1.seconds ? $0.seconds > $1.seconds : $0.bundleID < $1.bundleID }
    }
}

/// Blocks sorted once per attribution, so each use finds its block and its cuts by binary search instead of
/// scanning every block (a month of usage has tens of thousands of uses).
private struct BlockIndex {
    let blocks: [UsageBlock]
    /// Input positions ordered by start (ties keep input order); `reach[k]` is the latest end among the first k + 1.
    let order: [Int]
    let reach: [Date]
    /// Every block start and end, unique and sorted.
    let edges: [Date]

    init(_ blocks: [UsageBlock]) {
        self.blocks = blocks
        order = blocks.indices.sorted { blocks[$0].start != blocks[$1].start ? blocks[$0].start < blocks[$1].start : $0 < $1 }
        var latest = Date.distantPast
        reach = order.map { latest = max(latest, blocks[$0].end); return latest }
        edges = Set(blocks.flatMap { [$0.start, $0.end] }).sorted()
    }

    /// The block holding `time` (half-open); on overlap the latest-starting one, and among equal starts the first
    /// given, as `filter { start <= time && time < end }.max { start }` chooses.
    func block(at time: Date) -> UsageBlock? {
        var low = 0, high = order.count
        while low < high { let middle = (low + high) / 2; if blocks[order[middle]].start <= time { low = middle + 1 } else { high = middle } }
        var found: Int?
        var k = low - 1
        while k >= 0, reach[k] > time {
            let candidate = order[k]
            if let current = found, blocks[candidate].start < blocks[current].start { break }
            if time < blocks[candidate].end { found = candidate }
            k -= 1
        }
        return found.map { blocks[$0] }
    }

    /// `span` cut at every block edge strictly inside it.
    func split(_ span: Span) -> [Span] {
        var low = 0, high = edges.count
        while low < high { let middle = (low + high) / 2; if edges[middle] > span.start { high = middle } else { low = middle + 1 } }
        var points = [span.start]
        while low < edges.count, edges[low] < span.end { points.append(edges[low]); low += 1 }
        points.append(span.end)
        return zip(points, points.dropFirst()).map { Span(start: $0, end: $1) }
    }
}
