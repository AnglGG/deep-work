import AppKit

final class HistoryChart: NSView {
    var days: [HistoryProgressDay]
    var dark: Bool
    var goal: Int?
    var selected: (Int?) -> Void = { _ in }
    var hoveredIndex: Int?
    var focusedIndex: Int?
    func updateSelection() { selected(hoveredIndex ?? focusedIndex) }
    override var isFlipped: Bool { true }
    init(days: [HistoryProgressDay], dark: Bool, goal: Int?) {
        self.days = days; self.dark = dark; self.goal = goal
        super.init(frame: .zero)
        for (index, day) in days.enumerated() {
            let control = HistoryDayButton("", id: "chart-day-\(index)") { [weak self] in self?.focusedIndex = index; self?.updateSelection() }
            control.focused = { [weak self] in self?.focusedIndex = index; self?.updateSelection() }
            control.blurred = { [weak self] in self?.focusedIndex = nil; self?.updateSelection() }
            control.hovered = { [weak self] entered in self?.hoveredIndex = entered ? index : nil; self?.updateSelection() }
            control.navigate = { [weak self] event in self?.keyDown(with: event) }
            control.setAccessibilityLabel(day.date.formatted(date: .complete, time: .omitted) + ": " +
                HistoryStyle.duration(day.totalMs) + "; " + HistoryStyle.breakdown(deep: day.deepMs, shallow: day.shallowMs))
            addSubview(control)
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }
    override func layout() {
        for (index, control) in subviews.enumerated() where days.indices.contains(index) {
            let day = days[index]
            control.setAccessibilityLabel(day.date.formatted(date: .complete, time: .omitted) + ": " + HistoryStyle.duration(day.totalMs) + "; " + HistoryStyle.breakdown(deep: day.deepMs, shallow: day.shallowMs))
        }
        let width = (bounds.width - 42 - 6 * 14) / 7
        for (index, control) in subviews.enumerated() { control.frame = NSRect(x: CGFloat(index) * (width + 14), y: 0, width: width, height: 110) }
    }
    override func draw(_ dirtyRect: NSRect) {
        let width = max(1, (bounds.width - 42 - 6 * 14) / 7)
        NSGraphicsContext.current?.cgContext.setShouldSmoothFonts(false)
        let maximum = max(goal.map { Double($0) * 60000 * 1.25 } ?? 60000, days.map(\.totalMs).max() ?? 0)
        HistoryStyle.color(dark ? 0.2 : 0.902).setFill()
        NSRect(x: 0, y: 109, width: bounds.width, height: 1).fill()
        for (index, day) in days.enumerated() {
            let x = CGFloat(index) * (width + 14), barWidth = min(width, 28)
            let deep = max(0, day.deepMs / maximum * 109), shallow = max(0, day.shallowMs / maximum * 109)
            NSGraphicsContext.saveGraphicsState()
            let total = max(2, deep + shallow)
            let bar = NSRect(x: x + (width - barWidth) / 2, y: 109 - total, width: barWidth, height: total + 3)
            NSBezierPath(roundedRect: bar, xRadius: 3, yRadius: 3).addClip()
            HistoryStyle.foreground(dark).withAlphaComponent(day.totalMs > 0 ? 1 : 0.12).setFill()
            NSRect(x: x + (width - barWidth) / 2, y: 109 - max(2, deep), width: barWidth, height: max(2, deep)).fill()
            if shallow > 0 { HistoryStyle.color((dark ? 237.0 : 22.0) / 255 * 0.38 + (dark ? 17.0 : 250.0) / 255 * 0.62).setFill()
            NSRect(x: x + (width - barWidth) / 2, y: 109 - deep - shallow, width: barWidth, height: shallow).fill() }
            NSGraphicsContext.restoreGraphicsState()
            let formatter = DateFormatter(); formatter.locale = Locale(identifier: "es"); formatter.dateFormat = "EEEEE"
            let text = formatter.string(from: day.date) as NSString
            text.draw(at: NSPoint(x: x + width / 2 - 3, y: 116), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: index == 6 ? HistoryStyle.foreground(dark) : HistoryStyle.muted(dark)])
        }
        if let goal {
            let y = 109 - Double(goal) * 60000 / maximum * 109
            HistoryStyle.muted(dark).setFill(); NSRect(x: bounds.width - 40, y: y, width: 8, height: 1).fill()
            (HistoryStyle.goal(goal) as NSString).draw(at: NSPoint(x: bounds.width - 28, y: y - 7),
                withAttributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: HistoryStyle.muted(dark)])
        }
    }
    override func keyDown(with event: NSEvent) {
        let current = subviews.firstIndex { $0 === window?.firstResponder } ?? 0
        let next = event.keyCode == 124 ? (current + 1) % 7 : event.keyCode == 123 ? (current + 6) % 7 : event.keyCode == 115 ? 0 : event.keyCode == 119 ? 6 : nil
        if let next { window?.makeFirstResponder(subviews[next]); selected(next) }
        else if event.keyCode == 53 { hoveredIndex = nil; focusedIndex = nil; window?.makeFirstResponder(nil); updateSelection() } else { super.keyDown(with: event) }
    }
}
