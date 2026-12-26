import AppKit

/// Texts of the calendar, as the approved design writes them (`2026-12-21-cielo/prototipos/Cielo.dc.html`).
enum PlannerText {
    static let titleFont = NSFont.systemFont(ofSize: 15, weight: .semibold)
    static let subFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
    static let labelFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
    /// Titles of the week's narrow columns, and of a block too low for the full size.
    static let narrowFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    /// A box of under 22 pt (half an hour in a small window).
    static let lowFont = NSFont.systemFont(ofSize: 12, weight: .semibold), lowSubFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    static let lowLine: CGFloat = 15
    /// «Lo hice», the running block's pills and other small actions on a block.
    static let actionFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    /// The running block's countdown: large, or level with its title where there is no room for it.
    static let countdownFont = NSFont.monospacedDigitSystemFont(ofSize: 34, weight: .light)
    /// In a block with no height for the big one.
    static let middleCountdownFont = NSFont.monospacedDigitSystemFont(ofSize: 24, weight: .light)
    /// Line heights: title 15/20, sub 13/17, the week's titles 13/17.
    static let titleLine: CGFloat = 20, subLine: CGFloat = 17, narrowLine: CGFloat = 17
    /// A task's title in its row inside a block; the task in focus a little heavier.
    static let bandFont = NSFont.systemFont(ofSize: 14, weight: .regular), bandActiveFont = NSFont.systemFont(ofSize: 14, weight: .semibold)
    static let separator = " · "

    /// «15 min», «2 h», «1 h 40», «1 h 05».
    static func duration(_ minutes: Int) -> String {
        let value = max(0, minutes)
        if value < 60 { return "\(value) min" }
        return value % 60 == 0 ? "\(value / 60) h" : "\(value / 60) h " + String(format: "%02d", value % 60)
    }
    static func minutes(_ start: Date, _ end: Date) -> Int { max(0, Int((end.timeIntervalSince(start) / 60).rounded())) }
    static func clock(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minute = parts.minute ?? 0
        return "\(parts.hour ?? 0):" + (minute < 10 ? "0" : "") + "\(minute)"
    }
    /// «Mover a 17:00», «Mover a hoy 17:00» from another day, «Mover a mañana» (`whole`: «a mañana a las 10:00»).
    static func move(_ item: PlannerItem, now: Date, _ calendar: Calendar, whole: Bool = false) -> String? {
        guard let to = item.moveTo else { return nil }
        let today = calendar.isDate(to, inSameDayAs: now)
        if today, calendar.isDate(item.start, inSameDayAs: now) { return "Mover a " + clock(to, calendar) }
        return "Mover a " + (today ? "hoy" : "mañana") + (whole ? " a las " + clock(to, calendar) : today ? " " + clock(to, calendar) : "")
    }
    static func range(_ item: PlannerItem, _ calendar: Calendar) -> String { clock(item.start, calendar) + " – " + clock(item.end, calendar) }

