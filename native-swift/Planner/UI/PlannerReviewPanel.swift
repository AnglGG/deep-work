import AppKit

/// Planned outline against real fill, the same rule as the calendar blocks.
final class PlannerBar: NSView {
    var palette = PlannerPalette() { didSet { needsDisplay = true } }
    var planned = 0, real = 0, maximum = 0, outlined = true
    override func draw(_ dirtyRect: NSRect) {
        let total = max(1, maximum > 0 ? maximum : max(planned, real))
        let track = bounds.insetBy(dx: 0.75, dy: 0.75)
        if outlined {
            let plan = NSRect(x: track.minX, y: track.minY, width: track.width * CGFloat(min(planned, total)) / CGFloat(total), height: track.height)
            let path = NSBezierPath(continuousRect: plan, radius: 3); path.lineWidth = 1.5; PlannerPalette.deep.setStroke(); path.stroke()
            PlannerPalette.deep.withAlphaComponent(0.6).setFill()
        } else { palette.bar.setFill() }
        let width = track.width * CGFloat(min(real, total)) / CGFloat(total)
        if width > 0 { NSBezierPath(continuousRect: NSRect(x: track.minX, y: track.minY, width: width, height: track.height), radius: 3).fill() }
    }
}

/// «Semana · Repaso»: docked beside the week. Figures are inputs; «Mes» only swaps which figures are shown.
final class PlannerReviewPanel: NSView, NSTextFieldDelegate {
    var review: PlannerReview { didSet { render() } }
    var palette: PlannerPalette { didSet { applyPalette() } }
    var onAsk: (String) -> Void = { _ in }
    let period = PlannerSegments(["Semana", "Mes"], selected: 0, label: "Periodo del repaso")
    let scroll = NSScrollView(), content = PlannerFlippedView()
    let title = plannerLabel("Repaso", size: 13, weight: .semibold)
    let question = NSTextField()
    lazy var ask = PlannerButton("Preguntar", label: "Preguntar al historial") { [weak self] in self?.submit() }
    private(set) var rows: [(label: NSTextField, value: NSTextField, bar: PlannerBar?)] = []
    private(set) var comment = plannerLabel("", wraps: true)
    private var headings: [NSTextField] = []
    override var isFlipped: Bool { true }
    var figures: PlannerReview.Figures { period.selected == 0 ? review.week : review.month }

