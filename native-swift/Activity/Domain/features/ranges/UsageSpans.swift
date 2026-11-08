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

    /// `spans` minus the union `cut`; both sorted unions.
    static func subtract(_ spans: [Span], _ cut: [Span]) -> [Span] {
        var result: [Span] = []
        for span in spans {
            var pieces = [span]
            for hole in cut where hole.end > span.start && hole.start < span.end {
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

    static func overlap(_ spans: [Span], _ window: Span) -> TimeInterval {
        spans.reduce(0) { total, span in
            total + Span(start: max(span.start, window.start), end: min(span.end, window.end)).length
        }
    }

    static func total(_ spans: [Span]) -> TimeInterval { spans.reduce(0) { $0 + $1.length } }
}
