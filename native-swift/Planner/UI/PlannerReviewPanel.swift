import AppKit

/// Planned outline against real fill, the same rule as the calendar blocks. `hatched`: agent time (T3 turns), grey
/// stripes inside a grey outline, so it never reads as Ángel's own time.
final class PlannerBar: NSView {
    var palette = PlannerPalette() { didSet { needsDisplay = true } }
    var planned = 0, real = 0, maximum = 0, outlined = true, hatched = false, faint = false
    override func draw(_ dirtyRect: NSRect) {
        let total = max(1, maximum > 0 ? maximum : max(planned, real))
        let track = bounds.insetBy(dx: 0.75, dy: 0.75)
        let width = track.width * CGFloat(min(real, total)) / CGFloat(total)
        if hatched {
            guard width > 0 else { return }
            let rect = NSRect(x: track.minX, y: track.minY, width: max(width, 3), height: track.height)
            PlannerOverlay.hatch(rect, color: palette.agent, period: 4, radius: 3)
            let path = NSBezierPath(continuousRect: rect, radius: 3); path.lineWidth = 1; palette.agent.setStroke(); path.stroke()
            return
        }
        if outlined {
            let plan = NSRect(x: track.minX, y: track.minY, width: track.width * CGFloat(min(planned, total)) / CGFloat(total), height: track.height)
            let path = NSBezierPath(continuousRect: plan, radius: 3); path.lineWidth = 1.5; PlannerPalette.deep.setStroke(); path.stroke()
            PlannerPalette.deep.withAlphaComponent(0.6).setFill()
        } else { (faint ? palette.bar.withAlphaComponent(0.27) : palette.bar).setFill() }
        if width > 0 { NSBezierPath(continuousRect: NSRect(x: track.minX, y: track.minY, width: width, height: track.height), radius: 3).fill() }
    }
}

/// «Tu tiempo» and «agentes trabajando» side by side: two cards that are never added together.
final class PlannerFigureCard: NSView {
    var palette = PlannerPalette() { didSet { needsDisplay = true } }
    var value = "", label = "", agent = false
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: 8)
        palette.background.setFill(); shape.fill(); shape.lineWidth = 1; palette.border.setStroke(); shape.stroke()
        (value as NSString).draw(at: NSPoint(x: 10, y: 6), withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 17, weight: .semibold), .foregroundColor: palette.foreground])
        let swatch = NSRect(x: 10, y: 34, width: 12, height: 8)
        if agent {
            PlannerOverlay.hatch(swatch, color: palette.agent, period: 3, radius: 2)
            let path = NSBezierPath(continuousRect: swatch.insetBy(dx: 0.5, dy: 0.5), radius: 2); path.lineWidth = 1; palette.agent.setStroke(); path.stroke()
        } else { palette.bar.setFill(); NSBezierPath(continuousRect: swatch, radius: 2).fill() }
        // A narrow panel keeps the first word («agentes»): the swatch already says which figure it is.
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: palette.muted]
        let fits = (label as NSString).size(withAttributes: attributes).width <= bounds.width - 27 - 8
        let shown = fits ? label : (label.components(separatedBy: " ").first ?? label)
        (shown as NSString).draw(at: NSPoint(x: 27, y: 30), withAttributes: attributes)
    }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? { label + ": " + value }
}

