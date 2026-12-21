import AppKit

/// Texts of the calendar, as the approved design writes them (Calendar.dc.html).
enum PlannerText {
    static let titleFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    /// A done block, a routine.
    static let quietTitleFont = NSFont.systemFont(ofSize: 12, weight: .medium)
    static let subFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    static let labelFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    /// The red focus line and pill: the sub line's size, a little heavier so the warning reads.
    static let focusFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    /// CSS line heights: title 12 × 1.25, sub 11 × 1.3.
    static let titleLine: CGFloat = 15, subLine: CGFloat = 14.3
    /// A task's title in its band inside a block; the task in focus a little heavier.
    static let bandFont = NSFont.systemFont(ofSize: 11, weight: .regular), bandActiveFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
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
        return "\(parts.hour ?? 0):" + String(format: "%02d", parts.minute ?? 0)
    }
    static func range(_ item: PlannerItem, _ calendar: Calendar) -> String { clock(item.start, calendar) + " – " + clock(item.end, calendar) }

    /// Plan against real of a block that has happened: «40 de 30 min», «10 de 60 min», «1 h 40 de 2 h». The iPhone is
    /// not on the card: its own lane on the strip shows it at its hours.
    static func figure(_ item: PlannerItem, now: Date) -> String? {
        guard item.kind == .block || item.kind == .session else { return nil }
        if item.kind == .session { return duration(item.realMinutes) }
        let happened = item.session != nil || item.done || item.active || item.finished
        guard happened else { return nil }
        let plan = minutes(item.start, item.end), work = item.realMinutes
        let value = work < 60 && plan <= 60 ? "\(work) de \(plan) min" : duration(work) + " de " + duration(plan)
        return value
    }
    /// A distraction use's length: «31 s», «1 min 32 s», «1 min», «1 h 05».
    static func seconds(_ value: Int) -> String {
        if value < 60 { return "\(max(0, value)) s" }
        if value < 3600 { return "\(value / 60) min" + (value % 60 > 0 ? " \(value % 60) s" : "") }
        return duration(value / 60)
    }
    /// The focus uses of a deep item without task rows (those tell it per row): what its card draws in red.
    static func focusUses(_ item: PlannerItem) -> [PlannerUse] {
        item.depth == .deep && item.parts.isEmpty ? item.distractionUses : []
    }
    /// «3 min 37 s»: the listed uses together.
    static func focusTime(_ item: PlannerItem) -> String { seconds(focusUses(item).reduce(0) { $0 + $1.seconds }) }
    /// «3 distracciones en foco · 3 min 37 s ›» (the chevron: a click opens the block's uses); nil without any.
    static func focus(_ item: PlannerItem) -> String? {
        let uses = focusUses(item)
        guard !uses.isEmpty else { return nil }
        return "\(uses.count) " + (uses.count == 1 ? "distracción" : "distracciones") + " en foco" + separator + focusTime(item) + " ›"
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
        case .routine: if let streak = item.streak { return ("racha \(streak)", true) }
        case .session: break
        }
        return (range(item, calendar), false)
    }
    /// «TikTok 12 min · Xcode 30 min · Safari 8 min»: the distraction first, then the longest apps, up to three.
    static func apps(_ item: PlannerItem, limit: Int = 3) -> [(text: String, distraction: Bool)] {
        let shown = (item.apps.filter(\.distraction) + item.apps.filter { !$0.distraction }).filter { $0.minutes > 0 }.prefix(limit)
        return shown.map { ($0.name + " " + duration($0.minutes), $0.distraction) }
    }
    /// The help tag's breakdown: «Distracción: 25 de 60 min en TikTok/Instagram» and every app with its device.
    /// «Pausa 10:30 – 10:45 · 15 min», one line per pause of a block (its help tag).
    static func pauses(_ item: PlannerItem, _ calendar: Calendar) -> String? {
        item.pauses.isEmpty ? nil : item.pauses.map {
            "Pausa " + clock($0.start, calendar) + " – " + clock($0.end, calendar) + separator + duration(Int(($0.duration / 60).rounded()))
        }.joined(separator: "\n")
    }
    static func breakdown(_ item: PlannerItem) -> String? {
        let lines = item.apps.filter { $0.minutes > 0 }.map {
            $0.name + separator + duration($0.minutes) + ($0.iPhone ? separator + "iPhone" : "") + ($0.distraction ? separator + "distracción" : "")
        }
        let head = item.distractionSummary.map { "Distracción: " + $0 }
        return lines.isEmpty && head == nil ? nil : ([head].compactMap { $0 } + lines).joined(separator: "\n")
    }
    /// «Llamada con Budgy · 25 min»: work with no planned block is told by its fill, not by a prefix.
    static func unplanned(_ item: PlannerItem) -> String { item.title + separator + duration(item.realMinutes) }
    /// Second line of a tall unplanned session: «13:05 – 13:50 · 45 min».
    static func unplannedSub(_ item: PlannerItem, _ calendar: Calendar) -> String {
        range(item, calendar) + separator + duration(item.realMinutes)
    }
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
        case .routine: return item.done ? "Rutina hecha" : "Rutina pendiente"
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
    /// The one line of a short running box (15–30 min) whose task list does not fit: the active task is named, the
    /// rest counted. «Título · Ahora: tarea +N» while the block's title keeps 36 px (or all it needs); otherwise
    /// «Ahora: tarea +N», and «tarea +N» in a very narrow box. When the title itself is the active task, the title is
    /// not repeated: «Ahora: título +N». Nil when the block has no active task.
    static func compactActive(_ item: PlannerItem, width: CGFloat, titleFont: NSFont = titleFont) -> PlannerCompactLine? {
        guard let task = activeTaskTitle(item) else { return nil }
        let ownTitle = !item.parts.contains { $0.active && !$0.done }
        let hidden = ownTitle ? item.parts.count : item.parts.count - 1
        let prefix = "Ahora: ", more = hidden > 0 ? "+\(hidden)" : nil
        let gap = PlannerCompactLine.gap
        let prefixWidth = self.width(prefix, subFont), moreWidth = more.map { gap + self.width($0, subFont) } ?? 0
        let taskWidth = self.width(task, bandActiveFont), taskMinimum = min(taskWidth, 40)
        if !ownTitle {
            let titleWidth = self.width(item.title, titleFont), titleMinimum = min(titleWidth, 36)
            if titleMinimum + gap + prefixWidth + taskMinimum + moreWidth <= width {
                let titleRoom = max(titleMinimum, min(titleWidth, width - gap - prefixWidth - taskWidth - moreWidth))
                let taskRoom = width - titleRoom - gap - prefixWidth - moreWidth
                return PlannerCompactLine(title: compactTitle(item.title, width: titleRoom, font: titleFont), titleRoom: titleRoom,
                                          prefix: prefix, task: ellipsized(task, width: taskRoom, font: bandActiveFont), more: more)
            }
        }
        if prefixWidth + taskMinimum + moreWidth <= width {
            return PlannerCompactLine(prefix: prefix, task: ellipsized(task, width: width - prefixWidth - moreWidth, font: bandActiveFont), more: more)
        }
        let room = width - moreWidth
        return room >= min(taskWidth, 24) ? PlannerCompactLine(task: ellipsized(task, width: room, font: bandActiveFont), more: more)
            : PlannerCompactLine(task: compactTitle(task, width: width, font: bandActiveFont))
    }
    /// Full VoiceOver label: kind, whole title, hours, a finished block's state (and its freed hours), a running block's
    /// active task and the same figure the block draws.
    static func accessibility(_ item: PlannerItem, now: Date, calendar: Calendar) -> String {
        let hours = clock(item.start, calendar) + " a " + clock(item.end, calendar)
        let origin = [item.source, item.project, item.account].compactMap { $0 }.joined(separator: separator)
        let head: [String?] = [kindName(item), "«" + item.title + "»", hours] + finishedState(item)
            + [freedState(item, calendar), activeTask(item)]
        let tail: [String?] = [item.subtitle ?? figure(item, now: now), pauses(item, calendar),
                               item.distractionSummary.map { "distracción " + $0 }, item.syncLabel, origin.isEmpty ? nil : origin]
        return (head + tail).compactMap { $0 }.joined(separator: ", ")
    }

    static func width(_ text: String, _ font: NSFont) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) }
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
            && a.fills == b.fills && a.distractions == b.distractions && a.uncovered == b.uncovered
            && a.pauses.map(\.rect) == b.pauses.map(\.rect) && a.pauses.map(\.minutes) == b.pauses.map(\.minutes)
    }
    let item: PlannerItem, day: Int, lane: Int, lanes: Int
    /// Narrow column: later lanes are offset and drawn over the earlier ones instead of splitting the width.
    let cascaded: Bool
    /// The planned box (outline); for an unplanned session, its fill.
    let frame: NSRect
    /// What really happened (session minus iPhone, a done routine): fills drawn under the boxes.
    let fills: [NSRect]
    /// Distraction in a deep block: highlighted over the fills.
    var distractions: [NSRect] = []
    /// A block's pauses, each with its length: left unfilled, named «Pausa · N min» when there is room.
    var pauses: [(rect: NSRect, minutes: Int)] = []
    /// Cascaded and covered by a later lane: width of the strip left uncovered, where its label goes.
    var uncovered: CGFloat? = nil
    /// Less than 36 px: one row, the title cut with «…».
    var short: Bool { frame.height < 36 }
    /// Everything this placement paints in the grid and its overlay: box, fills, distraction and the hover shadow.
    var reach: NSRect { (fills + distractions).reduce(frame) { $0.union($1) }.insetBy(dx: -12, dy: -12) }
}

