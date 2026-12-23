import AppKit

/// The days over 3 días and Semana: «lun» and, at the other end of its column, «14». A click opens that day; Día has none
/// (its date is the window's title).
final class PlannerDayHeader: NSView {
    static let height: CGFloat = 22
    static let font = NSFont.systemFont(ofSize: 15, weight: .semibold), numberFont = NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .regular)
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
        let titles = columns.days.map { PlannerDates.dayTitle($0, calendar: columns.calendar) }
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(titles.joined(separator: "; "))
        setAccessibilityCustomActions(zip(titles, columns.days).map { title, day in
            NSAccessibilityCustomAction(name: "Ampliar " + title) { [weak self] in self?.onDay(day); return true }
        })
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let state, let columns else { return }
        let today = state.calendar.startOfDay(for: state.now)
        for (index, day) in columns.days.enumerated() {
            let box = rect(index).insetBy(dx: rect(index).width < 80 ? 2 : 6, dy: 0), number = String(state.calendar.component(.day, from: day))
            let name = PlannerDates.weekday(day, calendar: state.calendar), room = box.width - PlannerText.width(number, Self.numberFont) - 4
            if PlannerText.width(name, Self.font) <= room { PlannerText.draw(name, x: box.minX, top: 0, height: 20, font: Self.font, color: palette.foreground) }
            PlannerText.draw(number, x: box.maxX - PlannerText.width(number, day == today ? Self.font : Self.numberFont), top: 0, height: 20,
                             font: day == today ? Self.font : Self.numberFont, color: day == today ? palette.foreground : palette.muted)
        }
    }
}