    /// Plan against real of a block that has happened: «40 de 30 min», «10 de 60 min», «1 h 40 de 2 h».
    static func figure(_ item: PlannerItem, now: Date) -> String? {
        guard item.kind == .block || item.kind == .session else { return nil }
        if item.kind == .session { return duration(item.realMinutes) }
        let happened = item.session != nil || item.done || item.active || item.finished
        guard happened else { return nil }
        let plan = minutes(item.start, item.end), work = item.realMinutes
        let value = work < 60 && plan <= 60 ? "\(work) de \(plan) min" : duration(work) + " de " + duration(plan)
        return value
    }
    /// The second line of an item. `explicit` is false for the bare time range, which a short item hides.
    static func sub(_ item: PlannerItem, now: Date, calendar: Calendar) -> (text: String, explicit: Bool) {
        if let subtitle = item.subtitle { return (subtitle, true) }
        switch item.kind {
        case .block:
            if item.active, let figure = figure(item, now: now) { return ("En curso" + separator + figure, true) }
            if item.finished, let figure = figure(item, now: now) { return ("Terminado" + separator + figure, true) }
            if let figure = figure(item, now: now) { return (figure, true) }
            if let origin = item.project ?? item.source { return (origin + separator + duration(minutes(item.start, item.end)), true) }
        // The grey outline already tells a Google event: the line keeps just its hours.
        case .event: return (range(item, calendar), true)
        case .session: break
        }
        return (range(item, calendar), false)
    }
    /// «Pausa 10:30 – 10:45 · 15 min», one line per pause of a block (its help tag).
    static func pauses(_ item: PlannerItem, _ calendar: Calendar) -> String? {
        item.pauses.isEmpty ? nil : item.pauses.map {
            "Pausa " + clock($0.start, calendar) + " – " + clock($0.end, calendar) + separator + duration(Int(($0.duration / 60).rounded()))
        }.joined(separator: "\n")
    }
    /// «Llamada con Bazar · 25 min»: work with no planned block is told by its fill, not by a prefix.
    static func unplanned(_ item: PlannerItem) -> String { item.title + separator + duration(item.realMinutes) }
    /// One line with the whole label, as the help tag shows it.
    static func full(_ item: PlannerItem, now: Date, calendar: Calendar) -> String {
        item.kind == .session ? unplanned(item) : item.title + separator + sub(item, now: now, calendar: calendar).text
    }
    static func kindName(_ item: PlannerItem) -> String {
        let depth = item.depth == .deep ? "profundo" : "superficial"
        switch item.kind {
        case .block: return (item.active ? "Bloque en curso, " : item.done ? "Bloque hecho, " : "Bloque ") + depth
        case .session: return "Sesión sin planificar, " + depth
        case .event: return "Evento de Google"
        }
    }
    /// A finished block's state for VoiceOver: «Terminado» and, while ↻ is offered, «Se puede reanudar» (with or
    /// without task rows, whatever its second line says).
    static func finishedState(_ item: PlannerItem) -> [String] {
        guard item.kind == .block, item.finished, !item.active else { return [] }
        return ["Terminado"] + (item.resumable ? ["Se puede reanudar"] : [])
    }
    /// A finished block's freed hours for VoiceOver: «Libre desde las 12:00» (nil when nothing was freed).
    static func freedState(_ item: PlannerItem, _ calendar: Calendar) -> String? {
        item.freedFrom.map { "Libre desde las " + clock($0, calendar) }
    }
    /// The task a running block is on: its active part, or the task its title names (`titleTaskActive`). Nil with
    /// neither, or when the block is not running.
    static func activeTaskTitle(_ item: PlannerItem) -> String? {
        guard item.kind == .block, item.active else { return nil }
        if let part = item.parts.first(where: { $0.active && !$0.done }) { return part.title }
        return item.titleTaskActive ? item.title : nil
    }
    /// «Ahora: «Conectar pagos»», always, even when the task's title is the block's own (it is said twice then: once
    /// as the block, once as what is being done).
    static func activeTask(_ item: PlannerItem) -> String? { activeTaskTitle(item).map { "Ahora: «" + $0 + "»" } }
    /// «Ahora: tarea +N», the active task of a running block whose list does not fit: the title rules, so nil when there is
    /// no room left for a few letters of the task, and when the title itself is the task.
    static func activeLine(_ item: PlannerItem, width room: CGFloat, font: NSFont) -> String? {
        guard item.active, let task = item.parts.first(where: { $0.active && !$0.done })?.title else { return nil }
        let prefix = "Ahora: ", more = item.parts.count > 1 ? " +\(item.parts.count - 1)" : ""
        let left = room - width(prefix, font) - width(more, font)
        return left >= min(width(task, font), 40) ? prefix + ellipsized(task, width: left, font: font) + more : nil
    }
    /// Full VoiceOver label: kind, whole title, hours, a finished block's state (and its freed hours), a running block's
    /// active task and the same figure the block draws.
    static func accessibility(_ item: PlannerItem, now: Date, calendar: Calendar) -> String {
        let hours = clock(item.start, calendar) + " a " + clock(item.end, calendar)
        let origin = [item.source, item.project, item.account].compactMap { $0 }.joined(separator: separator)
        let head: [String?] = [kindName(item), "«" + item.title + "»", hours] + finishedState(item)
            + [freedState(item, calendar), activeTask(item)]
        let tail: [String?] = [item.subtitle ?? figure(item, now: now), pauses(item, calendar),
                               item.manual ? "apuntado a mano" : nil, item.clash ? "choca con otra cita" : nil, item.syncLabel, origin.isEmpty ? nil : origin]
        return (head + tail).compactMap { $0 }.joined(separator: ", ")
    }

    /// Asked for the same few titles and hours dozens of times on each layout: each is measured once.
    static func width(_ text: String, _ font: NSFont) -> CGFloat {
        let key = Measured(text: text, font: ObjectIdentifier(font))
        if let known = lock.withLock({ measured[key] }) { return known }
        let width = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        lock.withLock {
            if measured.count >= 2048 { measured.removeAll(keepingCapacity: true); fonts = [:] }
            measured[key] = width; fonts[key.font] = font
        }
        return width
    }
    private struct Measured: Hashable { var text: String, font: ObjectIdentifier }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var measured: [Measured: CGFloat] = [:]
    /// Kept while their widths are, so an identifier never names another font.
    nonisolated(unsafe) private static var fonts: [ObjectIdentifier: NSFont] = [:]
    /// One line with «…» when it does not fit (CSS `text-overflow: ellipsis`).
    static func compactTitle(_ title: String, width room: CGFloat, font: NSFont) -> String {
        let visible = ellipsized(title, width: room, font: font)
        guard visible.count < 3, visible != title else { return visible }
        let initials = title.split(whereSeparator: { $0.isWhitespace }).prefix(2).map { String($0.prefix(1)).uppercased() }.joined()
        return width(initials, font) <= room ? initials : String(initials.prefix(1))
    }