    init(review: PlannerReview, palette: PlannerPalette) {
        self.review = review; self.palette = palette
        super.init(frame: .zero)
        setAccessibilityRole(.group); setAccessibilityLabel("Semana · Repaso")
        scroll.documentView = content; scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay
        scroll.automaticallyAdjustsContentInsets = false
        addSubview(scroll); addSubview(title); addSubview(period)
        period.onSelect = { [weak self] _ in self?.render() }
        question.placeholderString = "Pregunta al historial"; question.delegate = self; question.focusRingType = .default
        question.setAccessibilityLabel("Preguntar al historial"); question.bezelStyle = .roundedBezel; question.font = NSFont.systemFont(ofSize: 12)
        question.target = self; question.action = #selector(submitField)
        content.addSubview(question); content.addSubview(ask); content.addSubview(comment)
        render()
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func submitField() { submit() }
    func submit() {
        let text = question.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        onAsk(text); question.stringValue = ""
    }

    func render() {
        rows.forEach { $0.label.removeFromSuperview(); $0.value.removeFromSuperview(); $0.bar?.removeFromSuperview() }
        headings.forEach { $0.removeFromSuperview() }; rows = []; headings = []
        let f = figures, d = PlannerText.duration
        func row(_ name: String, _ value: String, bar: PlannerBar? = nil) {
            let label = plannerLabel(name, size: 11), field = plannerLabel(value, size: 13, weight: .medium)
            field.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium); field.alignment = .right
            for view in [label, field, bar].compactMap({ $0 }) { content.addSubview(view) }
            bar?.setAccessibilityElement(false)
            rows.append((label, field, bar))
        }
        let deep = PlannerBar(); deep.planned = f.deepPlanned; deep.real = f.deepReal; deep.maximum = max(f.deepPlanned, f.deepReal)
        row("Profundo", d(f.deepReal) + " de " + d(f.deepPlanned), bar: deep)
        rows[0].value.setAccessibilityLabel("Profundo, real frente a previsto: " + d(f.deepReal) + " de " + d(f.deepPlanned))
        row("Tareas hechas", "\(f.tasksDone)")
        row("iPhone", d(f.iPhone))
        row("Rutinas hechas", "\(f.routinesDone) de \(f.routinesTotal)")
        let heading = plannerLabel("Por proyecto", size: 11, weight: .semibold); content.addSubview(heading); headings.append(heading)
        let top = f.projects.map(\.minutes).max() ?? 0
        for project in f.projects.sorted(by: { $0.minutes > $1.minutes }) {
            let bar = PlannerBar(); bar.outlined = false; bar.real = project.minutes; bar.maximum = top
            row([project.source, project.name].compactMap { $0 }.joined(separator: PlannerText.separator), d(project.minutes), bar: bar)
        }
        if f.projects.isEmpty { row("Sin tiempo registrado en proyectos", "") }
        let commentHeading = plannerLabel("Comentario de la IA", size: 11, weight: .semibold); content.addSubview(commentHeading); headings.append(commentHeading)
        comment.stringValue = review.comment ?? "La IA todavía no ha comentado este periodo."
        applyPalette(); needsLayout = true
    }
    private func applyPalette() {
        period.palette = palette; ask.palette = palette
        title.textColor = palette.foreground; comment.textColor = review.comment == nil ? palette.muted : palette.foreground
        for row in rows { row.label.textColor = palette.muted; row.value.textColor = palette.foreground; row.bar?.palette = palette }
        headings.forEach { $0.textColor = palette.foreground }
        question.textColor = palette.foreground
        needsDisplay = true
    }
    override func layout() {
        super.layout()
        let inset: CGFloat = 16, width = bounds.width - inset * 2
        title.frame = NSRect(x: inset, y: 14, width: 80, height: 18)
        let periodWidth = period.fittingWidth
        period.frame = NSRect(x: bounds.width - inset - periodWidth, y: 8, width: periodWidth, height: 28)
        scroll.frame = NSRect(x: 0, y: 44, width: bounds.width, height: bounds.height - 44)
        var y: CGFloat = 4
        for (index, row) in rows.enumerated() {
            // Rows 0–3 are the period figures; «Por proyecto» heads the rest (there is always one row).
            if index == 4 { headings[0].frame = NSRect(x: inset, y: y + 6, width: width, height: 16); y += 28 }
            // The figure is never cut: the label gives way first.
            let valueWidth = min(width - 56, max(48, PlannerText.width(row.value.stringValue, NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)) + 4))
            row.label.frame = NSRect(x: inset, y: y + 2, width: width - valueWidth - 6, height: 15)
            row.value.frame = NSRect(x: inset + width - valueWidth, y: y, width: valueWidth, height: 18)
            y += 22
            if let bar = row.bar { bar.frame = NSRect(x: inset, y: y, width: width, height: index < 4 ? 10 : 6); y += bar.frame.height + 12 } else { y += 8 }
        }
        headings[1].frame = NSRect(x: inset, y: y + 8, width: width, height: 16); y += 28
        let commentHeight = ceil(comment.sizeThatFits(NSSize(width: width, height: 1000)).height)
        comment.preferredMaxLayoutWidth = width
        comment.frame = NSRect(x: inset, y: y, width: width, height: commentHeight); y += commentHeight + 16
        let askWidth = ask.fittingWidth
        question.frame = NSRect(x: inset, y: y, width: width - askWidth - 8, height: 28)
        ask.frame = NSRect(x: inset + width - askWidth, y: y, width: askWidth, height: 28); y += 44
        content.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(y, scroll.frame.height))
    }
    override func draw(_ dirtyRect: NSRect) {
        palette.panel.setFill(); bounds.fill()
        palette.line.setFill(); NSRect(x: 0, y: 0, width: 1, height: bounds.height).fill()
    }
}

final class PlannerFlippedView: NSView {
    /// What the view paints itself, when its owner draws into it (the day review's text).
    var drawing: (() -> Void)?
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { drawing?() }
}