struct PlannerGeometry {
    static let hourHeight: CGFloat = 60, gutter: CGFloat = 48, snapMinutes = 15, minimumLaneWidth: CGFloat = 64
    /// The grid's padding above the first hour line and below the last one.
    static let topPadding: CGFloat = 12, bottomPadding: CGFloat = 14
    /// The whole day, 0:00 to 24:00 (Calendario24h); the grid scrolls vertically.
    static let firstHour = 0, lastHour = 24
    /// Minimum box heights: routines keep room for their check.
    static let minimumHeight: CGFloat = 18, routineMinimumHeight: CGFloat = 26
    let days: [Date], calendar: Calendar, width: CGFloat
    let firstHour: Int, lastHour: Int
    /// The state's now: the quarter mark nearest to it stands for this very minute (`atNow`).
    let now: Date
    /// Each day's end (the next midnight), and whether its wall clock runs evenly from 0:00 for 24 hours (no time
    /// change inside): such a day reads hours off the elapsed seconds instead of asking the calendar every time.
    private let ends: [Date], even: [Bool]
    var height: CGFloat { Self.topPadding + CGFloat(lastHour - firstHour) * Self.hourHeight + Self.bottomPadding }
    var columnWidth: CGFloat { max(1, (width - Self.gutter) / CGFloat(days.count)) }
    /// The activity strip's lane: full in a wide column (the day view), slimmer in 3 days, none in the week's narrow
    /// columns. It is reserved in today's and past columns whether or not anything was used yet, so the blocks never
    /// shift when the first stretch of use arrives; a coming day has nothing to show and keeps its whole width.
    let showsActivity: Bool
    /// Per visible day: whether its column reserves the strip (today or earlier).
    let stripDays: [Bool]
    static let activityWidth: CGFloat = 112, slimActivityWidth: CGFloat = 72, activityGap: CGFloat = 8
    var activityWidth: CGFloat {
        guard showsActivity else { return 0 }
        return columnWidth >= 400 ? Self.activityWidth : columnWidth >= 240 ? Self.slimActivityWidth : 0
    }
    /// The strip's width in `day`'s column (0 on a coming day).
    func activityWidth(_ day: Int) -> CGFloat { stripDays.indices.contains(day) && stripDays[day] ? activityWidth : 0 }
    /// The strip's place in `day`: from the column's left padding, as wide as `activityWidth`.
    func activityX(_ day: Int) -> CGFloat { columnX(day) + 1 + 4 }
    /// The strip's two lanes share its width: the Mac's first, then `laneGap` and the iPhone's `phoneLaneWidth`
    /// (84 + 4 + 24 in the day view, 44 + 4 + 24 in 3 days), so the blocks keep their place.
    static let phoneLaneWidth: CGFloat = 24, laneGap: CGFloat = 4
    var macLaneWidth: CGFloat { max(0, activityWidth - Self.laneGap - Self.phoneLaneWidth) }
    /// x of a lane in `day`.
    func laneX(_ day: Int, iPhone: Bool) -> CGFloat { activityX(day) + (iPhone ? macLaneWidth + Self.laneGap : 0) }

