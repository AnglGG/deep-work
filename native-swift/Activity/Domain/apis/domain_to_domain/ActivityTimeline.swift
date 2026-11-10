import Foundation

/// Everything counts as work except the apps in the distraction list (Ajustes › Distracciones).
public enum ActivityCategory: String, Equatable, Sendable { case work, distraction }

/// One stretch of the day in one app: «10:05–11:40 · T3 Code · Mac».
public struct ActivitySegment: Equatable, Sendable {
    public var device: UsageDevice
    public var bundleID: String
    public var name: String
    public var category: ActivityCategory
    public var start: Date
    public var end: Date
    public init(device: UsageDevice, bundleID: String, name: String, category: ActivityCategory, start: Date, end: Date) {
        self.device = device; self.bundleID = bundleID; self.name = name; self.category = category; self.start = start; self.end = end
    }
    public var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

/// One stretch of use with its apps, most used first: «13:04–13:41 · T3 Code 28 min, WhatsApp 4 min».
public struct ActivityBlock: Equatable, Sendable {
    public struct App: Equatable, Sendable {
        public var name: String
        public var category: ActivityCategory
        public var device: UsageDevice
        public var seconds: TimeInterval
    }
    public var start: Date
    public var end: Date
    public var apps: [App]
    /// When the distraction happened inside the stretch (pauses under two minutes joined), to paint it at its hours.
    public var distraction: [DateInterval] = []
}

/// What the day really was, app by app, on the Mac and the iPhone, whatever was planned.
///
/// Where both devices overlap the iPhone wins (the Mac was only left open). Consecutive stretches of the same app on
/// the same device split by a pause shorter than `joinGap` are one stretch; a switch to another app always cuts it.
public enum ActivityTimeline {
    public static let joinGap: TimeInterval = 120

    public static func segments(_ intervals: [UsageInterval], in range: DateInterval,
                                distractions: DistractionList = .standard, joinGap: TimeInterval = joinGap) -> [ActivitySegment] {
        func clipped(_ interval: UsageInterval) -> Span? {
            let span = Span(start: max(interval.start, range.start), end: min(interval.end, range.end))
            return span.length > 0 ? span : nil
        }
        let phone = intervals.filter { $0.device == .iphone }
        let phoneUnion = Spans.union(phone.compactMap(clipped))
        var pieces: [(UsageInterval, Span)] = phone.compactMap { interval in clipped(interval).map { (interval, $0) } }
        for interval in intervals where interval.device == .mac {
            guard let span = clipped(interval) else { continue }
            pieces += Spans.subtract([span], phoneUnion).map { (interval, $0) }
        }
        pieces.sort { ($0.1.start, $0.1.end) < ($1.1.start, $1.1.end) }

        var result: [ActivitySegment] = []
        for (interval, span) in pieces {
            if let last = result.last, last.device == interval.device,
               UsageNames.canonical(last.bundleID) == UsageNames.canonical(interval.bundleID),
               span.start.timeIntervalSince(last.end) <= joinGap {
                result[result.count - 1].end = max(last.end, span.end); continue
            }
            let name = clean(UsageNames.name(bundleID: interval.bundleID, appName: interval.appName, list: distractions))
            let category: ActivityCategory = distractions.app(interval.bundleID) != nil ? .distraction : .work
            result.append(ActivitySegment(device: interval.device, bundleID: interval.bundleID, name: name, category: category,
                                          start: span.start, end: span.end))
        }
        return result
    }

    /// Pause that ends a stretch of use, and the shortest stretch worth drawing.
    /// (Measured on a real day: 232 app switches read as 6 stretches; anything shorter is a glance, not work.)
    public static let blockGap: TimeInterval = 600, blockMinimum: TimeInterval = 600

    /// The day as readable stretches of use: app switches every few minutes are one stretch until a pause longer
    /// than `gap`; each stretch lists its apps by time used. Stretches shorter than `minimum` are left out.
    public static func blocks(_ segments: [ActivitySegment], gap: TimeInterval = blockGap,
                              minimum: TimeInterval = blockMinimum) -> [ActivityBlock] {
        var blocks: [ActivityBlock] = []
        var used: [[ActivityBlock.App]] = []
        for segment in segments.sorted(by: { $0.start < $1.start }) where segment.duration > 0 {
            if let last = blocks.last, segment.start.timeIntervalSince(last.end) <= gap {
                blocks[blocks.count - 1].end = max(last.end, segment.end)
            } else {
                blocks.append(ActivityBlock(start: segment.start, end: segment.end, apps: [])); used.append([])
            }
            let app = ActivityBlock.App(name: segment.name, category: segment.category, device: segment.device, seconds: segment.duration)
            if let index = used[used.count - 1].firstIndex(where: { $0.name == app.name && $0.device == app.device }) {
                used[used.count - 1][index].seconds += app.seconds
            } else { used[used.count - 1].append(app) }
            if segment.category == .distraction {
                var spans = blocks[blocks.count - 1].distraction
                if let last = spans.last, segment.start.timeIntervalSince(last.end) <= 120 {
                    spans[spans.count - 1] = DateInterval(start: last.start, end: max(last.end, segment.end))
                } else { spans.append(DateInterval(start: segment.start, end: segment.end)) }
                blocks[blocks.count - 1].distraction = spans
            }
        }
        return zip(blocks, used).compactMap { block, apps in
            guard block.end.timeIntervalSince(block.start) >= minimum else { return nil }
            var block = block
            block.apps = apps.sorted { $0.seconds > $1.seconds }
            return block
        }
    }

    /// App names can carry invisible marks (WhatsApp's starts with U+200E): they are dropped,
    /// and so is a release tag at the end («T3 Code (Beta)» reads «T3 Code»).
    static func clean(_ name: String) -> String {
        var name = String(name.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint && $0.properties.generalCategory != .format })
            .trimmingCharacters(in: .whitespaces)
        if let open = name.range(of: " (", options: .backwards), name.hasSuffix(")"), open.lowerBound > name.startIndex {
            name = String(name[..<open.lowerBound])
        }
        return name
    }
}
