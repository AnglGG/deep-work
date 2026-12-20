import AppKit

/// «Repaso del día», docked beside Día and 3 días. Three steps in one column: the overdue tasks (Hoy, Otro día ▾ or
/// Borrar each), the deadlines whose free time no longer covers them, and the day's load while tasks are dragged
/// onto the calendar. Values come worded (`PlannerDayReview`); every answer leaves through a closure.
final class PlannerDayReviewPanel: NSView {
    var review: PlannerDayReview { didSet { if review != oldValue { rebuild() } } }
    var onOverdue: (String, PlannerOverdueAction) -> Void = { _, _ in }
    var onEstimate: (String, Int) -> Void = { _, _ in }
    var onSlot: (Date) -> Void = { _ in }
    private(set) var slotButtons: [String: BlockButton] = [:]
    var onClose: () -> Void = {}
    let scroll = NSScrollView(), content = PlannerFlippedView()
    lazy var close = BlockButton("", style: .icon(.x), label: "Cerrar el repaso") { [weak self] in self?.onClose() }
    lazy var done = BlockButton("Listo", style: .primary, label: "Terminar el repaso") { [weak self] in self?.onClose() }
    /// Per overdue task: Hoy, Otro día ▾, Borrar; per deadline without estimate: Estimar ▾.
    private(set) var overdueButtons: [String: [BlockButton]] = [:]
    private(set) var estimateButtons: [String: BlockButton] = [:]
    /// What `draw` writes, laid out once per layout: text, font, colour, origin in `content`.
    private var texts: [(String, NSFont, NSColor, NSPoint)] = []
    override var isFlipped: Bool { true }
    static let inset: CGFloat = 16
    static let titleFont = NSFont.systemFont(ofSize: 13, weight: .semibold), headFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    static let rowFont = NSFont.systemFont(ofSize: 13, weight: .medium), smallFont = NSFont.systemFont(ofSize: 11)
    static let estimates = [60, 120, 240, 480, 720]

    init(review: PlannerDayReview) {
        self.review = review
        super.init(frame: .zero)
        setAccessibilityRole(.group); setAccessibilityLabel("Repaso del día")
        scroll.documentView = content; scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay
        scroll.automaticallyAdjustsContentInsets = false
        content.drawing = { [weak self] in self?.drawContent() }
        addSubview(scroll); addSubview(close)
        content.addSubview(done)
        rebuild()
    }
    required init?(coder: NSCoder) { fatalError() }

