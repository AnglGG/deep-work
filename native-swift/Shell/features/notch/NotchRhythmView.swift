import AppKit

/// «Ritmo»: two cards. Tareas de hoy (done of total, with segments) · Foco hoy (with the phone apart, as it is not focus).
/// Static: redrawn only when a figure changes.
final class NotchRhythmView: NSView {
    var rhythm = ShellNotchRhythm() { didSet { if oldValue != rhythm { needsDisplay = true } } }
    /// «2 h 10 min», from the shell's presentation.
    var focus = "" { didSet { if oldValue != focus { needsDisplay = true } } }
    /// Label, figure and the bottom line (segments or detail), with no band to spare.
    static let cardHeight: CGFloat = 76
    override var isFlipped: Bool { true }
    init() { super.init(frame: NSRect(origin: .zero, size: ShellNotchView.contentSize)); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        let width = (bounds.width - 8) / 2
        let cards = Self.cards(rhythm, focus: focus)
        for (index, card) in cards.enumerated() {
            let frame = NSRect(x: CGFloat(index) * (width + 8), y: 0, width: width, height: Self.cardHeight)
            NSColor.white.withAlphaComponent(0.07).setFill()
            NSBezierPath(roundedRect: frame, xRadius: 14, yRadius: 14).fill()
            let inner = NSRect(x: frame.minX + 14, y: frame.minY + 8, width: frame.width - 28, height: frame.height - 16)
            NSImage(systemSymbolName: card.symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
                    .applying(.init(paletteColors: [NSColor.white.withAlphaComponent(0.6)])))?
                .draw(in: NSRect(x: inner.minX, y: inner.minY + 1.5, width: 12, height: 12), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            NotchText.draw(card.title, in: NSRect(x: inner.minX + 18, y: inner.minY, width: inner.width - 18, height: 16), size: 12, weight: .semibold, alpha: 0.6)
            drawFigure(card.value, at: NSPoint(x: inner.minX, y: inner.minY + 18), width: inner.width)
            if index == 0 && rhythm.tasksTotal > 0 {
                drawSegments(done: rhythm.tasksDone, total: rhythm.tasksTotal, in: NSRect(x: inner.minX, y: inner.maxY - 4, width: inner.width, height: 4))
            } else if !card.detail.isEmpty {
                NotchText.draw(card.detail, in: NSRect(x: inner.minX, y: inner.maxY - 14, width: inner.width, height: 14), size: 11, weight: .regular, alpha: 0.6)
            }
        }
    }
    /// The figure: numbers large (26 pt), their units small and grey, on one baseline («2 h 10 min», «5 de 8 hechas»).
    private func drawFigure(_ value: String, at origin: NSPoint, width: CGFloat) {
        let big = NSFont.monospacedDigitSystemFont(ofSize: 26, weight: .semibold), small = NSFont.systemFont(ofSize: 15, weight: .medium)
        let text = NSMutableAttributedString()
        for (index, word) in value.split(separator: " ").enumerated() {
            let number = word.allSatisfy(\.isNumber) || word == "—"
            text.append(NSAttributedString(string: (index == 0 ? "" : " ") + word, attributes: [
                .font: number ? big : small,
                .foregroundColor: NSColor.white.withAlphaComponent(value == "—" ? 0.4 : number ? 1 : 0.55)]))
        }
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
        text.draw(in: NSRect(x: origin.x, y: origin.y, width: width, height: 32))
        NotchText.drawn?(value)
    }
    private func drawSegments(done: Int, total: Int, in rect: NSRect) {
        guard total > 0 else { return }
        // Up to 12 segments; beyond that each one stands for a share of the day.
        let count = min(total, 12), filled = Int((Double(done) / Double(total) * Double(count)).rounded(.down))
        let gap: CGFloat = 4, width = (rect.width - gap * CGFloat(count - 1)) / CGFloat(count)
        for index in 0..<count {
            (index < filled ? Theme.ok : NSColor.white.withAlphaComponent(0.38)).setFill()
            NSBezierPath(roundedRect: NSRect(x: rect.minX + CGFloat(index) * (width + gap), y: rect.minY, width: width, height: rect.height), xRadius: 2, yRadius: 2).fill()
        }
    }
    struct Card: Equatable { var symbol: String, title: String, value: String, detail: String }
    static func cards(_ rhythm: ShellNotchRhythm, focus: String) -> [Card] {
        let tasks = Card(symbol: "checkmark", title: "Tareas de hoy",
            value: rhythm.tasksTotal == 0 ? "—" : "\(rhythm.tasksDone) de \(rhythm.tasksTotal) hechas", detail: rhythm.tasksTotal == 0 ? "Nada para hoy" : "")
        let worked = focus.hasPrefix("Hoy ") ? String(focus.dropFirst(4)) : focus
        let phone = Card(symbol: "scope", title: "Foco hoy", value: worked.isEmpty ? "—" : worked,
            detail: rhythm.phoneMinutes.map { "Fuera del foco · móvil " + minutesText($0) } ?? "Móvil sin datos aún")
        return [tasks, phone]
    }
    /// 12 → «12 min», 75 → «1 h 15 min».
    static func minutesText(_ minutes: Int) -> String { minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(String(format: "%02d", minutes % 60)) min" }
}
