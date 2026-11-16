import AppKit

/// A T3 conversation in «En marcha»: read-only, never paired with a task. The composition decides its state from T3's
/// own turns and visits; the column only draws it and reports «Abrir en T3».
public struct TaskAgentRow: Equatable {
    public enum State: Equatable {
        /// A turn is running now.
        case working
        /// The last turn ended (or failed) after Ángel last opened the thread, which is neither settled nor snoozed.
        case finished, failed
    }
    public var id: String
    public var title: String
    public var state: State
    /// Since when it is in this state (minutes ago).
    public var minutes: Int
    /// Agent time of the thread today (its turns).
    public var agentMinutes: Int
    public var project: TaskProject?
    public init(id: String, title: String, state: State, minutes: Int, agentMinutes: Int, project: TaskProject? = nil) {
        self.id = id; self.title = title; self.state = state; self.minutes = minutes; self.agentMinutes = agentMinutes; self.project = project
    }
    /// «Agente trabajando · 18 min», «Terminó, sin abrir · 6 min», «Falló, sin abrir · 6 min».
    public var stateText: String {
        let since = TaskAgentRow.duration(minutes)
        switch state {
        case .working: return "Agente trabajando · " + since
        case .finished: return "Terminó, sin abrir · " + since
        case .failed: return "Falló, sin abrir · " + since
        }
    }
    public var unopened: Bool { state != .working }
    /// «T3 · Budgy», «T3 · Sin proyecto».
    public var origin: String { "T3 · " + (project?.name ?? "Sin proyecto") }
    static func duration(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(max(0, rest)) min" }
        return rest == 0 ? "\(hours) h" : "\(hours) h " + String(format: "%02d", rest)
    }
}

/// One «En marcha» card: the state ring, the T3 title, its state, «T3 · Proyecto» and, when it has a result Ángel has
/// not seen, the warning ground and «Abrir en T3». A click anywhere opens the thread in T3.
final class TaskAgentRowView: NSView {
    private(set) var row: TaskAgentRow
    let style: TaskStyle
    var onOpen: (String) -> Void = { _ in }
    let open: TaskButton
    private var hovered = false { didSet { if hovered != oldValue { needsDisplay = true } } }
    static let padding: CGFloat = 12, inset: CGFloat = 12, titleLine: CGFloat = 18, metaLine: CGFloat = 15

    init(row: TaskAgentRow, style: TaskStyle) {
        self.row = row; self.style = style
        open = TaskButton(.quiet, title: "Abrir en T3", label: "Abrir «\(row.title)» en T3", style: style) {}
        super.init(frame: .zero)
        open.handler = { [weak self] in guard let self else { return }; onOpen(self.row.id) }
        addSubview(open)
        configure(row)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    func configure(_ row: TaskAgentRow) {
        self.row = row
        open.isHidden = !row.unopened
        open.setAccessibilityLabel("Abrir «\(row.title)» en T3")
        toolTip = row.title
        setAccessibilityElement(true); setAccessibilityRole(.group)
        setAccessibilityLabel("Hilo de T3 «\(row.title)», \(row.stateText), \(row.origin)")
        needsLayout = true; needsDisplay = true
    }

    var textX: CGFloat { Self.inset + 15 + 10 }
    var rightWidth: CGFloat { max(style.width("agente", style.font(11)), style.width(TaskAgentRow.duration(row.agentMinutes), style.digits(11))) }
    var preferredHeight: CGFloat {
        Self.padding + Self.titleLine + 3 + Self.metaLine * 2 + (row.unopened ? 6 + 24 : 0) + Self.padding
    }
    override func layout() {
        super.layout()
        let width = style.width("Abrir en T3", style.font(12)) + 18
        open.frame = NSRect(x: textX - 4, y: bounds.height - Self.padding - 24, width: width, height: 24)
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(continuousRect: bounds, radius: TaskRowView.radius)
        let ground = row.unopened ? style.alertBackground : style.card
        ground.setFill(); shape.fill()
        if hovered { style.soft.withAlphaComponent(row.unopened ? 0.35 : 1).setFill(); shape.fill() }
        let line = NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: TaskRowView.radius - 0.5); line.lineWidth = 1
        (row.unopened ? style.alertBorder : Theme.cardBorder(style.card)).setStroke(); line.stroke()
        // The ring: dashed while an agent works; a warm ring with a dot when a result waits unseen.
        let ring = NSRect(x: Self.inset, y: Self.padding + 1.5, width: 15, height: 15).insetBy(dx: 0.75, dy: 0.75)
        let circle = NSBezierPath(ovalIn: ring); circle.lineWidth = 1.5
        if row.unopened {
            style.postponed.setStroke(); circle.stroke()
            style.postponed.setFill(); NSBezierPath(ovalIn: NSRect(x: ring.midX - 2.5, y: ring.midY - 2.5, width: 5, height: 5)).fill()
        } else {
            circle.setLineDash([2.5, 2], count: 2, phase: 0); Theme.muted.setStroke(); circle.stroke()
        }
        let right = rightWidth, textWidth = bounds.width - textX - Self.inset - right - 8
        var y = Self.padding
        style.line(row.title, x: textX, top: y, width: textWidth, height: Self.titleLine, font: style.font(13, .medium), color: style.foreground)
        y += Self.titleLine + 3
        style.line(row.stateText, x: textX, top: y, width: textWidth, height: Self.metaLine, font: style.font(11.5, .medium),
                   color: row.unopened ? style.postponed : style.muted)
        y += Self.metaLine
        var x = textX
        if let project = row.project {
            project.draw(in: NSRect(x: x, y: y + (Self.metaLine - 14) / 2, width: 14, height: 14), radius: 4); x += 20
        }
        style.line(row.origin, x: x, top: y, width: textWidth - (x - textX), height: Self.metaLine, font: style.font(11.5), color: style.muted)
        style.line("agente", x: bounds.width - Self.inset - right, top: Self.padding, width: right, height: 14, font: style.font(11), color: Theme.muted, alignment: .right)
        style.line(TaskAgentRow.duration(row.agentMinutes), x: bounds.width - Self.inset - right, top: Self.padding + 14, width: right, height: 14,
                   font: style.digits(11), color: Theme.muted, alignment: .right)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect, .cursorUpdate], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func cursorUpdate(with event: NSEvent) { NSCursor.pointingHand.set() }
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onOpen(row.id) }
    }
    override func accessibilityPerformPress() -> Bool { onOpen(row.id); return true }
}