    init(state: PlannerState, width: CGFloat) {
        calendar = state.calendar; self.width = width; now = state.now
        showsActivity = state.mode != .week && state.showsUsageStrip
        let days = Self.days(mode: state.mode, anchor: state.anchor, calendar: state.calendar)
        self.days = days
        let today = state.calendar.startOfDay(for: state.now)
        stripDays = days.map { $0 <= today }
        firstHour = Self.firstHour; lastHour = Self.lastHour
        let calendar = state.calendar
        ends = days.map { calendar.date(byAdding: .day, value: 1, to: $0)! }
        even = zip(days, ends).map { start, end in
            end.timeIntervalSince(start) == 86400 && calendar.component(.hour, from: start) == 0
                && calendar.timeZone.secondsFromGMT(for: start) == calendar.timeZone.secondsFromGMT(for: end.addingTimeInterval(-1))
        }
    }
    /// Where a day opens (Calendario24h): with today visible, the whole hour 4 h before now (12:40 → 8:00; before
    /// 4:00, 0:00); otherwise the first visible block's hour, or 8:00.
    static func openingHour(_ state: PlannerState) -> Double {
        let days = Self.days(mode: state.mode, anchor: state.anchor, calendar: state.calendar)
        if days.contains(state.calendar.startOfDay(for: state.now)) {
            return Double(max(0, state.calendar.component(.hour, from: state.now) - 4))
        }
        let starts = visible(state.items, mode: state.mode).filter { item in
            item.kind != .session && days.contains(state.calendar.startOfDay(for: item.start))
        }.map { state.calendar.component(.hour, from: $0.start) }
        return Double(starts.min() ?? 8)
    }
    static func firstDay(mode: PlannerMode, anchor: Date, calendar: Calendar) -> Date {
        mode == .week ? (calendar.dateInterval(of: .weekOfYear, for: anchor)?.start ?? calendar.startOfDay(for: anchor)) : calendar.startOfDay(for: anchor)
    }
    static func days(mode: PlannerMode, anchor: Date, calendar: Calendar) -> [Date] {
        let first = firstDay(mode: mode, anchor: anchor, calendar: calendar)
        return (0..<mode.days).map { calendar.date(byAdding: .day, value: $0, to: first)! }
    }
    func columnX(_ day: Int) -> CGFloat { Self.gutter + CGFloat(day) * columnWidth }
    /// y of an hour line (`firstHour` sits `topPadding` below the top).
    func y(hour: Double) -> CGFloat { Self.topPadding + CGFloat(hour - Double(firstHour)) * Self.hourHeight }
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
    func dayIndex(_ date: Date) -> Int? { days.firstIndex(of: calendar.startOfDay(for: date)) }
    /// Day column and snapped time under a point, nil over the hour gutter.
    func time(at point: NSPoint) -> (day: Int, date: Date)? {
        guard point.x >= Self.gutter, !days.isEmpty else { return nil }
        let day = min(days.count - 1, max(0, Int((point.x - Self.gutter) / columnWidth)))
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
    /// The minute under `y` in `day`, unsnapped: what a click on the activity strip points at.
    func instant(day: Int, y: CGFloat) -> Date {
        let hours = Double(min(max(Self.topPadding, y), height - Self.bottomPadding) - Self.topPadding) / Double(Self.hourHeight) + Double(firstHour)
        return date(day: day, minutes: Int((hours * 60).rounded(.down)))
    }
    func snap(day: Int, y: CGFloat, rule: FloatingPointRoundingRule = .toNearestOrAwayFromZero) -> Date {
        let step = Double(Self.snapMinutes)
        let hours = Double(min(max(Self.topPadding, y), height - Self.bottomPadding) - Self.topPadding) / Double(Self.hourHeight) + Double(firstHour)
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

    static func visible(_ items: [PlannerItem], mode: PlannerMode) -> [PlannerItem] {
        items.filter { mode != .week || $0.kind != .routine }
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
    /// Box of `start…end` in a column strip: 1 px below the line, 2 px shorter (CSS `top: y+1; height: y(e)−y(s)−2`).
    func box(_ start: Date, _ end: Date, day: Int, x: CGFloat, width: CGFloat, minimum: CGFloat) -> NSRect {
        let top = y(max(start, days[day]), day: day), bottom = y(min(end, dayEnd(day)), day: day)
        return NSRect(x: x, y: top + 1, width: width, height: max(bottom - top - 2, minimum))
    }
    /// Real fill of `start…end`: 1 px below the line, 1 px shorter, at least 3 px.
    func fill(_ start: Date, _ end: Date, day: Int, x: CGFloat, width: CGFloat) -> NSRect? {
        let from = max(start, days[day]), to = min(end, dayEnd(day))
        guard to > from else { return nil }
        let top = y(from, day: day), bottom = y(to, day: day)
        return NSRect(x: x, y: top + 1, width: width, height: max(bottom - top - 1, 3))
    }
    /// Where the boxes of `day` go across its column: the column's padding box starts after its 1 px left border; items
    /// keep 4 px on each side, and a wide column (the day view) leaves 16 px on the right so the blocks breathe inside
    /// the calendar card. The activity strip, when shown, comes first. A new block's draft takes the same span.
    func itemSpan(_ day: Int) -> (x: CGFloat, width: CGFloat) {
        let right: CGFloat = columnWidth >= 400 ? 16 : 4
        let activity = activityWidth(day) > 0 ? activityWidth(day) + Self.activityGap : 0
        return (columnX(day) + 1 + 4 + activity, columnWidth - 1 - 4 - right - activity)
    }
    func placements(_ items: [PlannerItem], mode: PlannerMode) -> [PlannerPlacement] {
        var byDay: [Int: [(PlannerItem, Date, Date)]] = [:]
        for item in Self.visible(items, mode: mode) {
            guard let day = dayIndex(item.start) else { continue }
            // Lanes follow the drawn box, minimum height included; a block finished early takes a lane only up to its
            // session's end (`occupiedEnd`), so a new block in its freed hours keeps the whole width instead of a column
            // beside it (it is drawn over the finished block's empty outline).
            let minimum = (item.kind == .routine ? Self.routineMinimumHeight : Self.minimumHeight) + 2
            let end = min(dayEnd(day), max(item.occupiedEnd, item.start.addingTimeInterval(TimeInterval(minimum / Self.hourHeight * 3600))))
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
                case .block:
                    frame = box(item.start, item.end, day: day, x: x, width: width, minimum: Self.minimumHeight)
                    if let session = item.session {
                        // Real work is the session minus the iPhone time and its pauses, left unfilled (the strip's
                        // iPhone lane shows the phone; a pause names itself).
                        var cursor = session.start
                        for gap in (item.iPhone + item.pauses).sorted(by: { $0.start < $1.start }) where gap.end > cursor && gap.start < session.end {
                            if gap.start > cursor, let rect = fill(cursor, gap.start, day: day, x: x, width: width) { fills.append(rect) }
                            cursor = max(cursor, gap.end)
                        }
                        // Drawn inside the block's outline only (a long pause never reaches the next block); its
                        // minutes stay whole.
                        pauses = item.pauses.compactMap { pause in
                            fill(pause.start, pause.end, day: day, x: x, width: width).map { $0.intersection(frame) }
                                .flatMap { $0.height >= 1 ? ($0, Int((pause.duration / 60).rounded())) : nil }
                        }
                        if session.end > cursor, let rect = fill(cursor, session.end, day: day, x: x, width: width) { fills.append(rect) }
                    }
                case .routine:
                    frame = box(item.start, item.end, day: day, x: x, width: width, minimum: Self.routineMinimumHeight)
                    if item.done, let rect = fill(item.start, item.end, day: day, x: x, width: width) { fills.append(rect) }
                case .event:
                    frame = box(item.start, item.end, day: day, x: x, width: width, minimum: Self.minimumHeight)
                }
                var distractions = item.distraction.compactMap { fill($0.start, $0.end, day: day, x: x, width: width) }
                if item.kind == .block, !item.parts.isEmpty {
                    // With tasks, the bands carry the real time and the distraction inside the box; only an overrun
                    // past its outline is still drawn on the grid.
                    func outside(_ rects: [NSRect]) -> [NSRect] {
                        rects.flatMap { rect -> [NSRect] in
                            var parts: [NSRect] = []
                            if rect.minY < frame.minY { parts.append(NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: min(rect.maxY, frame.minY) - rect.minY)) }
                            if rect.maxY > frame.maxY { let top = max(rect.minY, frame.maxY); parts.append(NSRect(x: rect.minX, y: top, width: rect.width, height: rect.maxY - top)) }
                            return parts.filter { $0.height >= 1 }
                        }
                    }
                    fills = outside(fills); distractions = outside(distractions)
                }
                result.append(PlannerPlacement(item: item, day: day, lane: lane, lanes: count, cascaded: cascaded, frame: frame, fills: fills,
                    distractions: distractions, pauses: pauses))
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
                frame: frame, fills: own.fills, distractions: own.distractions, pauses: own.pauses.map { ($0.rect.intersection(frame), $0.minutes) })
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

/// The one line `PlannerText.compactActive` lays out: the block's title (nil when dropped or when it is the task),
/// «Ahora: » muted, the active task semibold, and «+N» muted for the tasks it leaves out.
struct PlannerCompactLine: Equatable {
    static let gap: CGFloat = 6
    var title: String?
    var titleRoom: CGFloat
    var prefix: String
    var task: String
    var more: String?
    init(title: String? = nil, titleRoom: CGFloat = 0, prefix: String = "", task: String, more: String? = nil) {
        self.title = title; self.titleRoom = titleRoom; self.prefix = prefix; self.task = task; self.more = more
    }
    /// The line as read: «Bloque · Ahora: Conectar pagos +4».
    var text: String {
        [title, prefix + task + (more.map { " " + $0 } ?? "")].compactMap { $0 }.joined(separator: PlannerText.separator)
    }
}

/// A block's tasks as rows of one compact height, stacked from the top of the block's list area in task order (no
/// fillers: a row's height never tells its minutes, its bar does), «+N tareas» for those that do not fit (the active
/// task always keeps a row, `shown`), and the draft of a new task as one more row at the end of the list. While a task is typed the rows tighten (`compact`)
/// before any of them gives way to «+N».
struct PlannerBands {
    /// A row: its text line and, under it, a 3 px progress bar. `minimum` is kept for callers that ask whether a
    /// box has room for one row. `compactRow`/`compactGap`: the tighter rows while a draft joins the list.
    static let row: CGFloat = 22, minimum: CGFloat = row, gap: CGFloat = 2, moreLine: CGFloat = 14, bar: CGFloat = 3
    /// A tight row keeps 3 px before the next one, so its bar stays at least 4 px clear of the next title's letters.
    static let compactRow: CGFloat = 17, compactGap: CGFloat = 3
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
    /// The help tag of a row: «✓ Práctica 4 de Redes».
    static func help(_ part: PlannerBlockPart) -> String { (part.done ? "✓ " : "") + part.title }
}

extension PlannerGeometry {
    /// Each stretch of activity with its rect in its lane of the strip (none when the strip is not shown). A Mac stretch
    /// is tall enough for its name (a 10-minute stretch is shorter than a line of text); an iPhone one keeps its real
    /// height, and a glance shorter than `phoneMinimum` becomes a bead of that height centred on its moment.
    func activityRects(_ activity: [PlannerActivity]) -> [(activity: PlannerActivity, rect: NSRect)] {
        guard activityWidth > 0 else { return [] }
        return activity.flatMap { entry in
            let width = entry.iPhone ? Self.phoneLaneWidth : macLaneWidth
            return days.indices.filter { activityWidth($0) > 0 }.compactMap { day in
                fill(entry.start, entry.end, day: day, x: laneX(day, iPhone: entry.iPhone), width: width).map { rect in
                    guard entry.iPhone else { return (entry, NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: max(rect.height, 18))) }
                    guard rect.height < Self.phoneMinimum else { return (entry, rect) }
                    let mid = (y(max(entry.start, days[day]), day: day) + y(min(entry.end, dayEnd(day)), day: day)) / 2
                    return (entry, NSRect(x: rect.minX, y: mid - Self.phoneMinimum / 2, width: rect.width, height: Self.phoneMinimum)) } }
        }
    }
    static let phoneMinimum: CGFloat = 10
}

extension PlannerText {
    /// The help tag of a stretch: «13:04 – 13:41 · 37 min» and then its apps, «T3 Code 28 min · WhatsApp 4 min (distracción)».
    /// An iPhone stretch says so first and counts only the minutes used, not the short pauses it joins:
    /// «iPhone · 17:40 – 17:52 · 12 min».
    static func activity(_ entry: PlannerActivity, _ calendar: Calendar) -> String {
        let head = (entry.iPhone ? "iPhone" + separator : "") + clock(entry.start, calendar) + " – " + clock(entry.end, calendar)
            + separator + duration(entry.iPhone ? entry.usedMinutes : entry.minutes)
        let apps = entry.apps.map { app in
            app.name + " " + duration(app.minutes) + (app.distraction ? " (distracción)" : "") + (app.iPhone && !entry.iPhone ? " · iPhone" : "")
        }
        return head + "\n" + apps.joined(separator: separator)
    }
}