    static func ellipsized(_ text: String, width available: CGFloat, font: NSFont) -> String {
        if width(text, font) <= available { return text }
        let characters = Array(text)
        var low = 0, high = characters.count
        while low < high {
            let middle = (low + high + 1) / 2
            if width(String(characters[..<middle]) + "…", font) <= available { low = middle } else { high = middle - 1 }
        }
        return String(characters[..<low]) + "…"
    }
    /// The whole text in lines, the first of them narrower; nil where a word does not fit in its line.
    static func wrap(_ text: String, first: CGFloat, width available: CGFloat, font: NSFont) -> [String]? {
        var lines: [String] = [], current = ""
        for word in text.split(separator: " ").map(String.init) {
            let candidate = current.isEmpty ? word : current + " " + word
            if width(candidate, font) <= (lines.isEmpty ? first : available) { current = candidate; continue }
            guard !current.isEmpty, width(word, font) <= available else { return nil }
            lines.append(current); current = word
        }
        return lines + [current]
    }
    /// Word wrapping that never splits a word: a word wider than the line is cut with «…», and with `maxLines`
    /// the last visible line ends with «…» when text is left over. `breaksLongWords` keeps the card's notes whole
    /// (a link wider than the card breaks by characters, CSS `overflow-wrap: anywhere`).
    static func wrap(_ text: String, width available: CGFloat, font: NSFont, maxLines: Int = .max, breaksLongWords: Bool = false) -> [String] {
        var lines: [String] = [], current = ""
        for word in text.split(separator: " ").map(String.init) {
            let candidate = current.isEmpty ? word : current + " " + word
            if width(candidate, font) <= available { current = candidate; continue }
            if !current.isEmpty { lines.append(current); current = "" }
            if width(word, font) <= available { current = word; continue }
            guard breaksLongWords else {
                // Cut with «…»; where not even one letter fits, the «…» ends the text instead of filling lines with it.
                let cut = ellipsized(word, width: available, font: font)
                lines.append(cut); if cut == "…" { break } else { continue }
            }
            var rest = word
            while width(rest, font) > available, rest.count > 1 {
                var count = rest.count - 1
                while count > 1 && width(String(rest.prefix(count)), font) > available { count -= 1 }
                lines.append(String(rest.prefix(count))); rest = String(rest.dropFirst(count))
            }
            current = rest
        }
        if !current.isEmpty || lines.isEmpty { lines.append(current) }
        guard lines.count > max(1, maxLines) else { return lines }
        var shown = Array(lines.prefix(max(1, maxLines)))
        shown[shown.count - 1] = ending(shown[shown.count - 1], width: available, font: font)
        return shown
    }
    /// The last visible line with «…» after its last whole word that leaves room for it.
    static func ending(_ line: String, width available: CGFloat, font: NSFont) -> String {
        if line.hasSuffix("…") { return line }
        var words = line.split(separator: " ").map(String.init)
        while words.count > 1 && width(words.joined(separator: " ") + "…", font) > available { words.removeLast() }
        return ellipsized(words.joined(separator: " ") + "…", width: available, font: font)
    }
    /// Draws one line with its glyphs centred in a CSS line box of `height`.
    static func draw(_ text: String, x: CGFloat, top: CGFloat, height: CGFloat, font: NSFont, color: NSColor) {
        let natural = font.ascender - font.descender + font.leading
        (text as NSString).draw(at: NSPoint(x: x, y: top + (height - natural) / 2), withAttributes: [.font: font, .foregroundColor: color])
    }
}

/// Where each visible item sits, in grid coordinates (flipped: y grows with the time of day).
struct PlannerPlacement: Equatable {
    static func == (a: Self, b: Self) -> Bool {
        a.item == b.item && a.day == b.day && a.lane == b.lane && a.lanes == b.lanes && a.cascaded == b.cascaded && a.frame == b.frame
            && a.fills == b.fills && a.topHour == b.topHour && a.scale == b.scale && a.uncovered == b.uncovered
            && a.pauses.map(\.rect) == b.pauses.map(\.rect) && a.pauses.map(\.minutes) == b.pauses.map(\.minutes)
    }
    let item: PlannerItem, day: Int, lane: Int, lanes: Int
    /// Narrow column: later lanes are offset and drawn over the earlier ones instead of splitting the width.
    let cascaded: Bool
    /// The planned box (outline); for an unplanned session, its fill.
    let frame: NSRect
    /// What really happened (the session minus its pauses): fills drawn under the boxes.
    let fills: [NSRect]
    /// A block's pauses, each with its length: marked on the leading edge without gaps between rows.
    var pauses: [(rect: NSRect, minutes: Int)] = []
    /// Cascaded and covered by a later lane: width of the strip left uncovered, where its label goes.
    var uncovered: CGFloat? = nil
    /// The hour at the box's top and the points an hour takes: the colour of any point inside it.
    var topHour: Double = 0, scale: CGFloat = 60
    /// One of seven columns: its outline is thin and what is planned has its hour's colour behind.
    var week = false
    /// Less than 36 px: one row, the title cut with «…».
    var short: Bool { frame.height < 36 }
}

