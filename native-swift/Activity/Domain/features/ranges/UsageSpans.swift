import Foundation

/// Half-open time span [start, end) used by attribution and totals.
struct Span: Equatable {
    var start: Date
    var end: Date
    var length: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

enum Spans {
    /// Sorted, non-overlapping union.
    static func union(_ spans: [Span]) -> [Span] {
        var result: [Span] = []
        for span in spans.filter({ $0.end > $0.start }).sorted(by: { $0.start < $1.start }) {
            if let last = result.last, span.start <= last.end {
                result[result.count - 1].end = max(last.end, span.end)
            } else {
                result.append(span)
            }
        }
        return result
    }

    /// `spans` minus the union `cut`; both sorted unions. Only the holes that meet each span are visited
    /// (a union's ends grow with its starts), so long usage days stay linear instead of spans × holes.
    static func subtract(_ spans: [Span], _ cut: [Span]) -> [Span] {
        var result: [Span] = []
        for span in spans {
            var pieces = [span]
            var index = firstEnding(after: span.start, in: cut)
            while index < cut.count, cut[index].start < span.end {
                let hole = cut[index]; index += 1
                pieces = pieces.flatMap { piece -> [Span] in
                    guard hole.end > piece.start && hole.start < piece.end else { return [piece] }
                    return [Span(start: piece.start, end: hole.start), Span(start: hole.end, end: piece.end)]
                        .filter { $0.end > $0.start }
                }
            }
            result += pieces
        }
        return result
    }

    /// Adds `span` to the sorted union `spans`, as `union(spans + [span])` would, merging only its neighbours.
    static func insert(_ span: Span, into spans: inout [Span]) {
        guard span.end > span.start else { return }
        let low = firstEnding(atOrAfter: span.start, in: spans)
        var high = low
        while high < spans.count, spans[high].start <= span.end { high += 1 }
        guard low < high else { spans.insert(span, at: low); return }
        let merged = Span(start: min(span.start, spans[low].start), end: max(span.end, spans[high - 1].end))
        spans.replaceSubrange(low..<high, with: [merged])
    }

    /// First span of a sorted union whose end is after `time` (binary search).
    static func firstEnding(after time: Date, in spans: [Span]) -> Int {
        var low = 0, high = spans.count
        while low < high { let middle = (low + high) / 2; if spans[middle].end > time { high = middle } else { low = middle + 1 } }
        return low
    }

    /// First span of a sorted union whose end is at or after `time`: touching spans merge in a union.
    static func firstEnding(atOrAfter time: Date, in spans: [Span]) -> Int {
        var low = 0, high = spans.count
        while low < high { let middle = (low + high) / 2; if spans[middle].end >= time { high = middle } else { low = middle + 1 } }
        return low
    }

    /// Time of the sorted union `spans` inside `window`; spans outside it add nothing, so only those that meet it are read.
    static func overlap(_ spans: [Span], _ window: Span) -> TimeInterval {
        var total: TimeInterval = 0, index = firstEnding(after: window.start, in: spans)
        while index < spans.count, spans[index].start < window.end {
            total += Span(start: max(spans[index].start, window.start), end: min(spans[index].end, window.end)).length; index += 1
        }
        return total
    }

    static func total(_ spans: [Span]) -> TimeInterval { spans.reduce(0) { $0 + $1.length } }
}