/// «La semana»: per project and day, Ángel's sessions (solid) over the agents' turns (hatched), placed by time of day.
final class PlannerWeekStrip: NSView {
    var palette = PlannerPalette() { didSet { needsDisplay = true } }
    var strip: [PlannerReview.Strip] = [], days: [String] = []
    static let nameWidth: CGFloat = 84, row: CGFloat = 20, head: CGFloat = 16
    override var isFlipped: Bool { true }
    var preferredHeight: CGFloat { strip.isEmpty ? 0 : Self.head + CGFloat(strip.count) * Self.row }
    override func draw(_ dirtyRect: NSRect) {
        guard !days.isEmpty else { return }
        let cell = (bounds.width - Self.nameWidth - CGFloat(days.count - 1) * 4) / CGFloat(days.count)
        let small: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10.5), .foregroundColor: palette.muted]
        for (index, day) in days.enumerated() {
            let x = Self.nameWidth + CGFloat(index) * (cell + 4), width = (day as NSString).size(withAttributes: small).width
            (day as NSString).draw(at: NSPoint(x: x + (cell - width) / 2, y: 0), withAttributes: small)
        }
        let tail = NSMutableParagraphStyle(); tail.lineBreakMode = .byTruncatingTail
        for (row, project) in strip.enumerated() {
            let y = Self.head + CGFloat(row) * Self.row
            var x: CGFloat = 0
            if let logo = project.logo {
                NSGraphicsContext.saveGraphicsState(); NSBezierPath(continuousRect: NSRect(x: 0, y: y + 1, width: 14, height: 14), radius: 4).addClip()
                logo.draw(in: NSRect(x: 0, y: y + 1, width: 14, height: 14), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                NSGraphicsContext.restoreGraphicsState(); x = 18
            }
            (project.name as NSString).draw(with: NSRect(x: x, y: y + 1, width: Self.nameWidth - x - 4, height: 15), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: palette.muted, .paragraphStyle: tail])
            for index in days.indices {
                let box = NSRect(x: Self.nameWidth + CGFloat(index) * (cell + 4), y: y, width: cell, height: 16)
                palette.soft.withAlphaComponent(0.6).setFill(); NSBezierPath(continuousRect: box, radius: 3).fill()
                for span in index < project.agents.count ? project.agents[index] : [] {
                    let rect = NSRect(x: box.minX + box.width * span.lowerBound, y: box.minY, width: max(2, box.width * (span.upperBound - span.lowerBound)), height: box.height)
                    PlannerOverlay.hatch(rect, color: palette.agent, period: 4, radius: 3)
                    let path = NSBezierPath(continuousRect: rect.insetBy(dx: 0.5, dy: 0.5), radius: 3); path.lineWidth = 1; palette.agent.setStroke(); path.stroke()
                }
                palette.bar.setFill()
                for span in index < project.you.count ? project.you[index] : [] {
                    NSBezierPath(continuousRect: NSRect(x: box.minX + box.width * span.lowerBound, y: box.minY + 5,
                        width: max(2, box.width * (span.upperBound - span.lowerBound)), height: box.height - 10), radius: 2).fill()
                }
            }
        }
    }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .image }
    override func accessibilityLabel() -> String? { "Tiempo tuyo y de agentes por proyecto y día" }
}