struct PlannerGeometry {
    static let snapMinutes = 15, minimumLaneWidth: CGFloat = 64
    /// 8:00–24:00 fills the viewport, as the prototype; under this hour height the day scrolls instead.
    static let minimumHourHeight: CGFloat = 44, shownHours: CGFloat = 16, dayStart = 8
    /// The day's own width at most: a wider window leaves it centred.
    static let dayWidth: CGFloat = 960
    /// The grid's padding above the first hour line and below the last one (half an hour label's height, and a hair).
    static let topPadding: CGFloat = 12, bottomPadding: CGFloat = 12
    /// The hour height that shows 8:00–24:00 in `viewport`, never under the minimum.
    static func hourHeight(viewport: CGFloat) -> CGFloat { max(minimumHourHeight, (viewport - topPadding - bottomPadding) / shownHours) }
    /// The day (and three) with something short in it: half an hour is a row to read and press, a quarter does not run into the next.
    /// The rest of the day is a scroll away. The week keeps its hours in view: there it is the shape that counts.
    /// `opening`: what is done counts too; later on it does not, for something ended early is short by accident.
    static func wantedHour(_ state: PlannerState, opening: Bool) -> CGFloat {
        guard airy, state.mode != .week else { return 0 }
        let days = Self.days(mode: state.mode, anchor: state.anchor, calendar: state.calendar)
        let shortest = state.items.filter { $0.kind != .session && (opening || $0.session == nil && !$0.active) && days.contains(state.calendar.startOfDay(for: $0.start)) }.map { $0.end.timeIntervalSince($0.start) / 3600 }.filter { $0 >= 0.25 }.min() ?? 1
        return shortest < 0.9 ? min(tallestHour, 56 / shortest) : 0
    }
    static let tallestHour: CGFloat = 108
    /// Off only in the checks that measure the usual scale.
    nonisolated(unsafe) static var airy = true
    let hourHeight: CGFloat
    /// The hours' room at the left of the columns, the margin at their right and the air between days.
    let gutter: CGFloat, trailing: CGFloat, gap: CGFloat
    /// The whole day, 0:00 to 24:00 (Calendario24h); the grid scrolls vertically.
    static let firstHour = 0, lastHour = 24
    static let minimumHeight: CGFloat = 18
    let days: [Date], calendar: Calendar, width: CGFloat
    let firstHour: Int, lastHour: Int
    /// The state's now: the quarter mark nearest to it stands for this very minute (`atNow`).
    let now: Date
    /// Each day's end (the next midnight), and whether its wall clock runs evenly from 0:00 for 24 hours (no time
    /// change inside): such a day reads hours off the elapsed seconds instead of asking the calendar every time.
    private let ends: [Date], even: [Bool]
    var height: CGFloat { Self.topPadding + CGFloat(lastHour - firstHour) * hourHeight + Self.bottomPadding }
    /// A day's stride: its boxes' width and the gap to the next day.
    var columnWidth: CGFloat { max(1, (width - gutter - trailing + gap) / CGFloat(days.count)) }
    /// Where the last day ends.
    var right: CGFloat { columnX(days.count) - gap }
    /// Where the hours end (their labels are right-aligned there).
    var labelRight: CGFloat { gutter - (days.count == 7 ? 6 : 20) }

