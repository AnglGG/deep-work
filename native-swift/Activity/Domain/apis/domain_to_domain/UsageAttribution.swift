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
                if let block = Self.block(at: piece.start, in: blocks) { phone[block.id, default: 0] += piece.length }
            }
            counted = Spans.union(counted + [span])
        }
        var withoutSession: [String: [AppUsage]] = [:], unplanned: [AppUsage] = []
        for interval in intervals where interval.device == .mac {
            let span = Span(start: interval.start, end: interval.end)
            let outside = Spans.subtract(Spans.subtract([span], sessionSpans), iphone)
            for piece in outside.flatMap({ Self.split($0, at: blocks) }) {
                let usage = AppUsage(device: .mac, bundleID: interval.bundleID, appName: interval.appName,
                                     seconds: piece.length)
                if let block = Self.block(at: piece.start, in: blocks) {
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

    static func block(at time: Date, in blocks: [UsageBlock]) -> UsageBlock? {
        blocks.filter { $0.start <= time && time < $0.end }.max { $0.start < $1.start }
    }

    private static func split(_ span: Span, at blocks: [UsageBlock]) -> [Span] {
        let cuts = Set(blocks.flatMap { [$0.start, $0.end] }).filter { $0 > span.start && $0 < span.end }.sorted()
        let edges = [span.start] + cuts + [span.end]
        return zip(edges, edges.dropFirst()).map { Span(start: $0, end: $1) }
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
