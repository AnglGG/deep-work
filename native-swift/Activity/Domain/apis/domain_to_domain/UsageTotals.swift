import Foundation

/// Usage totals for a range, per app and per device.
///
/// Where Mac and iPhone overlap the iPhone wins (it is painted on top), so
/// `devices[.mac] + devices[.iphone] == combined` and nothing is counted twice.
public struct UsageTotals: Equatable, Sendable {
    public var range: DateInterval
    public var apps: [AppUsage]
    public var devices: [UsageDevice: TimeInterval]
    public var combined: TimeInterval

    public init(intervals: [UsageInterval], range: DateInterval) {
        let window = Span(start: range.start, end: range.end)
        func clipped(_ interval: UsageInterval) -> Span {
            Span(start: max(interval.start, window.start), end: min(interval.end, window.end))
        }
        let iphone = Spans.union(intervals.filter { $0.device == .iphone }.map(clipped))
        let mac = Spans.subtract(Spans.union(intervals.filter { $0.device == .mac }.map(clipped)), iphone)
        var apps: [AppUsage] = []
        for group in Dictionary(grouping: intervals, by: { [$0.device.rawValue, $0.bundleID] }).values {
            let first = group[0]
            var spans = Spans.union(group.map(clipped))
            if first.device == .mac { spans = Spans.subtract(spans, iphone) }
            let usage = AppUsage(device: first.device, bundleID: first.bundleID,
                                 appName: group.lazy.compactMap(\.appName).first, seconds: Spans.total(spans))
            UsageAttribution.add(usage, to: &apps)
        }
        self.range = range
        self.apps = UsageAttribution.sorted(apps)
        devices = [.mac: Spans.total(mac), .iphone: Spans.total(iphone)]
        combined = Spans.total(mac) + Spans.total(iphone)
    }

    public static func day(containing date: Date, intervals: [UsageInterval],
                           calendar: Calendar = .current) -> UsageTotals {
        UsageTotals(intervals: intervals, range: calendar.dateInterval(of: .day, for: date)!)
    }

    public static func week(containing date: Date, intervals: [UsageInterval],
                            calendar: Calendar = .current) -> UsageTotals {
        UsageTotals(intervals: intervals, range: calendar.dateInterval(of: .weekOfYear, for: date)!)
    }
}