    static func margins(_ mode: PlannerMode, width: CGFloat) -> (gutter: CGFloat, trailing: CGFloat, gap: CGFloat) {
        let roomy = width >= 760
        switch mode {
        case .day:
            let lead: CGFloat = roomy ? 28 : 0, tail: CGFloat = roomy ? 44 : 0, inner = min(dayWidth, max(0, width - lead - tail))
            let left = lead + (max(0, width - lead - tail) - inner) / 2
            return (left + 68, width - left - inner + (roomy ? 32 : 12), 0)
        case .threeDays: return (roomy ? 84 : 60, roomy ? 32 : 12, roomy ? 12 : 6)
        // In a small window the words need what the margins would take.
        case .week: return width >= 1080 ? (48, 48, 12) : (roomy ? 48 : 52, roomy ? 14 : 8, roomy ? 6 : 4)
        }
    }
    init(state: PlannerState, width: CGFloat, hourHeight: CGFloat = 60) {
        calendar = state.calendar; self.width = width; now = state.now; self.hourHeight = hourHeight
        (gutter, trailing, gap) = Self.margins(state.mode, width: width)
        let days = Self.days(mode: state.mode, anchor: state.anchor, calendar: state.calendar)
        self.days = days
        firstHour = Self.firstHour; lastHour = Self.lastHour
        let calendar = state.calendar
        ends = days.map { calendar.date(byAdding: .day, value: 1, to: $0)! }
        even = zip(days, ends).map { start, end in
            end.timeIntervalSince(start) == 86400 && calendar.component(.hour, from: start) == 0
                && calendar.timeZone.secondsFromGMT(for: start) == calendar.timeZone.secondsFromGMT(for: end.addingTimeInterval(-1))
        }
    }
    /// Where a day opens. `fits` (8:00–24:00 is all in view): 8:00, or earlier when it is earlier now or a block starts
    /// before. In a lower window: with today visible, the whole hour 4 h before now (12:40 → 8:00; before 4:00, 0:00);
    /// otherwise the first visible block's hour, or 8:00.
    /// `tall`: the hours are taller than the window needs. The day opens where it begins, if that is not long ago.
    static func openingHour(_ state: PlannerState, fits: Bool = false, tall: Bool = false) -> Double {
        let days = Self.days(mode: state.mode, anchor: state.anchor, calendar: state.calendar)
        if days.contains(state.calendar.startOfDay(for: state.now)) {
            let hour = state.calendar.component(.hour, from: state.now)
            // From the hour before the first thing in sight, if that is not long ago: what is over it is empty.
            if tall || !fits, let first = state.items.filter({ $0.kind != .session && days.contains(state.calendar.startOfDay(for: $0.start)) }).map({ state.calendar.component(.hour, from: $0.start) }).min() {
                return Double(max(0, tall ? (first <= hour ? max(first, hour - 3) : hour) : min(hour, max(first - 1, hour - 4))))
            }
            return Double(fits ? min(dayStart, hour) : max(0, hour - 4))
        }
        let starts = state.items.filter { item in
            item.kind != .session && days.contains(state.calendar.startOfDay(for: item.start))
        }.map { state.calendar.component(.hour, from: $0.start) }
        return Double(fits ? min(dayStart, starts.min() ?? dayStart) : starts.min() ?? dayStart)
    }
    static func firstDay(mode: PlannerMode, anchor: Date, calendar: Calendar) -> Date {
        mode == .week ? (calendar.dateInterval(of: .weekOfYear, for: anchor)?.start ?? calendar.startOfDay(for: anchor)) : calendar.startOfDay(for: anchor)
    }
    static func days(mode: PlannerMode, anchor: Date, calendar: Calendar) -> [Date] {
        let first = firstDay(mode: mode, anchor: anchor, calendar: calendar)
        return (0..<mode.days).map { calendar.date(byAdding: .day, value: $0, to: first)! }
    }
    func columnX(_ day: Int) -> CGFloat { gutter + CGFloat(day) * columnWidth }
    /// y of an hour line (`firstHour` sits `topPadding` below the top).
    func y(hour: Double) -> CGFloat { Self.topPadding + CGFloat(hour - Double(firstHour)) * hourHeight }
    /// Lines are wall-clock hours, so y follows the local clock (DST days have 23 or 25 elapsed hours);
    /// outside the day it continues by elapsed time.
    func y(_ date: Date, day: Int) -> CGFloat {
        let start = days[day], end = dayEnd(day), hours: Double
        if date <= start { hours = date.timeIntervalSince(start) / 3600 }
        else if date >= end { hours = 24 + date.timeIntervalSince(end) / 3600 }
        else if even[day], case let elapsed = date.timeIntervalSince(start), elapsed == elapsed.rounded(.down) {
            // Whole seconds on an even day: the same components the calendar gives, without asking it.
            let seconds = Int(elapsed)
            hours = Double(seconds / 3600) + Double(seconds % 3600 / 60) / 60 + Double(seconds % 60) / 3600
        } else {
            let c = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
            hours = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60 + (Double(c.second ?? 0) + Double(c.nanosecond ?? 0) / 1e9) / 3600
        }
        return y(hour: hours)
    }
    /// Inverse of `y`: the local wall-clock time `minutes` after midnight (a skipped time gives the next valid one).
    func date(day: Int, minutes: Int) -> Date {
        if minutes >= 24 * 60 { return dayEnd(day) }
        let value = max(0, minutes)
        return calendar.date(bySettingHour: value / 60, minute: value % 60, second: 0, of: days[day], matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)
            ?? days[day].addingTimeInterval(TimeInterval(value * 60))
    }
    /// The days on screen are midnights in order: the last one that has begun, if `date` is still in it.
    func dayIndex(_ date: Date) -> Int? { days.lastIndex { $0 <= date }.flatMap { ($0 + 1 < days.count ? days[$0 + 1] : dayEnd($0)) > date ? $0 : nil } }
    /// Day column and snapped time under a point, nil over the hour gutter.
    func time(at point: NSPoint) -> (day: Int, date: Date)? {
        guard point.x >= gutter, !days.isEmpty else { return nil }
        let day = min(days.count - 1, max(0, Int((point.x - gutter) / columnWidth)))
        return (day, snap(day: day, y: point.y))
    }
    /// Where a task dropped at `point` lands: the nearer of the two targets around it, the now line (this minute,
    /// seconds dropped) on today's column and the nearest quarter mark `time(at:)` gives; a tie keeps the quarter. With
    /// the line at 14:13, a drop at 14:12 or 14:13 starts now, at 14:14 (as near to both) or 14:15 it takes 14:15.
    /// The preview and the drop both use it.
    func dropTime(at point: NSPoint) -> (day: Int, date: Date)? {
        guard let slot = time(at: point) else { return nil }
        guard let today = dayIndex(now), today == slot.day else { return slot }
        let line = y(now, day: today)
        guard line >= y(hour: Double(firstHour)), line <= y(hour: Double(lastHour)) else { return slot }
        let toLine = abs(point.y - line), toQuarter = abs(point.y - y(slot.date, day: today))
        // Within a hundredth of a point the two are as near: the quarter wins.
        guard toLine < toQuarter - Self.dropTie else { return slot }
        let minute = calendar.dateInterval(of: .minute, for: now)?.start ?? now
        return (today, minute)
    }
    static let dropTie: CGFloat = 0.01
    /// The minute under `y` in `day`, unsnapped: what a double click points at.
    func instant(day: Int, y: CGFloat) -> Date {
        let hours = Double(min(max(Self.topPadding, y), height - Self.bottomPadding) - Self.topPadding) / Double(hourHeight) + Double(firstHour)
        return date(day: day, minutes: Int((hours * 60).rounded(.down)))
    }
    func snap(day: Int, y: CGFloat, rule: FloatingPointRoundingRule = .toNearestOrAwayFromZero) -> Date {
        let step = Double(Self.snapMinutes)
        let hours = Double(min(max(Self.topPadding, y), height - Self.bottomPadding) - Self.topPadding) / Double(hourHeight) + Double(firstHour)
        return date(day: day, minutes: Int((hours * 60 / step).rounded(rule) * step))
    }
    func dayEnd(_ day: Int) -> Date { ends[day] }
    /// A start on the quarter mark nearest to now (20:15 at 20:10) becomes this minute (20:10), so a block can start
    /// right now instead of a few minutes later or earlier; any other time is kept.
    /// `floor`: `date` was snapped down (a double click), so the quarter that holds now is the one that starts now.
    func atNow(_ date: Date, floor: Bool = false) -> Date {
        let minute = calendar.date(bySetting: .second, value: 0, of: now).map { $0 > now ? $0.addingTimeInterval(-60) : $0 } ?? now
        let step = Double(Self.snapMinutes * 60), offset = now.timeIntervalSince(date)
        return (floor ? offset >= 0 && offset < step : abs(offset) < step / 2) ? minute : date
    }