/// «Semana · Repaso»: docked beside the week. Figures are inputs; «Mes» only swaps which figures are shown.
final class PlannerReviewPanel: NSView {
    var review: PlannerReview { didSet { render() } }
    var palette: PlannerPalette { didSet { applyPalette() } }
    var onAsk: (String) -> Void = { _ in }
    let period = PlannerSegments(["Semana", "Mes"], selected: 0, label: "Periodo del repaso")
    let scroll = NSScrollView(), content = PlannerFlippedView()
    let title = plannerLabel("Repaso", size: 13, weight: .semibold)
    let you = PlannerFigureCard(), agents = PlannerFigureCard()
    let strip = PlannerWeekStrip()
    /// The suggested questions: each opens the AI panel with it.
    private(set) var questions: [PlannerButton] = []
    let foot = plannerLabel("Abren el panel de la IA. Para preguntar otra cosa, ⌘K.", size: 11, wraps: true)
    private(set) var rows: [(label: NSTextField, value: NSTextField, bar: PlannerBar?)] = []
    /// Agents' bar of each project row (hatched), by row index.
    private(set) var agentBars: [Int: PlannerBar] = [:]
    private(set) var comment = plannerLabel("", wraps: true)
    private(set) var wait = plannerLabel("", wraps: true)
    let waitBox = PlannerWaitBox()
    private var headings: [NSTextField] = []
    /// Index of the first project row (rows before it are the period figures).
    private var firstProject = 4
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
        agents.agent = true
        for view in [you, agents, strip, comment, waitBox, wait, foot] as [NSView] { content.addSubview(view) }
        render()
    }
    required init?(coder: NSCoder) { fatalError() }

    func render() {
        rows.forEach { $0.label.removeFromSuperview(); $0.value.removeFromSuperview(); $0.bar?.removeFromSuperview() }
        agentBars.values.forEach { $0.removeFromSuperview() }
        headings.forEach { $0.removeFromSuperview() }; rows = []; headings = []; agentBars = [:]
        questions.forEach { $0.removeFromSuperview() }
        let f = figures, d = PlannerText.duration
        you.value = d(f.you); you.label = "tu tiempo"
        agents.value = d(f.agents); agents.label = "agentes trabajando"
        func row(_ name: String, _ value: String, bar: PlannerBar? = nil) {
            let label = plannerLabel(name, size: 11), field = plannerLabel(value, size: 13, weight: .medium)
            field.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium); field.alignment = .right
            for view in [label, field, bar].compactMap({ $0 }) { content.addSubview(view) }
            bar?.setAccessibilityElement(false)
            rows.append((label, field, bar))
        }
        func heading(_ text: String) { let label = plannerLabel(text, size: 11, weight: .semibold); content.addSubview(label); headings.append(label) }
        let deep = PlannerBar(); deep.planned = f.deepPlanned; deep.real = f.deepReal; deep.maximum = max(f.deepPlanned, f.deepReal)
        row("Profundo", d(f.deepReal) + " de " + d(f.deepPlanned), bar: deep)
        rows[0].value.setAccessibilityLabel("Profundo, real frente a previsto: " + d(f.deepReal) + " de " + d(f.deepPlanned))
        row("Tareas hechas", "\(f.tasksDone)")
        row("iPhone", d(f.iPhone))
        row("Rutinas hechas", "\(f.routinesDone) de \(f.routinesTotal)")
        firstProject = rows.count
        wait.isHidden = f.waited == 0; waitBox.isHidden = wait.isHidden
        wait.stringValue = "Esperaron tu respuesta " + d(f.waited) + "." + (f.waitNote.map { " " + $0 } ?? "")
        heading("Por proyecto")
        let top = f.projects.map { max($0.minutes, $0.agentMinutes) }.max() ?? 0
        let order = f.projects.filter { !$0.mixed }.sorted { ($0.minutes + $0.agentMinutes, $1.name) > ($1.minutes + $1.agentMinutes, $0.name) }
            + f.projects.filter(\.mixed)
        for project in order {
            let bar = PlannerBar(); bar.outlined = false; bar.real = project.minutes; bar.maximum = top; bar.faint = project.mixed
            let name = project.mixed ? project.name : [project.source, project.name].compactMap { $0 }.joined(separator: PlannerText.separator)
            let value = f.agents > 0 ? d(project.minutes) + PlannerText.separator + (project.mixed || project.agentMinutes == 0 ? "—" : d(project.agentMinutes)) : d(project.minutes)
            row(name, value, bar: bar)
            rows[rows.count - 1].value.setAccessibilityLabel(name + ": tú " + d(project.minutes) + (project.mixed ? "" : ", agentes " + d(project.agentMinutes)))
            if f.agents > 0, !project.mixed {
                let agent = PlannerBar(); agent.hatched = true; agent.real = project.agentMinutes; agent.maximum = top
                agent.setAccessibilityElement(false); content.addSubview(agent); agentBars[rows.count - 1] = agent
            }
        }
        if f.projects.isEmpty { row("Sin tiempo registrado en proyectos", "") }
        strip.strip = f.strip; strip.days = f.days; strip.isHidden = f.strip.isEmpty
        if !f.strip.isEmpty { heading("La semana") }
        heading("Comentario de la IA")
        comment.stringValue = review.comment ?? "La IA todavía no ha comentado este periodo."
        questions = review.questions.map { text in
            let button = PlannerButton(text, label: text) { [weak self] in self?.onAsk(text) }; button.chip = true
            content.addSubview(button); return button
        }
        foot.isHidden = questions.isEmpty
        applyPalette(); needsLayout = true
    }
    private func applyPalette() {
        period.palette = palette
        title.textColor = palette.foreground; comment.textColor = review.comment == nil ? palette.muted : palette.foreground
        for row in rows { row.label.textColor = palette.muted; row.value.textColor = palette.foreground; row.bar?.palette = palette }
        agentBars.values.forEach { $0.palette = palette }
        headings.forEach { $0.textColor = palette.foreground }
        for card in [you, agents] { card.palette = palette }
        strip.palette = palette; questions.forEach { $0.palette = palette }
        wait.textColor = palette.distraction; foot.textColor = palette.muted; waitBox.palette = palette
        needsDisplay = true; wait.needsDisplay = true
    }
    override func layout() {
        super.layout()
        let inset: CGFloat = 16, width = bounds.width - inset * 2
        title.frame = NSRect(x: inset, y: 14, width: 80, height: 18)
        let periodWidth = period.fittingWidth
        period.frame = NSRect(x: bounds.width - inset - periodWidth, y: 8, width: periodWidth, height: 28)
        scroll.frame = NSRect(x: 0, y: 44, width: bounds.width, height: bounds.height - 44)
        var y: CGFloat = 4
        let half = (width - 10) / 2
        you.frame = NSRect(x: inset, y: y, width: half, height: 50); agents.frame = NSRect(x: inset + half + 10, y: y, width: half, height: 50)
        y += 50 + 10
        var heading = 0
        func place(_ label: NSTextField, extra: CGFloat = 8) { label.frame = NSRect(x: inset, y: y + extra, width: width, height: 16); y += extra + 20 }
        for (index, row) in rows.enumerated() {
            if index == firstProject {
                if !wait.isHidden {
                    wait.preferredMaxLayoutWidth = width - 20
                    let height = ceil(wait.sizeThatFits(NSSize(width: width - 20, height: 1000)).height)
                    wait.frame = NSRect(x: inset + 10, y: y + 9, width: width - 20, height: height); y += height + 18 + 4
                    waitBox.frame = wait.frame.insetBy(dx: -10, dy: -9)
                }
                place(headings[heading]); heading += 1
            }
            // The figure is never cut: the label gives way first.
            let valueWidth = min(width - 56, max(48, PlannerText.width(row.value.stringValue, NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)) + 4))
            row.label.frame = NSRect(x: inset, y: y + 2, width: width - valueWidth - 6, height: 15)
            row.value.frame = NSRect(x: inset + width - valueWidth, y: y, width: valueWidth, height: 18)
            y += 22
            if let bar = row.bar {
                let project = index >= firstProject
                bar.frame = NSRect(x: inset, y: y, width: width, height: project ? 6 : 10); y += bar.frame.height
                if let agent = agentBars[index] { agent.frame = NSRect(x: inset, y: y + 2, width: width, height: 7); y += 9 }
                y += 12
            } else { y += 8 }
        }
        if !strip.isHidden {
            place(headings[heading]); heading += 1
            strip.frame = NSRect(x: inset, y: y, width: width, height: strip.preferredHeight); y += strip.preferredHeight + 8
        }
        place(headings[heading])
        let commentHeight = ceil(comment.sizeThatFits(NSSize(width: width, height: 1000)).height)
        comment.preferredMaxLayoutWidth = width
        comment.frame = NSRect(x: inset, y: y, width: width, height: commentHeight); y += commentHeight + 12
        for button in questions {
            button.frame = NSRect(x: inset, y: y, width: width, height: 30); y += 36
        }
        if !foot.isHidden {
            foot.preferredMaxLayoutWidth = width
            foot.frame = NSRect(x: inset, y: y + 4, width: width, height: ceil(foot.sizeThatFits(NSSize(width: width, height: 100)).height)); y = foot.frame.maxY + 16
        }
        content.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(y, scroll.frame.height))
        needsDisplay = true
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

/// The warning box behind «Esperaron tu respuesta».
final class PlannerWaitBox: NSView {
    var palette = PlannerPalette() { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: 8)
        palette.distractionFill.setFill(); shape.fill(); shape.lineWidth = 1; palette.warnLine.setStroke(); shape.stroke()
    }
}
