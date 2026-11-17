import AppKit

/// «Ritmo»: two cards. Tareas hechas · Foco hoy. Static: redrawn only when a figure changes.
final class NotchRhythmView: NSView {
    var rhythm = ShellNotchRhythm() { didSet { if oldValue != rhythm { needsDisplay = true } } }
    /// «Hoy 2 h 10», from the shell's presentation.
    var focus = "" { didSet { if oldValue != focus { needsDisplay = true } } }
    /// Title, figure, detail and the segments, with no band to spare.
    static let cardHeight: CGFloat = 104
    override var isFlipped: Bool { true }
    init() { super.init(frame: NSRect(origin: .zero, size: ShellNotchView.contentSize)); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        let width = (bounds.width - 8) / 2
        let cards = Self.cards(rhythm, focus: focus)
        for (index, card) in cards.enumerated() {
            let frame = NSRect(x: CGFloat(index) * (width + 8), y: 0, width: width, height: Self.cardHeight)
            let shape = NSBezierPath(roundedRect: frame.insetBy(dx: 0.5, dy: 0.5), xRadius: 16, yRadius: 16)
            NSColor(calibratedWhite: 0.067, alpha: 1).setFill(); shape.fill()
            NSColor.white.withAlphaComponent(0.08).setStroke(); shape.lineWidth = 1; shape.stroke()
            let inner = frame.insetBy(dx: 12, dy: 12)
            NSImage(systemSymbolName: card.symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
                    .applying(.init(paletteColors: [NSColor.white.withAlphaComponent(0.62)])))?
                .draw(in: NSRect(x: inner.minX, y: inner.minY + 1, width: 13, height: 13), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            NotchText.draw(card.title, in: NSRect(x: inner.minX + 18, y: inner.minY, width: inner.width - 18, height: 15), size: 11.5, weight: .regular, alpha: 0.62)
            NotchText.draw(card.value, in: NSRect(x: inner.minX, y: inner.minY + 26, width: inner.width, height: 28), size: 22, weight: .semibold,
                alpha: card.value == "—" ? 0.4 : 1)
            NotchText.draw(card.detail, in: NSRect(x: inner.minX, y: inner.minY + 60, width: inner.width, height: 15), size: 11, weight: .regular,
                alpha: card.detailColor == nil ? 0.5 : 1, color: card.detailColor ?? .white)
            if index == 0 { drawSegments(done: rhythm.tasksDone, total: rhythm.tasksTotal, in: NSRect(x: inner.minX, y: inner.maxY - 6, width: inner.width, height: 6)) }
        }
    }
    private func drawSegments(done: Int, total: Int, in rect: NSRect) {
        guard total > 0 else { return }
        // Up to 12 segments; beyond that each one stands for a share of the day.
        let count = min(total, 12), filled = Int((Double(done) / Double(total) * Double(count)).rounded(.down))
        let gap: CGFloat = 3, width = (rect.width - gap * CGFloat(count - 1)) / CGFloat(count)
        for index in 0..<count {
            (index < filled ? NSColor(srgbRed: 0.31, green: 0.82, blue: 0.55, alpha: 1) : NSColor.white.withAlphaComponent(0.12)).setFill()
            NSBezierPath(roundedRect: NSRect(x: rect.minX + CGFloat(index) * (width + gap), y: rect.minY, width: width, height: rect.height), xRadius: 3, yRadius: 3).fill()
        }
    }
    struct Card: Equatable { var symbol: String, title: String, value: String, detail: String, detailColor: NSColor? }
    static func cards(_ rhythm: ShellNotchRhythm, focus: String) -> [Card] {
        let open = max(0, rhythm.tasksTotal - rhythm.tasksDone)
        let tasks = Card(symbol: "checklist", title: "Tareas hechas", value: rhythm.tasksTotal == 0 ? "—" : "\(rhythm.tasksDone) de \(rhythm.tasksTotal)",
            detail: rhythm.tasksTotal == 0 ? "Nada para hoy" : open == 0 ? "Todas hechas" : "Quedan \(open)", detailColor: nil)
        let worked = focus.hasPrefix("Hoy ") ? String(focus.dropFirst(4)) : focus
        let phone = Card(symbol: "scope", title: "Foco hoy", value: worked.isEmpty ? "—" : worked,
            detail: rhythm.phoneMinutes.map { minutesText($0) + " en el móvil" } ?? "Móvil sin datos aún", detailColor: nil)
        return [tasks, phone]
    }
    /// 12 → «12 min», 75 → «1 h 15».
    static func minutesText(_ minutes: Int) -> String { minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(String(format: "%02d", minutes % 60))" }
}