    /// Side-by-side columns for boxes that overlap (also through their minimum height).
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
    /// The hour at `y` in `day` (its colour), whatever day it is.
    func hour(y: CGFloat) -> Double { Double((y - Self.topPadding) / hourHeight) + Double(firstHour) }
    /// The air between two boxes one after the other, half over and half under each.
    var air: CGFloat { days.count == 7 ? 3 : 6 }
    /// Box of `start…end` in a column, with its air.
    func box(_ start: Date, _ end: Date, day: Int, x: CGFloat, width: CGFloat, minimum: CGFloat) -> NSRect {
        let top = y(max(start, days[day]), day: day), bottom = y(min(end, dayEnd(day)), day: day)
        return NSRect(x: x, y: top + air / 2, width: width, height: max(bottom - top - air, minimum))
    }
    /// Real fill of `start…end`, inset as a box; at least 3 px.
    func fill(_ start: Date, _ end: Date, day: Int, x: CGFloat, width: CGFloat) -> NSRect? {
        let from = max(start, days[day]), to = min(end, dayEnd(day))
        guard to > from else { return nil }
        let top = y(from, day: day), bottom = y(to, day: day)
        return NSRect(x: x, y: top + air / 2, width: width, height: max(bottom - top - air, 3))
    }
    /// Where the boxes of `day` go across its column: all of it but the gap to the next day. A draft takes the same span.
    func itemSpan(_ day: Int) -> (x: CGFloat, width: CGFloat) { (columnX(day), max(1, columnWidth - gap)) }
    /// The worked stretches between `start` and `end` without `gaps`, each cut clean: the one after a pause starts at
    /// least 3 px under the one before.
    func stretches(_ session: DateInterval, without gaps: [DateInterval], day: Int, x: CGFloat, width: CGFloat) -> [NSRect] {
        var result: [NSRect] = [], cursor = session.start
        func add(_ from: Date, _ to: Date) {
            guard var rect = fill(from, to, day: day, x: x, width: width) else { return }
            if let last = result.last, rect.minY < last.maxY + 3 {
                let bottom = max(rect.maxY, last.maxY + 6); rect = NSRect(x: x, y: last.maxY + 3, width: width, height: bottom - last.maxY - 3)
            }
            result.append(rect)
        }
        for gap in gaps.sorted(by: { $0.start < $1.start }) where gap.end > cursor && gap.start < session.end {
            if gap.start > cursor { add(cursor, gap.start) }
            cursor = max(cursor, gap.end)
        }
        if session.end > cursor { add(cursor, session.end) }
        return result
    }
    func placements(_ items: [PlannerItem]) -> [PlannerPlacement] {
        var byDay: [Int: [(PlannerItem, Date, Date)]] = [:]
        for item in items {
            guard let day = dayIndex(item.start) else { continue }
            // Lanes follow the drawn box, minimum height included; a block finished early takes a lane only up to its
            // session's end (`occupiedEnd`), so a new block in its freed hours keeps the whole width instead of a column
            // beside it (it is drawn over the finished block's empty outline).
            // The lead-in to a pause draws at its measured height. Reserving extra minutes
            // here put the pause next to the short stretch instead of underneath it.
            let minimum = item.kind == .session && item.pauseOwner != nil ? 0 : Self.minimumHeight + 2
            let end = min(dayEnd(day), max(item.occupiedEnd, item.start.addingTimeInterval(TimeInterval(minimum / hourHeight * 3600))))
            byDay[day, default: []].append((item, max(days[day], item.start), end))
        }
        var result: [PlannerPlacement] = []
        for (day, entries) in byDay.sorted(by: { $0.key < $1.key }) {
            // Unplanned sessions take a lane like boxes: an event at the same hour sits beside them, never on their text.
            let lanes = Self.lanes(entries.map { ($0.0.id, $0.1, $0.2) })
            let (left, inner) = itemSpan(day)
            for (item, _, _) in entries {
                let (lane, count) = lanes[item.id] ?? (0, 1)
                let laneWidth = inner / CGFloat(count), cascaded = count > 1 && laneWidth < Self.minimumLaneWidth
                let x = left + CGFloat(lane) * laneWidth
                let width = cascaded ? max(1, inner - CGFloat(lane) * laneWidth) : max(1, laneWidth - (count > 1 && lane < count - 1 ? 4 : 0))
                let frame: NSRect
                var fills: [NSRect] = [], pauses: [(rect: NSRect, minutes: Int)] = []
                switch item.kind {
                case .session:
                    frame = fill(item.start, item.end, day: day, x: x, width: width) ?? .zero
                    if item.pauseOwner != nil { fills = [frame] }
                case .block:
                    frame = box(item.start, item.end, day: day, x: x, width: width, minimum: Self.minimumHeight)
                    if let session = item.session {
                        // Real work is the session minus its pauses, each left as a clean cut.
                        fills = stretches(session, without: item.pauses, day: day, x: x, width: width)
                        // Drawn inside the block's outline only (a long pause never reaches the next block); its
                        // minutes stay whole.
                        pauses = item.pauses.compactMap { pause in
                            let start = max(pause.start, days[day]), end = min(pause.end, dayEnd(day))
                            guard end > start else { return nil }
                            let top = y(start, day: day)
                            let rect = NSRect(x: x, y: top, width: width, height: max(3, y(end, day: day) - top)).intersection(frame)
                            return rect.height >= 1 ? (rect, Int((pause.duration / 60).rounded())) : nil
                        }
                    }
                case .event:
                    frame = box(item.start, item.end, day: day, x: x, width: width, minimum: Self.minimumHeight)
                }
                result.append(PlannerPlacement(item: item, day: day, lane: lane, lanes: count, cascaded: cascaded, frame: frame, fills: fills,
                    pauses: pauses, topHour: hour(y: frame.minY - air / 2), scale: hourHeight, week: days.count == 7))
            }
        }
        // A block finished early whose freed hours now hold another item (a new block made there): its outline stops
        // where that item starts, never at or before its session's end, so the two boxes never cross.
        for index in result.indices {
            let own = result[index]
            guard let freed = own.item.freedFrom else { continue }
            let next = result.filter { other in
                other.day == own.day && other.item.id != own.item.id && other.item.kind != .session
                    && other.item.start >= freed && other.item.start < own.item.end
                    && other.frame.minX < own.frame.maxX && other.frame.maxX > own.frame.minX
            }.map(\.item.start).min()
            guard let next else { continue }
            let frame = box(own.item.start, next, day: own.day, x: own.frame.minX, width: own.frame.width, minimum: Self.minimumHeight)
            result[index] = PlannerPlacement(item: own.item, day: own.day, lane: own.lane, lanes: own.lanes, cascaded: own.cascaded,
                frame: frame, fills: own.fills, pauses: own.pauses.map { ($0.rect.intersection(frame), $0.minutes) },
                topHour: own.topHour, scale: own.scale, week: own.week)
        }
        for index in result.indices where result[index].cascaded {
            let own = result[index]
            let over = result.filter { $0.day == own.day && $0.lane > own.lane && $0.frame.minY < own.frame.maxY && $0.frame.maxY > own.frame.minY }
            if let left = over.map(\.frame.minX).min() { result[index].uncovered = left - own.frame.minX }
        }
        // Sessions first (under everything); higher lanes last: they are drawn on top and win hit tests.
        func order(_ p: PlannerPlacement) -> (Int, Int, Int, CGFloat) { (p.item.kind == .session ? 0 : 1, p.lane, p.day, p.frame.minY) }
        return result.sorted { order($0) < order($1) }
    }
}

