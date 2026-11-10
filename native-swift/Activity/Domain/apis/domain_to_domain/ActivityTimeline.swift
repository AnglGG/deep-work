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

    /// App names can carry invisible marks (WhatsApp's starts with U+200E): they are dropped.
    static func clean(_ name: String) -> String {
        String(name.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint && $0.properties.generalCategory != .format })
            .trimmingCharacters(in: .whitespaces)
    }
}
