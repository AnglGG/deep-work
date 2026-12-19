import AppKit

/// «Bloque» in the tabbed notch: a context line (project · planned length), the title, a large clock with «restantes»,
/// a slim bar of the time worked and one row of controls (Pausar/Reanudar · +15 min, Terminar bloque on the right);
/// under them the block's checklist (a circle completes a task) and what comes next («Después · 16:00 Escribir
/// memoria»). The session's state («● En curso», «⏸ En pausa», «Descanso») and the ··· menu («Descartar bloque») sit
/// at the right of the tab bar.
extension ShellNotchView {
    static let blockContext: CGFloat = 16, blockTitle: CGFloat = 20, blockTimer: CGFloat = 40, blockBar: CGFloat = 4, blockButtons: CGFloat = 32
    /// Widths of the fixed buttons, so pausing never moves the row.
    static let toggleWidth: CGFloat = 112, extendWidth: CGFloat = 104
    static let blockTaskRow: CGFloat = 26
    /// Offsets inside the content: context 0, title 18, the clock 8 under it, the bar 8 under the clock, the buttons 16 under the bar.
    var blockTimerTop: CGFloat { 18 + Self.blockTitle + 8 }
    var blockBarTop: CGFloat { blockTimerTop + Self.blockTimer + 8 }
    var blockButtonsTop: CGFloat { blockBarTop + Self.blockBar + 16 }
    /// The checklist starts 14 pt under the buttons; «Después» 6 pt under it (or where it would start).
    var blockTasksTop: CGFloat { blockButtonsTop + Self.blockButtons + 14 }
    var blockTaskRows: Int { min(feed.blockTasks.count, ShellNotchFeed.blockTaskLimit) + (feed.moreBlockTasks > 0 ? 1 : 0) }
    var blockNextTop: CGFloat { blockTasksTop + CGFloat(blockTaskRows) * Self.blockTaskRow + (blockTaskRows > 0 ? 6 : 0) }
    var blockHeight: CGFloat {
        if feed.nextBlock != nil { return blockNextTop + 16 }
        return blockTaskRows > 0 ? blockTasksTop + CGFloat(blockTaskRows) * Self.blockTaskRow : blockButtonsTop + Self.blockButtons
    }
    /// The title is the task being worked on when there is one; the session's objective then goes to the context line.
    var blockTitleText: String { (feed.blockTask?.isEmpty == false ? feed.blockTask : nil) ?? state.presentation.objective }
    var blockContextText: String {
        let p = state.presentation
        let length = p.planned.isEmpty ? (p.mode == "stopwatch" ? "Cronómetro" : "") : p.planned
        let parts = (feed.blockTask?.isEmpty == false ? [p.objective] : []) + [length]
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    /// Paused by hand (not on a break).
    var blockPaused: Bool { state.presentation.phase == "paused" && state.presentation.rest == nil }

    func drawBlock() {
        let p = state.presentation, left = contentLeft, width = contentWidth, top = contentTop
        drawBlockStatus()
        NotchText.draw(blockContextText, in: NSRect(x: left, y: top, width: width, height: Self.blockContext), size: 12, weight: .regular,
                       alpha: 0.6, color: Theme.white)
        NotchText.draw(blockTitleText, in: NSRect(x: left, y: top + 18, width: width, height: Self.blockTitle), size: 15, weight: .semibold,
                       color: Theme.white)
        // The clock large, what it counts beside it on its baseline.
        let timerTop = top + blockTimerTop
        let clockFont = NSFont.monospacedDigitSystemFont(ofSize: 38, weight: .semibold)
        let clockWidth = ceil((p.clock as NSString).size(withAttributes: [.font: clockFont]).width)
        NotchText.draw(p.clock, in: NSRect(x: left - 1, y: timerTop - 4, width: clockWidth + 4, height: Self.blockTimer + 6), size: 38, weight: .semibold,
                       alpha: blockPaused ? 0.8 : 1, monospaced: true, color: Theme.white)
        let counts = p.rest.map { "Descanso · " + $0 } ?? (p.overtime ? "de más" : p.mode == "stopwatch" ? "transcurridos" : "restantes")
        NotchText.draw(counts, in: NSRect(x: left + clockWidth + 8, y: timerTop + 21, width: width - clockWidth - 8, height: 16), size: 12, weight: .regular,
                       alpha: 0.6, color: Theme.white)
        // The bar: time worked of the planned (the hour, in stopwatch mode), as Música's; paused, it greys.
        let bar = NSRect(x: left, y: top + blockBarTop, width: width, height: Self.blockBar)
        Theme.white.withAlphaComponent(0.38).setFill(); NSBezierPath(roundedRect: bar, xRadius: 2, yRadius: 2).fill()
        let fraction = CGFloat(p.fraction ?? 0)
        if fraction > 0 {
            (p.overtime ? Theme.warnText : Theme.white).withAlphaComponent(p.phase == "paused" ? 0.71 : 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: bar.minX, y: bar.minY, width: max(4, bar.width * fraction), height: bar.height), xRadius: 2, yRadius: 2).fill()
        }
        // The checklist: the task in focus semibold, a done one struck through; «y N más» after the last.
        for (index, task) in feed.blockTasks.prefix(ShellNotchFeed.blockTaskLimit).enumerated() {
            let y = top + blockTasksTop + CGFloat(index) * Self.blockTaskRow
            let focus = !task.done && (feed.activeTaskID.map { task.id == $0 } ?? (task.title == feed.blockTask))
            NotchText.draw(task.title, in: NSRect(x: left + 28, y: y + 4, width: width - 28, height: 18), size: 13,
                           weight: focus ? .semibold : .medium, alpha: task.done ? 0.5 : 1, color: Theme.white, strike: task.done)
        }
        if feed.moreBlockTasks > 0 {
            let y = top + blockTasksTop + CGFloat(min(feed.blockTasks.count, ShellNotchFeed.blockTaskLimit)) * Self.blockTaskRow
            NotchText.draw("y \(feed.moreBlockTasks) más", in: NSRect(x: left + 28, y: y + 5, width: width - 28, height: 16), size: 12,
                           weight: .regular, alpha: 0.5, color: Theme.white)
        }
        if let next = feed.nextBlock {
            NotchText.draw("Después · " + next, in: NSRect(x: left, y: top + blockNextTop, width: width, height: 16), size: 12,
                           weight: .regular, alpha: 0.6, color: Theme.white)
        }
    }