/// A block's tasks as rows of one compact height, stacked from the top of the block's list area in task order (no
/// fillers: a row's height never tells its minutes, its bar does), «+N tareas» for those that do not fit (the active
/// task always keeps a row, `shown`), and the draft of a new task as one more row at the end of the list. While a task is typed the rows tighten (`compact`)
/// before any of them gives way to «+N».
struct PlannerBands {
    /// A row: its 17 pt check and its title. `minimum` is kept for callers that ask whether a box has room for one row.
    /// `compactRow`/`compactGap`: tighter rows, before any task gives way to «+N».
    static let row: CGFloat = 25, minimum: CGFloat = row, gap: CGFloat = 0, moreLine: CGFloat = 17
    static let compactRow: CGFloat = 17, compactGap: CGFloat = 0
    var bands: [(part: PlannerBlockPart, rect: NSRect)] = []
    var more = 0
    var moreRect: NSRect?
    /// The draft's row, when a task is being typed into the block.
    var draftRect: NSRect?
    /// The rows' height (`row`, or `compactRow` while a draft needs the room).
    var rowHeight = PlannerBands.row

    /// Height of `count` rows of `height` with `gap` between them.
    static func height(_ count: Int, row height: CGFloat = row, gap: CGFloat = gap) -> CGFloat {
        count <= 0 ? 0 : CGFloat(count) * height + CGFloat(count - 1) * gap
    }
    /// The `count` parts a block that cannot show them all keeps, in list order: the first ones, and the active task
    /// (`PlannerBlockPart.active`) in the last place when it would be left out, so switching to a later task shows it.
    /// The stored list is never reordered.
    static func shown(_ parts: [PlannerBlockPart], count: Int) -> [PlannerBlockPart] {
        guard count > 0 else { return [] }
        guard count < parts.count, let active = parts.firstIndex(where: \.active), active >= count else { return Array(parts.prefix(count)) }
        return Array(parts.prefix(count - 1)) + [parts[active]]
    }
    static func layout(_ parts: [PlannerBlockPart], in area: NSRect, blockMinutes: Int = 0, draft: Bool = false, compact: Bool = false) -> PlannerBands {
        var result = PlannerBands()
        let row = compact ? compactRow : row, gap = compact ? compactGap : gap
        result.rowHeight = row
        guard area.width > 0, area.height >= row else { result.more = parts.count; return result }
        let step = row + gap, fits = Int((area.height + gap) / step)
        func rect(_ index: Int, top: CGFloat = area.minY) -> NSRect { NSRect(x: area.minX, y: top + CGFloat(index) * step, width: area.width, height: row) }
        let slots = parts.count + (draft ? 1 : 0)
        if slots <= fits {
            result.bands = parts.enumerated().map { ($1, rect($0)) }
            if draft { result.draftRect = rect(parts.count) }
            return result
        }
        // Not all fit: the «+N» line takes one place under the rows that stay, and the draft keeps its row. Without a
        // draft, when the line would cost a row, the last row that fits carries «+N» at its right instead.
        let withMore = Int((area.height - moreLine) / step), shown = max(0, withMore - (draft ? 1 : 0))
        if !draft, fits > withMore, fits >= 2 {
            result.bands = Self.shown(parts, count: fits).enumerated().map { ($1, rect($0)) }
            result.more = parts.count - result.bands.count
            return result
        }
        if shown >= 1 || (draft && withMore >= 1) {
            result.bands = Self.shown(parts, count: shown).enumerated().map { ($1, rect($0)) }
            result.more = parts.count - result.bands.count
            let top = area.minY + CGFloat(result.bands.count) * step
            result.moreRect = NSRect(x: area.minX, y: top, width: area.width, height: moreLine)
            if draft { result.draftRect = NSRect(x: area.minX, y: top + moreLine + gap, width: area.width, height: row) }
            return result
        }
        // No room for the line: the draft alone, or the first row carrying «+N» at its right (`moreRect` nil).
        if draft { result.draftRect = rect(0); result.more = parts.count; return result }
        if let first = Self.shown(parts, count: 1).first { result.bands = [(first, rect(0))] }
        result.more = parts.count - result.bands.count
        return result
    }
    /// The help tag of a row: «✓ Práctica 4 de Danza».
    static func help(_ part: PlannerBlockPart) -> String { (part.done ? "✓ " : "") + part.title }
}
