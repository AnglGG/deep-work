import Foundation
import ActivityDomain

/// The attribution before the linear spans (09/11/2026), kept only to prove the new one gives exactly the same values.
private enum Reference {
    struct Span { var start: Date; var end: Date; var length: TimeInterval { max(0, end.timeIntervalSince(start)) } }
    static func union(_ spans: [Span]) -> [Span] {
        var result: [Span] = []
        for span in spans.filter({ $0.end > $0.start }).sorted(by: { $0.start < $1.start }) {
            if let last = result.last, span.start <= last.end { result[result.count - 1].end = max(last.end, span.end) } else { result.append(span) }
        }
        return result
    }
    static func subtract(_ spans: [Span], _ cut: [Span]) -> [Span] {
        var result: [Span] = []
        for span in spans {
            var pieces = [span]
            for hole in cut where hole.end > span.start && hole.start < span.end {
                pieces = pieces.flatMap { piece -> [Span] in
                    guard hole.end > piece.start && hole.start < piece.end else { return [piece] }
                    return [Span(start: piece.start, end: hole.start), Span(start: hole.end, end: piece.end)].filter { $0.end > $0.start }
                }
            }
            result += pieces
        }
        return result
    }
    static func block(at time: Date, in blocks: [UsageBlock]) -> UsageBlock? { blocks.filter { $0.start <= time && time < $0.end }.max { $0.start < $1.start } }
    static func add(_ usage: AppUsage, to list: inout [AppUsage]) {
        if let index = list.firstIndex(where: { $0.device == usage.device && $0.bundleID == usage.bundleID }) {
            list[index].seconds += usage.seconds; list[index].appName = list[index].appName ?? usage.appName
        } else { list.append(usage) }
    }
    static func sorted(_ list: [AppUsage]) -> [AppUsage] { list.filter { $0.seconds > 0 }.sorted { $0.seconds != $1.seconds ? $0.seconds > $1.seconds : $0.bundleID < $1.bundleID } }
    static func attribution(sessions: [UsageSession], blocks: [UsageBlock], intervals: [UsageInterval]) -> (blocks: [(String, TimeInterval, TimeInterval, [AppUsage])], unplanned: [AppUsage]) {
        let iphone = union(intervals.filter { $0.device == .iphone }.map { Span(start: $0.start, end: $0.end) })
        let sessionSpans = union(sessions.map { Span(start: $0.start, end: $0.end) })
        var real: [String: TimeInterval] = [:], phone: [String: TimeInterval] = [:]
        for session in sessions {
            guard let id = session.blockID else { continue }
            let span = Span(start: session.start, end: session.end)
            let inside = iphone.reduce(0) { $0 + Span(start: max($1.start, span.start), end: min($1.end, span.end)).length }
            real[id, default: 0] += span.length - inside; phone[id, default: 0] += inside
        }
        var counted = sessionSpans
        for interval in intervals.filter({ $0.device == .iphone }).sorted(by: { $0.start < $1.start }) {
            let span = Span(start: interval.start, end: interval.end)
            for piece in subtract([span], counted) { if let block = block(at: piece.start, in: blocks) { phone[block.id, default: 0] += piece.length } }
            counted = union(counted + [span])
        }
        var withoutSession: [String: [AppUsage]] = [:], unplanned: [AppUsage] = []
        for interval in intervals where interval.device == .mac {
            let outside = subtract(subtract([Span(start: interval.start, end: interval.end)], sessionSpans), iphone)
            for piece in outside.flatMap({ span -> [Span] in
                let cuts = Set(blocks.flatMap { [$0.start, $0.end] }).filter { $0 > span.start && $0 < span.end }.sorted()
                let edges = [span.start] + cuts + [span.end]
                return zip(edges, edges.dropFirst()).map { Span(start: $0, end: $1) }
            }) {
                let usage = AppUsage(device: .mac, bundleID: interval.bundleID, appName: interval.appName, seconds: piece.length)
                if let block = block(at: piece.start, in: blocks) { add(usage, to: &withoutSession[block.id, default: []]) } else { add(usage, to: &unplanned) }
            }
        }
        return (blocks.map { ($0.id, real[$0.id] ?? 0, phone[$0.id] ?? 0, sorted(withoutSession[$0.id] ?? [])) }, sorted(unplanned))
    }
}