    /// Right of the tab bar on Bloque: «● En curso», «⏸ En pausa» or «Descanso», left of the ··· button.
    func drawBlockStatus() {
        let p = state.presentation
        let (text, color): (String, NSColor) = p.rest != nil ? ("Descanso", Theme.white.withAlphaComponent(0.6))
            : blockPaused ? ("En pausa", Theme.warnText) : ("En curso", Theme.white.withAlphaComponent(0.6))
        let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let textWidth = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        let right = contentLeft + contentWidth - (events.discard == nil ? 0 : 24 + 10)
        let row = tabFrame(0), y = row.midY - 8
        NotchText.draw(text, in: NSRect(x: right - textWidth - 1, y: y, width: textWidth + 2, height: 16), size: 12, weight: .semibold,
                       alpha: 1, alignment: .right, color: color)
        let mark = NSRect(x: right - textWidth - 15, y: row.midY - 4.5, width: 9, height: 9)
        if p.rest == nil && blockPaused {
            Theme.warnText.setFill()
            NSBezierPath(roundedRect: NSRect(x: mark.minX + 1, y: mark.minY, width: 2.6, height: 9), xRadius: 0.8, yRadius: 0.8).fill()
            NSBezierPath(roundedRect: NSRect(x: mark.minX + 5.4, y: mark.minY, width: 2.6, height: 9), xRadius: 0.8, yRadius: 0.8).fill()
        } else if p.rest == nil {
            Theme.ok.setFill(); NSBezierPath(ovalIn: mark.insetBy(dx: 1, dy: 1)).fill()
        }
    }

