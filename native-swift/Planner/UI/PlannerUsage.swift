import AppKit

/// The day's use, as «iPhone · 2 h 42 ▾» in its header opens it: the iPhone's total and uses, the distraction inside
/// deep work one by one, the iPhone by hour, its top apps, a line for the Mac and the switch of the usage strip.
/// Built from the planner's own state (`activity`, `items`); nil for a day with nothing used.
struct PlannerUsageDay: Equatable {
    struct Focus: Equatable { var app: String, block: String, start: Date, seconds: Int }
    var title: String
    /// iPhone minutes really used, and how many uses (each app's own run) they came in.
    var minutes: Int, uses: Int
    var focus: [Focus]
    /// iPhone minutes in each hour of the day (24).
    var hours: [Int]
    var apps: [(name: String, minutes: Int)]
    var mac: (minutes: Int, top: String?)?

    static func == (a: Self, b: Self) -> Bool {
        a.title == b.title && a.minutes == b.minutes && a.uses == b.uses && a.focus == b.focus && a.hours == b.hours
            && a.apps.map(\.name) == b.apps.map(\.name) && a.apps.map(\.minutes) == b.apps.map(\.minutes)
            && a.mac?.minutes == b.mac?.minutes && a.mac?.top == b.mac?.top
    }

    static func make(_ state: PlannerState, day: Date) -> PlannerUsageDay? {
        let calendar = state.calendar
        guard let end = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
        let entries = state.activity.filter { $0.start < end && $0.end > day }
        guard !entries.isEmpty else { return nil }
        let phone = entries.filter(\.iPhone), mac = entries.filter { !$0.iPhone }
        // From each use's own hours, clipped to the day: rounded only when shown, so short uses still add up.
        var hours = Array(repeating: 0.0, count: 24), byApp: [String: Double] = [:], uses = 0
        for app in phone.flatMap(\.apps) {
            for span in app.spans where span.end > day && span.start < end {
                uses += 1
                var cursor = max(span.start, day)
                let stop = min(span.end, end)
                while cursor < stop {
                    let hour = calendar.component(.hour, from: cursor)
                    // The hour's real end (a repeated or skipped hour at a DST change included).
                    let next = min(stop, calendar.dateInterval(of: .hour, for: cursor)?.end ?? stop)
                    let minutes = max(next, cursor).timeIntervalSince(cursor) / 60
                    if hours.indices.contains(hour) { hours[hour] += minutes }
                    byApp[app.name, default: 0] += minutes
                    cursor = next > cursor ? next : stop
                }
            }
        }
        // Every deep block's or session's focus uses, each clipped to this day.
        let focus = state.items.filter { $0.depth == .deep }.flatMap { item in
            item.distractionUses.filter { $0.start < end && $0.end > day }.map {
                Focus(app: $0.name + ($0.iPhone ? "" : " (Mac)"), block: item.title, start: max($0.start, day),
                      seconds: Int(min($0.end, end).timeIntervalSince(max($0.start, day)).rounded()))
            }
        }.sorted { $0.start < $1.start }
        var macApps: [String: Int] = [:]
        for app in mac.flatMap(\.apps) { macApps[app.name, default: 0] += app.minutes }
        let macMinutes = mac.reduce(0) { $0 + $1.usedMinutes }
        return PlannerUsageDay(title: "iPhone" + PlannerText.separator + PlannerDates.dayTitle(day, calendar: calendar),
            minutes: Int(hours.reduce(0, +).rounded()), uses: uses, focus: focus, hours: hours.map { Int($0.rounded()) },
            apps: byApp.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(3).map { ($0.key, Int($0.value.rounded())) },
            mac: macMinutes > 0 ? (macMinutes, macApps.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key) : nil)
    }
    /// «iPhone · 2 h 42 ▾» in the day's header.
    var button: String { "iPhone" + PlannerText.separator + PlannerText.duration(minutes) + " ▾" }
    /// «2 h 42 ▾» where a narrow column leaves no room for the whole button.
    var compactButton: String { PlannerText.duration(minutes) + " ▾" }
    var focusSeconds: Int { focus.reduce(0) { $0 + $1.seconds } }
}

/// The card «iPhone · total ▾» opens under the day's header. Drawn like BloquePopover; only the strip's switch is a control.
final class PlannerUsageCard: NSView {
    static let width: CGFloat = 300, inset: CGFloat = 16, focusRows = 5
    let usage: PlannerUsageDay
    let day: Date
    var onStrip: (Bool) -> Void = { _ in }
    let strip: NSButton
    override var isFlipped: Bool { true }
    static let titleFont = NSFont.systemFont(ofSize: 13, weight: .semibold), bodyFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    static let headFont = NSFont.systemFont(ofSize: 11, weight: .semibold), warnFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    var calendar: Calendar
    let palette = PlannerPalette()

