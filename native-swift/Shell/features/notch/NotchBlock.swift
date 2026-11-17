import AppKit

/// «Bloque» in the tabbed notch: the session's title and its task, a large timer with what it counts, a slim
/// progress bar and one row of compact controls (Pausar · Descanso · Terminar, and «Descartar» apart on the right).
extension ShellNotchView {
    static let blockTitle: CGFloat = 20, blockTask: CGFloat = 18, blockTimer: CGFloat = 40, blockBar: CGFloat = 4, blockButtons: CGFloat = 30
    /// Offsets inside the content: title 0, task 22, timer under them, the bar 6 under the timer, the buttons 14 under the bar.
    var blockTaskShown: Bool { !(feed.blockTask ?? "").isEmpty }
    var blockTimerTop: CGFloat { 26 + (blockTaskShown ? Self.blockTask : 0) }
    var blockBarTop: CGFloat { blockTimerTop + Self.blockTimer + 6 }
    var blockButtonsTop: CGFloat { blockBarTop + Self.blockBar + 14 }
    var blockHeight: CGFloat { blockButtonsTop + Self.blockButtons }

    func drawBlock() {
        let p = state.presentation, left = contentLeft, width = contentWidth, top = contentTop
        // What the session is doing, top right; paused, it says so once, beside the timer («en pausa»), not here too.
        if p.rest != nil || p.phase != "paused" {
            NotchText.draw(p.rest != nil ? "Descanso" : "En curso", in: NSRect(x: left + width - 90, y: top + 3, width: 90, height: 15), size: 11,
                           alpha: 0.6, alignment: .right, color: Theme.white)
        }
        NotchText.draw(p.objective, in: NSRect(x: left, y: top, width: width - 96, height: Self.blockTitle), size: 15, weight: .semibold,
                       color: Theme.white)
        if blockTaskShown {
            NotchText.draw(feed.blockTask ?? "", in: NSRect(x: left, y: top + 22, width: width, height: 16), size: 12, weight: .regular,
                           alpha: 0.6, color: Theme.white)
        }
        // The timer: the clock large, what it counts beside it; on the right, worked of planned (or the break).
        let timerTop = top + blockTimerTop
        let clockFont = NSFont.monospacedDigitSystemFont(ofSize: 34, weight: .semibold)
        let clockWidth = ceil((p.clock as NSString).size(withAttributes: [.font: clockFont]).width)
        NotchText.draw(p.clock, in: NSRect(x: left - 1, y: timerTop, width: clockWidth + 4, height: Self.blockTimer), size: 34, weight: .semibold,
                       monospaced: true, color: Theme.white)
        let counts = p.phase == "paused" && p.rest == nil ? "en pausa" : p.mode == "stopwatch" || p.overtime ? "llevas" : "quedan"
        NotchText.draw(counts, in: NSRect(x: left + clockWidth + 8, y: timerTop + 19, width: 80, height: 16), size: 12, alpha: 0.6, color: Theme.white)
        let detail = p.rest.map { "Descanso · " + $0 } ?? (p.progress.isEmpty ? "Llevas " + p.worked : p.progress)
        let detailLeft = left + clockWidth + 90
        NotchText.draw(detail, in: NSRect(x: detailLeft, y: timerTop + 19, width: max(0, left + width - detailLeft), height: 16), size: 12,
                       alpha: 0.6, alignment: .right, monospaced: p.rest == nil, color: Theme.white)
        // The bar: planned time (the hour, in stopwatch mode); paused, it dims.
        let bar = NSRect(x: left, y: top + blockBarTop, width: width, height: Self.blockBar)
        Theme.white.withAlphaComponent(0.14).setFill(); NSBezierPath(roundedRect: bar, xRadius: 2, yRadius: 2).fill()
        let fraction = CGFloat(p.fraction ?? 0)
        if fraction > 0 {
            (p.overtime ? Theme.warnText : Theme.white).withAlphaComponent(p.phase == "paused" ? 0.45 : 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: bar.minX, y: bar.minY, width: max(4, bar.width * fraction), height: bar.height), xRadius: 2, yRadius: 2).fill()
        }
    }

    /// One row of pills under the bar: the session's three answers left, «Descartar» alone on the right.
    func layoutBlockControls(open: Bool) {
        if buttons["discard"] == nil { buildDiscard() }
        let running = state.presentation.phase == "running"
        (buttons["toggle"] as? NotchButton)?.caption = running ? "Pausar" : "Seguir"
        let y = contentTop + blockButtonsTop
        var x = contentLeft
        for key in ["toggle", "rest", "finish"] {
            guard let button = buttons[key] as? NotchButton else { continue }
            button.pill = true
            let width = button.pillWidth
            button.frame = NSRect(x: x, y: y, width: width, height: Self.blockButtons); x += width + 8
            button.isHidden = !open
        }
        if let discard = buttons["discard"] as? NotchButton {
            let width = discard.pillWidth
            discard.frame = NSRect(x: contentLeft + contentWidth - width, y: y, width: width, height: Self.blockButtons)
            discard.isHidden = !open || events.discard == nil
        }
    }
    private func buildDiscard() {
        // «Descartar», as its notice says («Bloque descartado»): only the started block goes, its time unrecorded; the
        // calendar event stays.
        let button = NotchButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "Descartar")!, target: nil, action: nil)
        button.caption = "Descartar"; button.pill = true; button.destructive = true
        button.isBordered = false
        button.setAccessibilityLabel("Descartar el bloque sin registrar tiempo")
        button.toolTip = "Descartar el bloque empezado sin registrar tiempo. El evento del calendario se queda; se puede deshacer."
        let handler = NotchHandler { [weak self] in self?.events.discard?() }
        handlers.append(handler); button.target = handler; button.action = #selector(NotchHandler.clicked)
        buttons["discard"] = button; addSubview(button)
    }
}
