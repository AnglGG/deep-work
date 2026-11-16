import AppKit

/// «Ritmo»: three cards. Respondes a tus agentes · Tareas hechas · Foco hoy. Static: redrawn only when a figure changes.
final class NotchRhythmView: NSView {
    var rhythm = ShellNotchRhythm() { didSet { if oldValue != rhythm { needsDisplay = true } } }
    /// «Hoy 2 h 10», from the shell's presentation.
    var focus = "" { didSet { if oldValue != focus { needsDisplay = true } } }
    static let cardHeight: CGFloat = 134
    override var isFlipped: Bool { true }
    init() { super.init(frame: NSRect(origin: .zero, size: ShellNotchView.contentSize)); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        let width = (bounds.width - 16) / 3
        let cards = Self.cards(rhythm, focus: focus)
        for (index, card) in cards.enumerated() {
            let frame = NSRect(x: CGFloat(index) * (width + 8), y: 4, width: width, height: Self.cardHeight)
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
                alpha: card.value == "—" ? 0.4 : 1, monospaced: index == 0)
            NotchText.draw(card.detail, in: NSRect(x: inner.minX, y: inner.minY + 60, width: inner.width, height: 15), size: 11, weight: .regular,
                alpha: card.detailColor == nil ? 0.5 : 1, color: card.detailColor ?? .white)
            if index == 1 { drawSegments(done: rhythm.tasksDone, total: rhythm.tasksTotal, in: NSRect(x: inner.minX, y: inner.maxY - 6, width: inner.width, height: 6)) }
        }
        let note = "«Respondes a tus agentes»: mediana desde que un hilo de T3 termina su turno hasta que le escribes, sin contar pausas de más de 2 h."
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byWordWrapping
        (note as NSString).draw(in: NSRect(x: 2, y: Self.cardHeight + 16, width: bounds.width - 4, height: 32), withAttributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.white.withAlphaComponent(0.45), .paragraphStyle: style])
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
        let green = NSColor(srgbRed: 0.31, green: 0.82, blue: 0.55, alpha: 1), red = NSColor(srgbRed: 1, green: 0.54, blue: 0.48, alpha: 1)
        var reply = Card(symbol: "cpu", title: "Respondes a agentes", value: rhythm.replySeconds.map(replyText) ?? "—",
            detail: rhythm.replies == 0 ? "Sin respuestas hoy" : "\(rhythm.replies) respuestas hoy", detailColor: nil)
        if let today = rhythm.replySeconds, let base = rhythm.replyBaseline {
            let delta = today - base
            reply.detail = delta == 0 ? "Igual que tu media" : (delta < 0 ? "−" : "+") + deltaText(abs(delta)) + " frente a tu media"
            reply.detailColor = delta < 0 ? green : delta > 0 ? red : nil
        }
        let open = max(0, rhythm.tasksTotal - rhythm.tasksDone)
        let tasks = Card(symbol: "checklist", title: "Tareas hechas", value: rhythm.tasksTotal == 0 ? "—" : "\(rhythm.tasksDone) de \(rhythm.tasksTotal)",
            detail: rhythm.tasksTotal == 0 ? "Nada para hoy" : open == 0 ? "Todas hechas" : "Quedan \(open)", detailColor: nil)
        let worked = focus.hasPrefix("Hoy ") ? String(focus.dropFirst(4)) : focus
        let phone = Card(symbol: "scope", title: "Foco hoy", value: worked.isEmpty ? "—" : worked,
            detail: rhythm.phoneMinutes.map { minutesText($0) + " en el móvil" } ?? "Móvil sin datos aún", detailColor: nil)
        return [reply, tasks, phone]
    }
    /// 100 → «1:40».
    static func replyText(_ seconds: Int) -> String { seconds >= 3600 ? "\(seconds / 3600) h \(String(format: "%02d", seconds / 60 % 60))" : String(format: "%d:%02d", seconds / 60, seconds % 60) }
    /// 50 → «50 s», 130 → «2 min».
    static func deltaText(_ seconds: Int) -> String { seconds < 60 ? "\(seconds) s" : "\(Int((Double(seconds) / 60).rounded())) min" }
    /// 12 → «12 min», 75 → «1 h 15».
    static func minutesText(_ minutes: Int) -> String { minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(String(format: "%02d", minutes % 60))" }
}
