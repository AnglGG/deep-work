import AppKit

/// Deadline flags under the day titles, above the grid: one compact flag per day,
/// «⚑ título · vence · origen» (+N when there are more; the help tag lists them all). Read-only: not a block,
/// no hours, nothing to drag. A click reveals its task in the organizer.
final class PlannerDeadlineFlags: NSView, NSViewToolTipOwner {
    static let top: CGFloat = 6, height: CGFloat = 22, inset: CGFloat = 0, minimumTitle: CGFloat = 40
    static let titleFont = NSFont.systemFont(ofSize: 12, weight: .semibold), font = NSFont.systemFont(ofSize: 12)
    static let flag = "⚑ "
    var deadlines: [PlannerDeadlineFlag] = [] { didSet { if deadlines != oldValue { refresh() } } }
    var columns: PlannerGeometry? { didSet { refresh() } }
    let palette = PlannerPalette()
    override var isFlipped: Bool { true }

    /// The flag of each visible day with a deadline: at-risk first, then by title.
    struct Flag: Equatable { var rect: NSRect; var first: PlannerDeadlineFlag; var all: [PlannerDeadlineFlag] }
    private(set) var flags: [Flag] = []

    static func order(_ lhs: PlannerDeadlineFlag, _ rhs: PlannerDeadlineFlag) -> Bool {
        lhs.atRisk != rhs.atRisk ? lhs.atRisk : lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
    }
    static func suffix(_ deadline: PlannerDeadlineFlag) -> String { " · vence · " + deadline.source }
    static func more(_ count: Int) -> String? { count > 1 ? "  +\(count - 1)" : nil }
    static func describe(_ deadline: PlannerDeadlineFlag) -> String {
        deadline.title + ", vence, " + deadline.source + (deadline.atRisk ? ", en riesgo" : "")
    }

    /// Title, suffix and «+N» as they fit in `room` (flag padding excluded): the title gives way first, then the suffix.
    static func pieces(_ first: PlannerDeadlineFlag, count: Int, room: CGFloat) -> (title: String, suffix: String?, more: String?) {
        let more = Self.more(count), moreWidth = more.map { PlannerText.width($0, font) } ?? 0
        let flagWidth = PlannerText.width(flag, font), suffix = Self.suffix(first), suffixWidth = PlannerText.width(suffix, font)
        let withSuffix = room - flagWidth - suffixWidth - moreWidth
        if withSuffix >= min(minimumTitle, PlannerText.width(first.title, titleFont)) {
            return (PlannerText.compactTitle(first.title, width: withSuffix, font: titleFont), suffix, more)
        }
        return (PlannerText.compactTitle(first.title, width: max(0, room - flagWidth - moreWidth), font: titleFont), nil, more)
    }

    private func refresh() {
        flags = []
        guard let columns else { needsDisplay = true; return }
        for (index, day) in columns.days.enumerated() {
            let due = deadlines.filter { $0.day == day }.sorted(by: Self.order)
            guard let first = due.first else { continue }
            let room = columns.itemSpan(index).width - Self.inset * 2 - 16
            let shown = Self.pieces(first, count: due.count, room: room)
            let width = PlannerText.width(Self.flag, Self.font) + PlannerText.width(shown.title, Self.titleFont)
                + (shown.suffix.map { PlannerText.width($0, Self.font) } ?? 0) + (shown.more.map { PlannerText.width($0, Self.font) } ?? 0) + 16
            let rect = NSRect(x: columns.columnX(index) + Self.inset, y: Self.top, width: min(width, columns.itemSpan(index).width - Self.inset * 2), height: Self.height)
            flags.append(Flag(rect: rect, first: first, all: due))
        }
        removeAllToolTips()
        // AppKit does not keep the owner: a text made here would be gone when the pointer asks for it.
        for flag in flags { addToolTip(flag.rect, owner: self, userData: nil) }
        setAccessibilityElement(!flags.isEmpty); setAccessibilityRole(.staticText)
        setAccessibilityLabel(flags.isEmpty ? nil : "Fechas límite: " + flags.flatMap(\.all).map(Self.describe).joined(separator: "; "))
        setAccessibilityCustomActions(flags.flatMap(\.all).filter { !$0.id.isEmpty }.map { task in
            NSAccessibilityCustomAction(name: "Mostrar " + Self.describe(task)) { [weak self] in self?.onOpen(task.id); return true }
        })
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        flags.first { $0.rect.contains(point) }?.all.map { "Vence: " + Self.describe($0) }.joined(separator: "\n") ?? ""
    }
    var onOpen: (String) -> Void = { _ in }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return flags.contains { $0.rect.contains(local) } ? self : nil
    }
    func menu(for flag: Flag) -> NSMenu {
        let menu = NSMenu()
        for task in flag.all {
            menu.addItem(PlannerMenuItem(task.title + " · " + task.source, key: "", modifiers: []) { [weak self] in self?.onOpen(task.id) })
        }
        return menu
    }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let flag = flags.first(where: { $0.rect.contains(point) }) else { return }
        if flag.all.count == 1 { onOpen(flag.first.id) }
        else { menu(for: flag).popUp(positioning: nil, at: NSPoint(x: flag.rect.minX, y: flag.rect.maxY), in: self) }
    }

    override func draw(_ dirtyRect: NSRect) {
        for flag in flags {
            let risk = flag.first.atRisk, path = NSBezierPath(roundedRect: flag.rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
            (risk ? palette.riskBackground : palette.background).setFill(); path.fill()
            (risk ? palette.deadlineRiskLine : palette.deadlineLine).setStroke(); path.lineWidth = 1; path.stroke()
            let shown = Self.pieces(flag.first, count: flag.all.count, room: flag.rect.width - 16)
            var x = flag.rect.minX + 8
            for (text, font, color) in [(Self.flag, Self.font, palette.foreground), (shown.title, Self.titleFont, palette.foreground),
                                        (shown.suffix ?? "", Self.font, palette.muted), (shown.more ?? "", Self.font, palette.muted)] where !text.isEmpty {
                PlannerText.draw(text, x: x, top: flag.rect.minY, height: flag.rect.height, font: font, color: color)
                x += PlannerText.width(text, font)
            }
        }
    }
}
