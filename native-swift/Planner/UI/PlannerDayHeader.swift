import AppKit
import DayDomain

/// The days over 3 días and Semana: «lun 14», together. A click opens that day; Día has none
/// (its date is the window's title).
final class PlannerDayHeader: NSView {
    static let height: CGFloat = 32, disc: CGFloat = 26
    static let font = NSFont.systemFont(ofSize: 15, weight: .semibold), numberFont = NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
    var state: PlannerState? { didSet { needsDisplay = true } }
    var columns: PlannerGeometry? { didSet { needsDisplay = true; window?.invalidateCursorRects(for: self); name() } }
    var onDay: (Date) -> Void = { _ in }
    let palette = PlannerPalette()
    override var isFlipped: Bool { true }
    func rect(_ index: Int) -> NSRect {
        guard let columns else { return .zero }
        let span = columns.itemSpan(index); return NSRect(x: span.x, y: 0, width: span.width, height: Self.height)
    }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let columns, let index = columns.days.indices.first(where: { rect($0).contains(point) }) { onDay(columns.days[index]) }
    }
    private func name() {
        guard let columns else { return }
        let titles = columns.days.map { PlannerDates.dayTitle($0, calendar: columns.calendar) + (columns.calendar.isDate($0, inSameDayAs: columns.now) ? ", hoy" : "") }
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(titles.joined(separator: "; "))
        setAccessibilityCustomActions(zip(titles, columns.days).map { title, day in
            NSAccessibilityCustomAction(name: "Ampliar " + title) { [weak self] in self?.onDay(day); return true }
        })
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let state, let columns else { return }
        let today = state.calendar.startOfDay(for: state.now)
        for (index, day) in columns.days.enumerated() {
            let box = rect(index).insetBy(dx: rect(index).width < 80 ? 2 : 6, dy: 0), number = String(state.calendar.component(.day, from: day)), isToday = day == today
            let name = PlannerDates.weekday(day, calendar: state.calendar), long = PlannerText.width(name, Self.font), digits = PlannerText.width(number, Self.numberFont)
            var x = box.minX
            if long + 6 + Self.disc <= box.width { PlannerText.draw(name, x: x, top: 3, height: 20, font: Self.font, color: isToday ? palette.foreground : palette.muted); x += long + 6 }
            // Today, as on the phone: its number on the colour of the hour it is.
            let hour = DayColor.hour(of: state.now, calendar: state.calendar), disc = NSRect(x: x, y: 0, width: Self.disc, height: Self.disc)
            if isToday { PlannerPalette.sky(hour).setFill(); NSBezierPath(ovalIn: disc).fill() }
            PlannerText.draw(number, x: isToday ? disc.midX - digits / 2 : x, top: 3, height: 20, font: Self.numberFont, color: isToday ? PlannerPalette.ink(on: hour) : palette.foreground)
        }
    }
}