    /// Right of the tab bar on the other tabs during a session: «Bloque 32:10» and the ring of time worked (a pause mark when paused).
    func drawSessionSummary() {
        let p = state.presentation, row = tabFrame(0), right = contentLeft + contentWidth
        if let rest = p.rest {
            // On a break: its countdown, not the stopped work clock.
            NotchText.draw("Descanso · " + rest, in: NSRect(x: right - 200, y: row.midY - 8, width: 200, height: 16), size: 12, weight: .medium,
                           alpha: 0.6, alignment: .right, color: Theme.white)
            return
        }
        let ring = NSRect(x: right - 13, y: row.midY - 6, width: 12, height: 12)
        if blockPaused {
            Theme.warnText.setFill()
            NSBezierPath(roundedRect: NSRect(x: ring.minX + 2, y: ring.minY + 0.5, width: 3, height: 11), xRadius: 1, yRadius: 1).fill()
            NSBezierPath(roundedRect: NSRect(x: ring.minX + 7, y: ring.minY + 0.5, width: 3, height: 11), xRadius: 1, yRadius: 1).fill()
        } else {
            Self.drawRing(in: ring, fraction: CGFloat(p.fraction ?? 0))
        }
        let clockFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        let clockWidth = ceil((p.clock as NSString).size(withAttributes: [.font: clockFont]).width)
        let clockX = ring.minX - 8 - clockWidth
        NotchText.draw(p.clock, in: NSRect(x: clockX - 1, y: row.midY - 8.5, width: clockWidth + 2, height: 17), size: 13, weight: .semibold,
                       alpha: blockPaused ? 0.8 : 1, monospaced: true, color: Theme.white)
        NotchText.draw("Bloque", in: NSRect(x: clockX - 60, y: row.midY - 7.5, width: 54, height: 15), size: 11, weight: .medium,
                       alpha: 0.6, alignment: .right, color: Theme.white)
    }

    /// A 12 pt ring: the track and, from the top clockwise, the time worked.
    static func drawRing(in rect: NSRect, fraction: CGFloat) {
        let circle = rect.insetBy(dx: 1, dy: 1)
        let track = NSBezierPath(ovalIn: circle); track.lineWidth = 2
        Theme.white.withAlphaComponent(0.38).setStroke(); track.stroke()
        guard fraction > 0 else { return }
        let arc = NSBezierPath()
        // Flipped view: angles run clockwise from the x axis; -90 is the top.
        arc.appendArc(withCenter: NSPoint(x: circle.midX, y: circle.midY), radius: circle.width / 2, startAngle: -90,
                      endAngle: -90 + 360 * min(1, fraction), clockwise: false)
        arc.lineWidth = 2; arc.lineCapStyle = .butt
        Theme.white.setStroke(); arc.stroke()
    }

