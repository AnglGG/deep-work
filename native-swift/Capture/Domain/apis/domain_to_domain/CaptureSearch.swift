import Foundation

/// A row the coordinator offers to search (a task title with its origin and project as detail).
public struct CaptureRow: Hashable, Identifiable {
    public var id: String
    public var title: String
    /// For example "Todoist · Bazar".
    public var detail: String
    public init(id: String, title: String, detail: String) { self.id = id; self.title = title; self.detail = detail }
}

/// Rows folded once, so each keystroke only compares strings.
public struct CaptureIndex {
    private struct Entry { let row: CaptureRow; let title: String; let words: [Substring]; let order: Int }
    private let entries: [Entry]

    public init(_ rows: [CaptureRow]) {
        entries = rows.enumerated().map { index, row in
            let title = fold(row.title)
            return Entry(row: row, title: title, words: title.split { !$0.isLetter && !$0.isNumber }, order: index)
        }
    }

    /// Every query word must appear in the title, ignoring case and accents. Order: whole title, title prefix,
    /// word prefixes, then substrings; ties by earlier match, shorter title and the given order.
    public func search(_ query: String, limit: Int = 6) -> [CaptureRow] {
        let folded = fold(query.precomposedStringWithCanonicalMapping).trimmingCharacters(in: .whitespaces)
        let tokens = folded.split { !$0.isLetter && !$0.isNumber }
        guard !tokens.isEmpty else { return [] }
        var scored: [(tier: Int, position: Int, length: Int, order: Int, row: CaptureRow)] = []
        for entry in entries {
            guard tokens.allSatisfy({ entry.title.contains($0) }) else { continue }
            let tier = entry.title == folded ? 0 : entry.title.hasPrefix(folded) ? 1
                : tokens.allSatisfy({ token in entry.words.contains { $0.hasPrefix(token) } }) ? 2 : 3
            let position = entry.title.range(of: tokens[0]).map { entry.title.distance(from: entry.title.startIndex, to: $0.lowerBound) } ?? 0
            scored.append((tier, position, entry.title.count, entry.order, entry.row))
        }
        scored.sort { ($0.tier, $0.position, $0.length, $0.order) < ($1.tier, $1.position, $1.length, $1.order) }
        return scored.prefix(limit).map(\.row)
    }
}
