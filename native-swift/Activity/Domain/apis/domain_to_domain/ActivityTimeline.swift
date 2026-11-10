import Foundation

/// The apps that count as work on the calendar's activity strip (editable in Ajustes; `standard` when never edited).
///
/// Only bundle IDs are recorded, so a browser stays «otro» whatever page it shows: the work done in a web app
/// cannot be told from a video in the same browser.
public struct WorkList: Codable, Equatable, Sendable {
    public var apps: [DistractionApp]
    public init(apps: [DistractionApp]) { self.apps = apps }

    public static let standard = WorkList(apps: [
        DistractionApp(name: "T3 Code", bundleIDs: ["com.t3tools.t3code"]),
        DistractionApp(name: "Deep Work", bundleIDs: ["local.angel.deepwork"]),
        DistractionApp(name: "Xcode", bundleIDs: ["com.apple.dt.Xcode"]),
        DistractionApp(name: "Terminal", bundleIDs: ["com.apple.Terminal"]),
        DistractionApp(name: "Ghostty", bundleIDs: ["com.mitchellh.ghostty"]),
        DistractionApp(name: "Visual Studio Code", bundleIDs: ["com.microsoft.VSCode"]),
        DistractionApp(name: "Cursor", bundleIDs: ["com.todesktop.230313mzl4w4u92"]),
        DistractionApp(name: "Zed", bundleIDs: ["dev.zed.Zed"]),
        DistractionApp(name: "Claude", bundleIDs: ["com.anthropic.claudefordesktop"]),
        DistractionApp(name: "Notion", bundleIDs: ["notion.id"]),
        DistractionApp(name: "Todoist", bundleIDs: ["com.todoist.mac.Todoist", "com.todoist.ios"]),
        DistractionApp(name: "Linear", bundleIDs: ["com.linear"]),
        DistractionApp(name: "Figma", bundleIDs: ["com.figma.Desktop"]),
        DistractionApp(name: "Word", bundleIDs: ["com.microsoft.Word"]),
        DistractionApp(name: "Excel", bundleIDs: ["com.microsoft.Excel"]),
        DistractionApp(name: "PowerPoint", bundleIDs: ["com.microsoft.Powerpoint"]),
        DistractionApp(name: "Pages", bundleIDs: ["com.apple.iWork.Pages"]),
        DistractionApp(name: "Numbers", bundleIDs: ["com.apple.iWork.Numbers"]),
        DistractionApp(name: "Keynote", bundleIDs: ["com.apple.iWork.Keynote"]),
    ])

    /// Ajustes shows the list as names, and apps outside the standard list as their bundle IDs.
    public var text: String {
        apps.map { app in Self.standard.apps.contains(app) ? app.name : app.bundleIDs.joined(separator: ", ") }.joined(separator: ", ")
    }

    /// Names from the standard list or bundle IDs, separated by commas or new lines; an unknown name is refused.
    public static func parse(_ text: String) -> Result<WorkList, DistractionListError> {
        var apps: [DistractionApp] = []
        for raw in text.split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == ";" }) {
            let word = raw.trimmingCharacters(in: .whitespaces)
            guard !word.isEmpty else { continue }
            let entry: DistractionApp
            if let known = standard.apps.first(where: { $0.name.lowercased() == word.lowercased() }) { entry = known }
            else if word.contains("."), !word.contains(" ") {
                entry = standard.app(word) ?? DistractionApp(name: UsageNames.name(bundleID: word, appName: nil, list: DistractionList(apps: [])), bundleIDs: [word])
            } else { return .failure(DistractionListError(word: word)) }
            if !apps.contains(entry) { apps.append(entry) }
        }
        return .success(WorkList(apps: apps))
    }

    public func app(_ bundleID: String) -> DistractionApp? {
        let key = UsageNames.canonical(bundleID)
        return apps.first { $0.bundleIDs.contains { UsageNames.canonical($0) == key } }
    }
}

public enum ActivityCategory: String, Equatable, Sendable { case work, distraction, other }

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

    public static func segments(_ intervals: [UsageInterval], in range: DateInterval, work: WorkList = .standard,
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
            let category: ActivityCategory = distractions.app(interval.bundleID) != nil ? .distraction
                : work.app(interval.bundleID) != nil ? .work : .other
            result.append(ActivitySegment(device: interval.device, bundleID: interval.bundleID,
                                          name: work.app(interval.bundleID)?.name ?? name, category: category,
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