    /// One row of pills under the bar: Pausar/Reanudar (white), +15 min, and Terminar bloque on the right; then a circle
    /// per checklist row.
    func layoutBlockControls(open: Bool) {
        if buttons["more"] == nil { buildMore() }
        let running = state.presentation.phase == "running"
        let y = contentTop + blockButtonsTop
        if let toggle = buttons["toggle"] as? NotchButton {
            toggle.pill = true; toggle.filled = true; toggle.fontSize = 13; toggle.caption = running ? "Pausar" : "Reanudar"
            toggle.frame = NSRect(x: contentLeft, y: y, width: Self.toggleWidth, height: Self.blockButtons); toggle.isHidden = !open
        }
        buttons["rest"]?.isHidden = true
        if let extend = buttons["extend"] as? NotchButton {
            extend.pill = true; extend.fontSize = 13; extend.caption = "15 min"
            extend.toolTip = "Alargar el bloque 15 minutos"
            extend.frame = NSRect(x: contentLeft + Self.toggleWidth + 8, y: y, width: Self.extendWidth, height: Self.blockButtons)
            extend.isHidden = !open || events.extend == nil
        }
        let shownTasks = Array(feed.blockTasks.prefix(ShellNotchFeed.blockTaskLimit))
        while blockChecks.count < shownTasks.count {
            let check = NotchCheck()
            let handler = NotchHandler { [weak self, weak check] in
                guard let self, let check, !check.done else { return }
                check.done = true; check.needsDisplay = true
                self.events.complete(check.taskID)
            }
            handlers.append(handler); check.target = handler; check.action = #selector(NotchHandler.clicked)
            blockChecks.append(check); addSubview(check)
        }
        for (index, check) in blockChecks.enumerated() {
            guard open, index < shownTasks.count else { check.isHidden = true; continue }
            let task = shownTasks[index]
            check.taskID = task.id; check.done = task.done; check.tint = task.tint ?? .white; check.isHidden = false
            check.setAccessibilityLabel((task.done ? "Hecha: " : "Completar «") + task.title + (task.done ? "" : "»"))
            check.frame = NSRect(x: contentLeft - 2, y: contentTop + blockTasksTop + CGFloat(index) * Self.blockTaskRow + 1, width: 22, height: 22)
            check.needsDisplay = true
        }
        if let finish = buttons["finish"] as? NotchButton {
            finish.pill = true; finish.fontSize = 13; finish.caption = "Terminar bloque"
            let width = finish.pillWidth
            finish.frame = NSRect(x: contentLeft + contentWidth - width, y: y, width: width, height: Self.blockButtons); finish.isHidden = !open
        }
        if let more = buttons["more"] {
            more.frame = NSRect(x: contentLeft + contentWidth - 24, y: tabFrame(0).midY - 12, width: 24, height: 24)
            more.isHidden = !open || events.discard == nil
        }
    }

    /// ···: a menu with the block's rare actions («Descartar bloque»), so the row keeps only the everyday answers.
    private func buildMore() {
        let button = NotchMoreButton(frame: .zero)
        button.setAccessibilityLabel("Más acciones del bloque"); button.toolTip = "Más acciones"
        let handler = NotchHandler { [weak self, weak button] in
            guard let self, let button else { return }
            button.menu?.popUp(positioning: nil, at: NSPoint(x: button.bounds.maxX - 164, y: button.bounds.maxY + 6), in: button)
        }
        handlers.append(handler); button.target = handler; button.action = #selector(NotchHandler.clicked)
        button.menu = blockMenu()
        buttons["more"] = button; addSubview(button)
    }

    func blockMenu() -> NSMenu {
        let menu = NSMenu(); menu.autoenablesItems = false
        menu.appearance = NSAppearance(named: .darkAqua)
        // «Descartar bloque», as its notice says («Bloque descartado»): only the started block goes, its time
        // unrecorded; the calendar event stays.
        let discard = NSMenuItem(title: "Descartar bloque", action: #selector(NotchHandler.clicked), keyEquivalent: "")
        let handler = NotchHandler { [weak self] in self?.events.discard?() }
        handlers.append(handler); discard.target = handler
        discard.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .regular).applying(.init(paletteColors: [Theme.error])))
        discard.attributedTitle = NSAttributedString(string: "Descartar bloque", attributes: [
            .font: NSFont.systemFont(ofSize: 13), .foregroundColor: Theme.error])
        discard.toolTip = "Descartar el bloque empezado sin registrar tiempo. El evento del calendario se queda; se puede deshacer."
        discard.setAccessibilityLabel("Descartar el bloque sin registrar tiempo")
        menu.addItem(discard)
        return menu
    }
}

/// The 24 pt round ··· of Bloque's header.
final class NotchMoreButton: NSButton {
    override var isFlipped: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); isBordered = false; title = ""; imagePosition = .noImage }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        Theme.white.withAlphaComponent(isHighlighted ? 0.22 : 0.1).setFill(); NSBezierPath(ovalIn: bounds).fill()
        Theme.white.setFill()
        for dx in [-4.5, 0, 4.5] as [CGFloat] {
            NSBezierPath(ovalIn: NSRect(x: bounds.midX + dx - 1.1, y: bounds.midY - 1.1, width: 2.2, height: 2.2)).fill()
        }
        if window?.firstResponder === self {
            Theme.white.setStroke(); let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1)); ring.lineWidth = 1.5; ring.stroke()
        }
    }
}