    func rebuild() {
        overdueButtons.values.flatMap { $0 }.forEach { $0.removeFromSuperview() }
        estimateButtons.values.forEach { $0.removeFromSuperview() }
        slotButtons.values.forEach { $0.removeFromSuperview() }
        slotButtons = [:]; overdueButtons = [:]; estimateButtons = [:]
        for deadline in review.deadlines where !deadline.slots.isEmpty {
            let slots = deadline.slots, id = deadline.id
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "es_ES"); formatter.dateFormat = "EEE d · HH:mm"
            func interval(_ gap: DateInterval) -> String {
                formatter.string(from: gap.start) + " – " + PlannerText.clock(gap.end, .current)
            }
            let button = BlockButton(interval(slots[0]), style: .bordered, label: "Ver huecos para " + deadline.title + ", " + interval(slots[0])) { [weak self] in
                guard let self, let button = slotButtons[id] else { return }
                if slots.count == 1 { onSlot(slots[0].start); return }
                let menu = NSMenu()
                for gap in slots {
                    menu.addItem(PlannerMenuItem(interval(gap), key: "", modifiers: [], run: { [weak self] in self?.onSlot(gap.start) }))
                }
                menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height), in: button)
            }
            if slots.count > 1 { button.trailing = "▾" }
            button.font13 = NSFont.systemFont(ofSize: 12)
            content.addSubview(button); slotButtons[id] = button
        }
        for task in review.overdue {
            let id = task.id
            let today = BlockButton("Hoy", style: .bordered, label: "«\(task.title)» para hoy") { [weak self] in self?.onOverdue(id, .today) }
            let later = BlockButton("Otro día", style: .bordered, label: "Mover «\(task.title)» a otro día") { [weak self] in self?.showLater(id) }
            later.trailing = "▾"
            let delete = BlockButton("Borrar", style: .bordered, label: "Borrar «\(task.title)»") { [weak self] in self?.onOverdue(id, .delete) }
            for button in [today, later, delete] { button.font13 = NSFont.systemFont(ofSize: 12); content.addSubview(button) }
            overdueButtons[id] = [today, later, delete]
        }
        for deadline in review.deadlines where deadline.needsEstimate {
            let id = deadline.id
            let button = BlockButton("Estimar", style: .bordered, label: "Estimar «\(deadline.title)»") { [weak self] in self?.showEstimates(id) }
            button.trailing = "▾"; button.font13 = NSFont.systemFont(ofSize: 12)
            content.addSubview(button); estimateButtons[id] = button
        }
        needsLayout = true; content.needsDisplay = true
    }

    /// «Otro día ▾»: mañana, la semana que viene, o soltarla (sin fecha).
    func laterMenu(_ id: String) -> NSMenu {
        let menu = NSMenu()
        for (title, action) in [("Mañana", PlannerOverdueAction.tomorrow), ("La semana que viene", .nextWeek), ("Soltar (sin fecha)", .inbox)] {
            menu.addItem(PlannerMenuItem(title, key: "", modifiers: [], run: { [weak self] in self?.onOverdue(id, action) }))
        }
        return menu
    }
    func estimateMenu(_ id: String) -> NSMenu {
        let menu = NSMenu()
        for minutes in Self.estimates {
            menu.addItem(PlannerMenuItem(PlannerText.duration(minutes), key: "", modifiers: [], run: { [weak self] in self?.onEstimate(id, minutes) }))
        }
        return menu
    }
    private func showLater(_ id: String) {
        guard let button = overdueButtons[id]?[1] else { return }
        laterMenu(id).popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
    }
    private func showEstimates(_ id: String) {
        guard let button = estimateButtons[id] else { return }
        estimateMenu(id).popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
    }

    override func layout() {
        super.layout()
        let inset = Self.inset, width = bounds.width - inset * 2
        close.frame = NSRect(x: bounds.width - 8 - 28, y: 8, width: 28, height: 28)
        scroll.frame = NSRect(x: 0, y: 44, width: bounds.width, height: max(0, bounds.height - 44))
        texts = []
        func text(_ value: String, _ font: NSFont, _ color: NSColor, _ x: CGFloat, _ y: CGFloat, width: CGFloat) {
            texts.append((PlannerText.ellipsized(value, width: width, font: font), font, color, NSPoint(x: x, y: y)))
        }
        func wrapped(_ value: String, _ font: NSFont, _ color: NSColor, _ y: inout CGFloat) {
            for line in BlockText.lines(value, width: width, font: font) { texts.append((line, font, color, NSPoint(x: inset, y: y))); y += 16 }
        }
        var y: CGFloat = 4
        func deadlines() {
            guard !review.deadlines.isEmpty else { return }
            text("Entregas", Self.headFont, Theme.text, inset, y, width: width); y += 22
            for deadline in review.deadlines {
                text(deadline.title, Self.rowFont, Theme.text, inset, y, width: width); y += 18
                text(deadline.when, Self.smallFont, Theme.text2, inset, y, width: width); y += 16
                wrapped(deadline.note, Self.smallFont, deadline.risk ? Theme.warnText : Theme.text2, &y)
                if let distribution = deadline.distribution { wrapped(distribution, Self.headFont, Theme.text, &y) }
                for button in [slotButtons[deadline.id], estimateButtons[deadline.id]].compactMap({ $0 }) {
                    button.frame = NSRect(x: inset, y: y + 2, width: min(width, button.fittingWidth), height: 24); y += 28
                }
                y += 12
            }
        }
        let urgent = review.deadlines.contains(where: \.risk)
        if urgent { deadlines() }
        if !review.overdue.isEmpty {
            text("Vencidas · \(review.overdue.count)", Self.headFont, Theme.text, inset, y, width: width); y += 22
            for task in review.overdue {
                text(task.title, Self.rowFont, Theme.text, inset, y, width: width); y += 18
                if !task.meta.isEmpty { text(task.meta, Self.smallFont, Theme.text2, inset, y, width: width); y += 16 }
                var x = inset
                for button in overdueButtons[task.id] ?? [] {
                    let w = button.fittingWidth - 6
                    button.frame = NSRect(x: x, y: y + 2, width: w, height: 24); x += w + 6
                }
                y += 38
            }
        }
        if !urgent { deadlines() }
        text("Planifica hoy", Self.headFont, Theme.text, inset, y, width: width); y += 22
        if !review.load.isEmpty { text(review.load, Self.smallFont, Theme.text, inset, y, width: width); y += 18 }
        if let over = review.over { wrapped(over, Self.smallFont, Theme.warnText, &y) }
        wrapped("Arrastra tareas a un bloque o a un hueco libre del calendario. Cada bloque admite todas las tareas en paralelo que necesites.",
                Self.smallFont, Theme.text2, &y)
        y += 10
        done.frame = NSRect(x: inset, y: y, width: done.fittingWidth, height: 32); y += 32 + 16
        content.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: max(y, scroll.frame.height))
        content.needsDisplay = true
    }
    private func drawContent() {
        for (value, font, color, point) in texts { BlockText.draw(value, at: point, font: font, color: color) }
    }
    override func draw(_ dirtyRect: NSRect) {
        Theme.aside.setFill(); bounds.fill()
        Theme.line.setFill(); NSRect(x: 0, y: 0, width: 1, height: bounds.height).fill()
        BlockText.draw("Repaso del día", at: NSPoint(x: Self.inset, y: 14), font: Self.titleFont, color: Theme.text)
    }
    /// The words of the panel in order (VoiceOver and checks).
    var spoken: [String] { texts.map(\.0) }
}