/// Deterministic generator: the same inputs on every run.
private struct Seeded { var state: UInt64; mutating func next(_ bound: Int) -> Int { state = state &* 6364136223846793005 &+ 1442695040888963407; return Int((state >> 33) % UInt64(bound)) } }

private func load(days: Int, perDay: Int, seed: UInt64) -> (sessions: [UsageSession], blocks: [UsageBlock], intervals: [UsageInterval]) {
    var random = Seeded(state: seed)
    var blocks: [UsageBlock] = [], sessions: [UsageSession] = [], intervals: [UsageInterval] = []
    for day in 0..<days {
        for index in 0..<8 {
            // Overlapping and back-to-back blocks, as Google allows.
            let start = Double(index * 75 + random.next(30)), length = Double(30 + random.next(90))
            blocks.append(UsageBlock(id: "b\(day)-\(index)", start: at(start, day: day), end: at(start + length, day: day)))
            if index % 2 == 0 {
                sessions.append(UsageSession(id: "s\(day)-\(index)", blockID: random.next(4) == 0 ? nil : "b\(day)-\(index)",
                    start: at(start + Double(random.next(10)), day: day), end: at(start + length + Double(random.next(30)), day: day)))
            }
        }
        // Same start as the first block, shorter: on a tie the first block given wins where both hold the time.
        let first = blocks[blocks.count - 8]
        blocks.append(UsageBlock(id: "tie\(day)", start: first.start, end: first.start.addingTimeInterval(600)))
        blocks.insert(UsageBlock(id: "tieBefore\(day)", start: first.start, end: first.start.addingTimeInterval(300)), at: blocks.count - 9)
        for index in 0..<perDay {
            // Minute steps with random lengths: overlaps, touching edges and some empty intervals.
            let start = Double(index) * 840 / Double(perDay) + Double(random.next(3)), length = Double(random.next(4))
            let device: UsageDevice = random.next(5) == 0 ? .iphone : .mac
            intervals.append(UsageInterval(device: device, bundleID: "app\(random.next(12))", appName: random.next(3) == 0 ? nil : "App",
                start: at(start, day: day), end: at(start + length, day: day)))
        }
    }
    return (sessions, blocks, intervals)
}

func attributionBudgetChecks(_ checks: Checks) throws {
    for seed in [1, 7, 42] as [UInt64] {
        let (sessions, blocks, intervals) = load(days: 3, perDay: 400, seed: seed)
        let new = UsageAttribution(sessions: sessions, blocks: blocks, intervals: intervals)
        let old = Reference.attribution(sessions: sessions, blocks: blocks, intervals: intervals)
        let same = new.unplanned == old.unplanned && new.blocks.count == old.blocks.count
            && zip(new.blocks, old.blocks).allSatisfy { $0.blockID == $1.0 && $0.real == $1.1 && $0.iphone == $1.2 && $0.withoutSession == $1.3 }
        try checks.check("Attribution gives exactly the previous values (seed \(seed))", same)
        let range = DateInterval(start: at(-60), end: at(0, day: 3))
        let totals = UsageTotals(intervals: intervals, range: range)
        try checks.check("Usage totals stay positive and bounded (seed \(seed))", totals.combined > 0 && totals.combined <= range.duration)
    }
    // A month of real-sized days (≈750 intervals each), as «Semana · Repaso» reads it, must not freeze the window.
    let (sessions, blocks, intervals) = load(days: 30, perDay: 750, seed: 3)
    let start = ProcessInfo.processInfo.systemUptime
    let month = UsageAttribution(sessions: sessions, blocks: blocks, intervals: intervals)
    let elapsed = ProcessInfo.processInfo.systemUptime - start
    try checks.check("A month of usage is attributed within 60 ms (took \(Int(elapsed * 1000)) ms)", elapsed < 0.06 && month.blocks.count == blocks.count)
}
