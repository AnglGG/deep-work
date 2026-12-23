import Foundation

/// A row the coordinator offers to search: a task, a block or an event.
public struct CaptureRow: Hashable, Identifiable {
    public var id: String
    public var title: String
    /// For example "Todoist · Bazar".
    public var detail: String
    /// Searched too, after the titles.
    public var project: String
    /// When it is; nil with no date. An open task with a date is not over until it is done: its hours have no end.
    public var hours: DateInterval?
    public var done: Bool
    /// What a meeting that repeats shares with its other days; empty when it does not repeat.
    public var series: String
    public init(id: String, title: String, detail: String = "", project: String = "", hours: DateInterval? = nil, done: Bool = false, series: String = "") {
        self.id = id; self.title = title; self.detail = detail; self.project = project; self.hours = hours; self.done = done; self.series = series
    }
}

/// Rows folded once, so each keystroke only compares strings.
public struct CaptureIndex {
    private struct Entry { let row: CaptureRow; let title: String, project: String; let words: [Substring]; let order: Int }
    private let entries: [Entry]

    public init(_ rows: [CaptureRow]) {
        entries = rows.enumerated().map { index, row in
            let title = fold(row.title)
            return Entry(row: row, title: title, project: row.project.isEmpty ? "" : fold(row.project), words: title.split { !$0.isLetter && !$0.isNumber }, order: index)
        }
    }

    private struct Match { let entry: Entry; let first: Substring; let tier: Int }
    /// Every query word must appear in the title or the project, ignoring case and accents. Tiers: whole title, title prefix, word
    /// prefixes, substrings, and last what needs the project.
    private func matches(_ query: String) -> [Match] {
        let folded = fold(query.precomposedStringWithCanonicalMapping).trimmingCharacters(in: .whitespaces)
        let tokens = folded.split { !$0.isLetter && !$0.isNumber }
        guard !tokens.isEmpty else { return [] }
        return entries.compactMap { entry in
            guard tokens.allSatisfy({ entry.title.contains($0) }) else {
                return tokens.allSatisfy { entry.title.contains($0) || entry.project.contains($0) } ? Match(entry: entry, first: tokens[0], tier: 4) : nil
            }
            let tier = entry.title == folded ? 0 : entry.title.hasPrefix(folded) ? 1
                : tokens.allSatisfy({ token in entry.words.contains { $0.hasPrefix(token) } }) ? 2 : 3
            return Match(entry: entry, first: tokens[0], tier: tier)
        }
    }

    /// Tasks: by tier; ties by earlier match, shorter title and the given order.
    public func search(_ query: String, limit: Int = 6) -> [CaptureRow] {
        matches(query).map { match -> (tier: Int, position: Int, length: Int, order: Int, row: CaptureRow) in
            let title = match.entry.title
            let position = title.range(of: match.first).map { title.distance(from: title.startIndex, to: $0.lowerBound) } ?? 0
            return (match.tier, position, title.count, match.entry.order, match.entry.row)
        }.sorted { ($0.tier, $0.position, $0.length, $0.order) < ($1.tier, $1.position, $1.length, $1.order) }.prefix(limit).map(\.row)
    }

    /// Tasks, blocks and events in one list: found by the beginning of a word of the title, then by its middle, then by the project.
    /// In each: what is on or ahead, the closest to `now` first; what has no date; what has passed; what is done. Of a series only
    /// one: its next day, or its last when none is left.
    public func find(_ query: String, now: Date, limit: Int = .max) -> [CaptureRow] {
        var series = Set<String>()
        return matches(query).map { match -> (place: Int, turn: Int, away: TimeInterval, order: Int, row: CaptureRow) in
            let row = match.entry.row, place = max(0, match.tier - 2), order = match.entry.order
            guard !row.done else { return (place, 3, 0, order, row) }
            guard let hours = row.hours else { return (place, 1, 0, order, row) }
            return hours.end <= now ? (place, 2, now.timeIntervalSince(hours.end), order, row) : (place, 0, max(0, hours.start.timeIntervalSince(now)), order, row)
        }.sorted { ($0.place, $0.turn, $0.away, $0.order) < ($1.place, $1.turn, $1.away, $1.order) }.map(\.row)
            .filter { $0.series.isEmpty || series.insert($0.series).inserted }.prefix(limit).map { $0 }
    }
}