    init(_ usage: PlannerUsageDay, day: Date, strip shown: Bool, calendar: Calendar) {
        self.usage = usage; self.day = day; self.calendar = calendar
        strip = NSButton(checkboxWithTitle: "Mostrar la franja de uso en la cuadrícula", target: nil, action: nil)
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 100))
        strip.state = shown ? .on : .off; strip.font = NSFont.systemFont(ofSize: 12); strip.target = self; strip.action = #selector(toggle)
        addSubview(strip)
        setAccessibilityElement(true); setAccessibilityRole(.popover); setAccessibilityLabel(accessibilityText)
        frame.size.height = layoutRows().height
        strip.frame = NSRect(x: Self.inset - 2, y: layoutRows().strip, width: Self.width - 2 * Self.inset, height: 18)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func toggle() { onStrip(strip.state == .on) }

    var shownFocus: [PlannerUsageDay.Focus] { Array(usage.focus.prefix(Self.focusRows)) }
    var more: Int { max(0, usage.focus.count - Self.focusRows) }
    /// The tops of each part, and the card's height.
    func layoutRows() -> (focus: CGFloat, chart: CGFloat, apps: CGFloat, mac: CGFloat, strip: CGFloat, height: CGFloat) {
        var y: CGFloat = 14 + 18 + 16 + 12
        let focus = y
        if !usage.focus.isEmpty { y += 18 + 4 + CGFloat(shownFocus.count) * 20 + (more > 0 ? 20 : 0) + 12 }
        let chart = y; y += 14 + 44 + 14 + 14
        let apps = y; if !usage.apps.isEmpty { y += 14 + 4 + CGFloat(usage.apps.count) * 20 + 10 }
        let mac = y; if usage.mac != nil { y += 18 + 12 }
        let strip = y; y += 18 + 14
        return (focus, chart, apps, mac, strip, y)
    }
    var accessibilityText: String {
        var parts = [usage.title, PlannerText.duration(usage.minutes) + ", \(usage.uses) usos"]
        if !usage.focus.isEmpty { parts.append(focusTitle) }
        parts += usage.focus.map { "\($0.app) en \($0.block) a las \(PlannerText.clock($0.start, calendar)), \(PlannerText.seconds($0.seconds))" }
        if let mac = usage.mac { parts.append(macLine(mac)) }
        return parts.joined(separator: "; ")
    }
    var focusTitle: String {
        "\(usage.focus.count) " + (usage.focus.count == 1 ? "distracción" : "distracciones") + " en foco" + PlannerText.separator + PlannerText.seconds(usage.focusSeconds)
    }
    func macLine(_ mac: (minutes: Int, top: String?)) -> String {
        "Mac" + PlannerText.separator + PlannerText.duration(mac.minutes) + (mac.top.map { PlannerText.separator + "sobre todo " + $0 } ?? "")
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.drawPopover(NSBezierPath(continuousRect: bounds.insetBy(dx: 1, dy: 1), radius: 12))
        let x = Self.inset, width = Self.width - 2 * Self.inset, rows = layoutRows()
        func text(_ value: String, _ left: CGFloat, _ top: CGFloat, _ font: NSFont, _ color: NSColor, width room: CGFloat = width) {
            PlannerText.draw(PlannerText.ellipsized(value, width: room, font: font), x: left, top: top, height: 18, font: font, color: color)
        }
        func right(_ value: String, _ top: CGFloat, _ font: NSFont, _ color: NSColor) {
            PlannerText.draw(value, x: x + width - PlannerText.width(value, font), top: top, height: 18, font: font, color: color)
        }
        text(usage.title, x, 14, Self.titleFont, Theme.text)
        text(PlannerText.duration(usage.minutes) + PlannerText.separator + "\(usage.uses) " + (usage.uses == 1 ? "uso" : "usos"), x, 14 + 18, Self.bodyFont, Theme.text2)
        palette.separator.setFill(); NSRect(x: x, y: rows.focus - 7, width: width, height: 1).fill()
        if !usage.focus.isEmpty {
            text(focusTitle, x, rows.focus, Self.warnFont, palette.distraction)
            var y = rows.focus + 18 + 4
            for row in shownFocus {
                let time = PlannerText.clock(row.start, calendar) + PlannerText.separator + PlannerText.seconds(row.seconds)
                let timeWidth = PlannerText.width(time, Self.bodyFont)
                text(row.app + PlannerText.separator + row.block, x, y, Self.bodyFont, Theme.text, width: width - timeWidth - 10)
                right(time, y, Self.bodyFont, Theme.text2)
                y += 20
            }
            if more > 0 { text("y \(more) más", x, y, Self.bodyFont, Theme.text2) }
        }
        // The iPhone by hour, 0–24 h, on a 60-minute scale.
        text("POR HORAS", x, rows.chart - 2, Self.headFont, Theme.text2)
        let base = rows.chart + 14 + 44, slot = width / 24
        palette.separator.setFill(); NSRect(x: x, y: base, width: width, height: 1).fill()
        for (hour, minutes) in usage.hours.enumerated() where minutes > 0 {
            let height = max(2, CGFloat(min(60, minutes)) / 60 * 44)
            Theme.text2.withAlphaComponent(0.7).setFill()
            NSBezierPath(roundedRect: NSRect(x: x + CGFloat(hour) * slot + 1, y: base - height, width: max(1, slot - 2), height: height), xRadius: 1, yRadius: 1).fill()
        }
        for hour in [0, 6, 12, 18] {
            PlannerText.draw("\(hour)", x: x + CGFloat(hour) * slot, top: base + 2, height: 14, font: PlannerText.labelFont, color: Theme.text2)
        }
        if !usage.apps.isEmpty {
            text("APPS", x, rows.apps, Self.headFont, Theme.text2)
            var y = rows.apps + 14 + 4
            for app in usage.apps {
                let minutes = PlannerText.duration(app.minutes)
                text(app.name, x, y, Self.bodyFont, Theme.text, width: width - PlannerText.width(minutes, Self.bodyFont) - 10)
                right(minutes, y, Self.bodyFont, Theme.text2)
                y += 20
            }
        }
        if let mac = usage.mac { text(macLine(mac), x, rows.mac, Self.bodyFont, Theme.text2) }
    }
}
