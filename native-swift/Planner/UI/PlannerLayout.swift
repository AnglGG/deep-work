import AppKit

/// Label parts of an item: `lead` and `figure` always stay whole; only `title` is shortened.
struct PlannerLabel: Equatable {
    var lead: String?
    var title: String
    var figure: String?
    var secondary: String?
}
/// What an item draws: an inline line («título · cifra») or a title line followed by figure lines.
struct PlannerLines: Equatable {
    /// Lead on its own line («Propuesta») when it would leave the title with almost nothing.
    var lead: String? = nil
    var title: String
    var figure: [String]
    var inline: Bool
    var secondary: String?
}

enum PlannerText {
    static let titleFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
    static let figureFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    static let lineHeight: CGFloat = 14
    static let separator = " · "

    /// «0», «15 min», «2 h», «1 h 40».
    static func duration(_ minutes: Int) -> String {
        let value = max(0, minutes)
        if value == 0 { return "0" }
        if value < 60 { return "\(value) min" }
        return value % 60 == 0 ? "\(value / 60) h" : "\(value / 60) h " + String(format: "%02d", value % 60)
    }
    static func minutes(_ start: Date, _ end: Date) -> Int { max(0, Int((end.timeIntervalSince(start) / 60).rounded())) }

    /// Text equivalent of fill and hatching: «1 h 40 de 2 h · iPhone 15 min».
    static func figure(_ item: PlannerItem, now: Date) -> String? {
        let iPhone = item.iPhoneMinutes > 0 ? separator + "iPhone " + duration(item.iPhoneMinutes) : ""
        switch item.kind {
        case .block:
            let planned = duration(minutes(item.start, item.end))
            let happened = item.session != nil || item.iPhoneMinutes > 0 || item.end <= now
            return happened ? duration(item.realMinutes) + " de " + planned + iPhone : planned
        case .session: return duration(item.realMinutes) + iPhone
        case .proposal: return duration(minutes(item.start, item.end))
        case .routine: return nil
        case .event: return nil
        }
    }
    static func label(_ item: PlannerItem, now: Date) -> PlannerLabel {
        let origin = [item.source, item.project].compactMap { $0 }.joined(separator: separator)
        switch item.kind {
        case .session: return PlannerLabel(lead: "Sin planificar", title: item.title, figure: figure(item, now: now), secondary: origin.isEmpty ? nil : origin)
        case .proposal: return PlannerLabel(lead: "Propuesta", title: item.title, figure: figure(item, now: now), secondary: nil)
        case .event: return PlannerLabel(lead: nil, title: item.title, figure: nil, secondary: item.account)
        case .routine: return PlannerLabel(lead: nil, title: item.title, figure: nil, secondary: item.streak.map { "racha \($0)" })
        case .block: return PlannerLabel(lead: nil, title: item.title, figure: figure(item, now: now), secondary: origin.isEmpty ? nil : origin)
        }
    }
    /// One line with the whole label, as the help tag shows it.
    static func full(_ label: PlannerLabel) -> String {
        [label.lead, label.title, label.figure].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: separator)
    }
    static func kindName(_ item: PlannerItem) -> String {
        let depth = item.depth == .deep ? "profundo" : "superficial"
        switch item.kind {
        case .block: return "Bloque " + depth
        case .session: return "Sesión sin planificar, " + depth
        case .event: return "Evento de Google"
        case .routine: return item.done ? "Rutina hecha" : "Rutina pendiente"
        case .proposal: return "Propuesta de la IA, " + depth
        }
    }
    /// Full VoiceOver label: kind, whole title, hours and the same figure the block draws.
    static func accessibility(_ item: PlannerItem, now: Date, calendar: Calendar) -> String {
        let hours = clock(item.start, calendar) + " a " + clock(item.end, calendar)
        let origin = [item.source, item.project, item.account].compactMap { $0 }.joined(separator: separator)
        return [kindName(item), "«" + item.title + "»", hours, figure(item, now: now), origin.isEmpty ? nil : origin]
            .compactMap { $0 }.joined(separator: ", ")
    }
    static func clock(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return "\(parts.hour ?? 0):" + String(format: "%02d", parts.minute ?? 0)
    }

    static func width(_ text: String, _ font: NSFont) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) }
    /// Shortens only `title` (with «…») so that `prefix + title` fits; nil when not even one character fits.
    static func shorten(_ title: String, prefix: String = "", width available: CGFloat, font: NSFont = titleFont) -> String? {
        if width(prefix + title, font) <= available { return title }
        let characters = Array(title)
        var low = 0, high = characters.count
        while low < high {
            let middle = (low + high + 1) / 2
            if width(prefix + String(characters[..<middle]).trimmingCharacters(in: .whitespaces) + "…", font) <= available { low = middle } else { high = middle - 1 }
        }
        return low == 0 ? nil : String(characters[..<low]).trimmingCharacters(in: .whitespaces) + "…"
    }
    /// Wraps the figure by its parts («1 h de 45 min» / «iPhone 10 min»; the line break stands for « · »),
    /// and a part by words only when it is wider than the line. Never cut.
    static func wrap(_ text: String, width available: CGFloat) -> [String] {
        var lines: [String] = [], current = ""
        for unit in text.components(separatedBy: separator) {
            let joined = current.isEmpty ? unit : current + separator + unit
            if width(joined, figureFont) <= available { current = joined; continue }
            if !current.isEmpty { lines.append(current); current = "" }
            // A number never leaves its unit: «2 h», «15 min».
            let words = unit.split(separator: " ").map(String.init).reduce(into: [String]()) { words, word in
                if ["h", "min"].contains(word), let last = words.popLast() { words.append(last + " " + word) } else { words.append(word) }
            }
            for word in words {
                let candidate = current.isEmpty ? word : current + " " + word
                if current.isEmpty || width(candidate, figureFont) <= available { current = candidate } else { lines.append(current); current = word }
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }
    static func lines(_ label: PlannerLabel, width available: CGFloat, height: CGFloat) -> PlannerLines {
        let rows = max(1, Int((height - 6) / lineHeight))
        let lead = label.lead.map { $0 + separator } ?? ""
        let figure = label.figure ?? ""
        let figureLines = figure.isEmpty ? [] : wrap(figure, width: available)
        if rows >= 2 && rows >= 1 + figureLines.count {
            let shortened = shorten(label.title, prefix: lead, width: available)
            if let own = label.lead, rows >= 2 + figureLines.count, (shortened?.count ?? 0) < min(8, label.title.count) {
                let title = shorten(label.title, width: available) ?? ""
                return PlannerLines(lead: own, title: title, figure: figureLines, inline: false, secondary: rows > 2 + figureLines.count ? label.secondary : nil)
            }
            let used = 1 + figureLines.count
            return PlannerLines(title: shortened.map { lead + $0 } ?? (label.lead ?? ""), figure: figureLines, inline: false, secondary: rows > used ? label.secondary : nil)
        }
        // Not enough rows for both: the figure keeps its lines and the title gives way (it stays in help and VoiceOver).
        if rows >= 2 && rows >= figureLines.count && figureLines.count > 1 { return PlannerLines(title: "", figure: figureLines, inline: false, secondary: nil) }
        // One row: the figure keeps its place and the title gives way.
        let tail = figure.isEmpty ? "" : separator + figure
        let budget = available - width(tail, figureFont)
        if let title = shorten(label.title, prefix: lead, width: budget) {
            // A routine's streak follows its whole title only when both fit.
            let extra = label.secondary.flatMap { figure.isEmpty && title == label.title && width(lead + title, titleFont) + width(separator + $0, figureFont) <= available ? $0 : nil }
            return PlannerLines(title: lead + title, figure: figure.isEmpty ? [] : [figure], inline: true, secondary: extra)
        }
        if let leadOnly = label.lead, width(leadOnly + tail, figureFont) <= available { return PlannerLines(title: leadOnly, figure: figure.isEmpty ? [] : [figure], inline: true, secondary: nil) }
        return PlannerLines(title: "", figure: figure.isEmpty ? [] : [figure], inline: true, secondary: nil)
    }
}

/// Where each visible item sits. Flipped coordinates: y grows with the time of day.
struct PlannerPlacement {
    let item: PlannerItem, day: Int, lane: Int, lanes: Int
    /// Narrow column: later lanes are offset and drawn over the earlier ones instead of splitting the width.
    let cascaded: Bool
    /// Whole drawn extent (outline, fill run past it and hatching).
    let frame: NSRect
    /// In `frame` coordinates.
    let outline: NSRect, fill: NSRect?, hatches: [NSRect]
    /// Cascaded and covered by a later lane: width of the strip left uncovered, where its label goes.
    var uncovered: CGFloat? = nil
}

struct PlannerGeometry {
    static let hourHeight: CGFloat = 48, gutter: CGFloat = 48, minimumHeight: CGFloat = 24, snapMinutes = 15, minimumLaneWidth: CGFloat = 64
    let days: [Date], calendar: Calendar, width: CGFloat
    var height: CGFloat { 24 * Self.hourHeight }
    var columnWidth: CGFloat { max(1, (width - Self.gutter) / CGFloat(days.count)) }

    init(state: PlannerState, width: CGFloat) {
        calendar = state.calendar; self.width = width
        days = Self.days(mode: state.mode, anchor: state.anchor, calendar: state.calendar)
    }
    static func firstDay(mode: PlannerMode, anchor: Date, calendar: Calendar) -> Date {
        mode == .week ? (calendar.dateInterval(of: .weekOfYear, for: anchor)?.start ?? calendar.startOfDay(for: anchor)) : calendar.startOfDay(for: anchor)
    }
    static func days(mode: PlannerMode, anchor: Date, calendar: Calendar) -> [Date] {
        let first = firstDay(mode: mode, anchor: anchor, calendar: calendar)
        return (0..<mode.days).map { calendar.date(byAdding: .day, value: $0, to: first)! }
    }
    func columnX(_ day: Int) -> CGFloat { Self.gutter + CGFloat(day) * columnWidth }
    /// Lines are wall-clock hours, so y follows the local clock (DST days have 23 or 25 elapsed hours);
    /// outside the day it continues by elapsed time.
    func y(_ date: Date, day: Int) -> CGFloat {
        let start = days[day], end = dayEnd(day), hours: Double
        if date <= start { hours = date.timeIntervalSince(start) / 3600 }
        else if date >= end { hours = 24 + date.timeIntervalSince(end) / 3600 }
        else {
            let c = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
            hours = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60 + (Double(c.second ?? 0) + Double(c.nanosecond ?? 0) / 1e9) / 3600
        }
        return CGFloat(hours) * Self.hourHeight
    }
    /// Inverse of `y`: the local wall-clock time `minutes` after midnight (a skipped time gives the next valid one).
    func date(day: Int, minutes: Int) -> Date {
        if minutes >= 24 * 60 { return dayEnd(day) }
        let value = max(0, minutes)
        return calendar.date(bySettingHour: value / 60, minute: value % 60, second: 0, of: days[day], matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)
            ?? days[day].addingTimeInterval(TimeInterval(value * 60))
    }
    func dayIndex(_ date: Date) -> Int? { days.firstIndex(of: calendar.startOfDay(for: date)) }
    /// Day column and snapped time under a point, nil over the hour gutter.
    func time(at point: NSPoint) -> (day: Int, date: Date)? {
        guard point.x >= Self.gutter, !days.isEmpty else { return nil }
        let day = min(days.count - 1, max(0, Int((point.x - Self.gutter) / columnWidth)))
        return (day, snap(day: day, y: point.y))
    }
    func snap(day: Int, y: CGFloat, rule: FloatingPointRoundingRule = .toNearestOrAwayFromZero) -> Date {
        let step = Double(Self.snapMinutes)
        let minutes = (Double(min(max(0, y), height) / Self.hourHeight) * 60 / step).rounded(rule) * step
        return date(day: day, minutes: Int(minutes))
    }
    func dayEnd(_ day: Int) -> Date { calendar.date(byAdding: .day, value: 1, to: days[day])! }

    static func visible(_ items: [PlannerItem], mode: PlannerMode) -> [PlannerItem] {
        items.filter { mode != .week || $0.kind != .routine }
    }
    /// Drawn interval: the outline plus any fill or hatching that runs past it.
    static func extent(_ item: PlannerItem) -> (Date, Date) {
        let starts = [item.start] + [item.session?.start].compactMap { $0 } + item.iPhone.map(\.start)
        let ends = [item.end] + [item.session?.end].compactMap { $0 } + item.iPhone.map(\.end)
        return (starts.min()!, ends.max()!)
    }
    /// Side-by-side columns for items whose drawn extents overlap (also through the minimum height).
    static func lanes(_ spans: [(id: String, start: Date, end: Date)]) -> [String: (lane: Int, count: Int)] {
        var output: [String: (Int, Int)] = [:], cluster: [(String, Int)] = [], ends: [Date] = [], clusterEnd = Date.distantPast
        func finish() { for (id, lane) in cluster { output[id] = (lane, ends.count) }; cluster = []; ends = [] }
        for span in spans.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
            if span.start >= clusterEnd { finish() }
            let lane = ends.firstIndex { $0 <= span.start } ?? ends.count
            if lane == ends.count { ends.append(span.end) } else { ends[lane] = span.end }
            cluster.append((span.id, lane)); clusterEnd = max(clusterEnd, span.end)
        }
        finish(); return output
    }
    func placements(_ items: [PlannerItem], mode: PlannerMode) -> [PlannerPlacement] {
        let minimum = TimeInterval(Self.minimumHeight / Self.hourHeight * 3600)
        var byDay: [Int: [(PlannerItem, Date, Date)]] = [:]
        for item in Self.visible(items, mode: mode) {
            guard let day = dayIndex(item.start) else { continue }
            let (start, end) = Self.extent(item)
            let clippedEnd = min(dayEnd(day), max(end, start.addingTimeInterval(minimum)))
            byDay[day, default: []].append((item, max(days[day], start), clippedEnd))
        }
        var result: [PlannerPlacement] = []
        for (day, entries) in byDay.sorted(by: { $0.key < $1.key }) {
            let lanes = Self.lanes(entries.map { ($0.0.id, $0.1, $0.2) })
            for (item, start, end) in entries {
                let (lane, count) = lanes[item.id]!
                let inner = columnWidth - 4, laneWidth = inner / CGFloat(count), cascaded = count > 1 && laneWidth < Self.minimumLaneWidth
                let top = y(start, day: day), bottom = max(top + Self.minimumHeight, y(end, day: day))
                // Each later lane leaves an equal strip uncovered, so every covered label stays readable.
                let step = inner / CGFloat(count)
                let frame = cascaded ? NSRect(x: columnX(day) + 2 + CGFloat(lane) * step, y: top, width: max(1, inner - CGFloat(lane) * step), height: bottom - top)
                    : NSRect(x: columnX(day) + 2 + CGFloat(lane) * laneWidth, y: top, width: max(1, laneWidth - (count > 1 ? 2 : 0)), height: bottom - top)
                func local(_ a: Date, _ b: Date, minimumHeight: CGFloat = 0) -> NSRect {
                    let from = y(max(a, days[day]), day: day) - top, to = y(min(b, dayEnd(day)), day: day) - top
                    return NSRect(x: 0, y: from, width: frame.width, height: max(minimumHeight, to - from))
                }
                let outline = local(item.start, item.end, minimumHeight: Self.minimumHeight)
                let fill: NSRect? = item.kind == .session ? outline : item.kind == .block ? item.session.map { local($0.start, $0.end) } : nil
                let hatches = item.iPhone.map { local($0.start, $0.end) }.filter { $0.height > 0 }
                result.append(PlannerPlacement(item: item, day: day, lane: lane, lanes: count, cascaded: cascaded, frame: frame, outline: outline, fill: fill, hatches: hatches))
            }
        }
        for index in result.indices where result[index].cascaded {
            let own = result[index]
            let over = result.filter { $0.day == own.day && $0.lane > own.lane && $0.frame.minY < own.frame.maxY && $0.frame.maxY > own.frame.minY }
            if let left = over.map(\.frame.minX).min() { result[index].uncovered = left - own.frame.minX }
        }
        // Higher lanes last: they are drawn on top and win hit tests.
        return result.sorted { ($0.lane, $0.day, $0.frame.minY) < ($1.lane, $1.day, $1.frame.minY) }
    }
}
