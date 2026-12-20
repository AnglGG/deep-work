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
    /// The checklist starts 14 pt under the buttons; «Después» (or the undo toast) 6 pt under it (or where it would start).
    var blockTasksTop: CGFloat { blockButtonsTop + Self.blockButtons + 14 }
    /// The whole checklist in display order: the task being worked on first, then the pending ones in the feed's order, then
    /// the done ones; a done task never hides a pending one.
    var orderedBlockTasks: [ShellNotchTask] {
        let tasks = feed.blockTasks
        let active = tasks.first { !$0.done && $0.id == feed.activeTaskID }
        let pending = tasks.filter { !$0.done && $0.id != active?.id }
        return [active].compactMap { $0 } + pending + tasks.filter(\.done)
    }
    /// A checklist task's state as shown: the press waiting for its answer, else the answer, else the feed's.
    func blockDone(_ task: ShellNotchTask) -> Bool { marks.shown(task.id, feed: task.done) }
    /// The rows Bloque shows: at most `blockTaskLimit`, or all of them once «y N más» unfolds the list.
    var shownBlockTasks: [ShellNotchTask] {
        blockExpanded ? orderedBlockTasks : Array(orderedBlockTasks.prefix(ShellNotchFeed.blockTaskLimit))
    }
    /// Rows of the feed past the limit: what «y N más» unfolds.
    var foldedBlockTasks: Int { max(0, feed.blockTasks.count - ShellNotchFeed.blockTaskLimit) }
    /// Tasks of the checklist Bloque does not show: folded, the rows past the limit and those the feed left out («y N más»);
    /// unfolded, only those left out («+N más en Deep Work»).
    var hiddenBlockTasks: Int { (blockExpanded ? 0 : foldedBlockTasks) + feed.moreBlockTasks }
    /// The line under the list: «y N más» (a button when it has rows to unfold) or, unfolded, «Mostrar menos».
    var blockToggleShown: Bool { blockExpanded || hiddenBlockTasks > 0 }
    /// Rows inside the list: the shown tasks and, unfolded, the line counting the tasks left out.
    var blockListRows: Int { shownBlockTasks.count + (blockExpanded && feed.moreBlockTasks > 0 ? 1 : 0) }
    /// The rows' height: 26 pt each, and the refusal's own line under a refused task's title.
    var blockListContentHeight: CGFloat {
        CGFloat(blockListRows) * Self.blockTaskRow + CGFloat(shownBlockTasks.filter { marks.hasLine($0.id) }.count) * NotchRefusalLine.height
    }
    /// What follows the list: the undo toast (6 + 28) in place of «Después» (6 + 16) while it lasts.
    var blockFooterHeight: CGFloat { feed.undo != nil ? 6 + NotchUndoToast.height : feed.nextBlock != nil ? 6 + 16 : 0 }
    /// Room for the list under the panel's cap, with the toggle and the footer.
    var blockListRoom: CGFloat { CGFloat(ShellNotchState.maxContentHeight) - blockTasksTop - Self.blockTaskRow - blockFooterHeight }
    /// More rows than fit (unfolded, or refusal lines under folded rows): the list scrolls.
    var blockListScrolls: Bool { blockListContentHeight > blockListRoom }
    /// A scrolling list keeps an inner band at each end for its fade (`NotchBlockList.fade`), so the fade covers only the
    /// row cut by the edge, never a whole one.
    var blockListInset: CGFloat { blockListScrolls ? NotchBlockList.fade : 0 }
    /// The list's viewport: all its rows when they fit; scrolling, whole rows between the two fade bands.
    var blockListHeight: CGFloat {
        guard blockListScrolls else { return blockListContentHeight }
        let rows = max(1, ((blockListRoom - 2 * NotchBlockList.fade) / Self.blockTaskRow).rounded(.down))
        return 2 * NotchBlockList.fade + rows * Self.blockTaskRow
    }
    var blockTaskRows: Int { blockListRows + (blockToggleShown ? 1 : 0) }
    /// Top of what follows the list and its toggle.
    var blockListEnd: CGFloat { blockTasksTop + blockListHeight + (blockToggleShown ? Self.blockTaskRow : 0) }
    var blockNextTop: CGFloat { blockListEnd + (blockTaskRows > 0 ? 6 : 0) }
    var blockHeight: CGFloat {
        if feed.undo != nil { return blockNextTop + NotchUndoToast.height }
        if feed.nextBlock != nil { return blockNextTop + 16 }
        return blockTaskRows > 0 ? blockListEnd : blockButtonsTop + Self.blockButtons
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

    /// What the clock counts, beside it: «restantes», «de más», «transcurridos» or the break's countdown.
    var blockCountsText: String {
        let p = state.presentation
        return p.rest.map { "Descanso · " + $0 } ?? (p.overtime ? "de más" : p.mode == "stopwatch" ? "transcurridos" : "restantes")
    }
    // Rects of Bloque's drawn texts, shared by the drawing and VoiceOver (`ShellNotchView.accessibilityChildren`).
    var blockContextRect: NSRect { NSRect(x: contentLeft, y: contentTop, width: contentWidth, height: Self.blockContext) }
    var blockTitleRect: NSRect { NSRect(x: contentLeft, y: contentTop + 18, width: contentWidth, height: Self.blockTitle) }
    var blockClockWidth: CGFloat {
        ceil((state.presentation.clock as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 38, weight: .semibold)]).width)
    }
    var blockClockRect: NSRect { NSRect(x: contentLeft - 1, y: contentTop + blockTimerTop - 4, width: blockClockWidth + 4, height: Self.blockTimer + 6) }
    var blockCountsRect: NSRect {
        NSRect(x: contentLeft + blockClockWidth + 8, y: contentTop + blockTimerTop + 21, width: contentWidth - blockClockWidth - 8, height: 16)
    }
    var blockMoreTop: CGFloat { contentTop + blockTasksTop + blockListHeight }
    var blockNextRect: NSRect { NSRect(x: contentLeft, y: contentTop + blockNextTop, width: contentWidth, height: 16) }
    /// The list's frame in the notch: 2 pt left of the content so the circles keep their place, as tall as its viewport.
    var blockListFrame: NSRect { NSRect(x: contentLeft - 2, y: contentTop + blockTasksTop, width: contentWidth + 2, height: blockListHeight) }
    /// The undo toast in place of «Después»: left-aligned, as wide as its text and «Deshacer».
    var blockUndoRect: NSRect {
        guard let undo = feed.undo else { return .zero }
        let pill = (buttons["blockUndo"] as? NotchButton)?.pillWidth ?? 0
        return NSRect(x: contentLeft, y: contentTop + blockNextTop, width: min(contentWidth, NotchUndoToast.width(undo, pill: pill)), height: NotchUndoToast.height)
    }

    func drawBlock() {
        let p = state.presentation, left = contentLeft, width = contentWidth, top = contentTop
        drawBlockStatus()
        NotchText.draw(blockContextText, in: blockContextRect, size: 12, weight: .regular, alpha: 0.6, color: Theme.white)
        NotchText.draw(blockTitleText, in: blockTitleRect, size: 15, weight: .semibold, color: Theme.white)
        // The clock large, what it counts beside it on its baseline.
        NotchText.draw(p.clock, in: blockClockRect, size: 38, weight: .semibold, alpha: blockPaused ? 0.8 : 1, monospaced: true, color: Theme.white)
        NotchText.draw(blockCountsText, in: blockCountsRect, size: 12, weight: .regular, alpha: 0.6, color: Theme.white)
        // The bar: time worked of the planned (the hour, in stopwatch mode), as Música's; paused, it greys.
        let bar = NSRect(x: left, y: top + blockBarTop, width: width, height: Self.blockBar)
        Theme.white.withAlphaComponent(0.38).setFill(); NSBezierPath(roundedRect: bar, xRadius: 2, yRadius: 2).fill()
        let fraction = CGFloat(p.fraction ?? 0)
        if fraction > 0 {
            (p.overtime ? Theme.warnText : Theme.white).withAlphaComponent(p.phase == "paused" ? 0.71 : 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: bar.minX, y: bar.minY, width: max(4, bar.width * fraction), height: bar.height), xRadius: 2, yRadius: 2).fill()
        }
        // The checklist draws its own rows (NotchBlockList); after it, the undo toast while it lasts, else what comes next.
        if let undo = feed.undo, let pill = buttons["blockUndo"] {
            NotchUndoToast.draw(undo, in: blockUndoRect, pillLeft: pill.frame.minX)
        } else if let next = feed.nextBlock {
            NotchText.draw("Después · " + next, in: blockNextRect, size: 12, weight: .regular, alpha: 0.6, color: Theme.white)
        }
    }

    /// Text and colour of the status at the right of Bloque's tab bar: a notice over the session («Quedan 5 min», «Tiempo
    /// cumplido») while the notch is open over it, else «Descanso», «En pausa» or «En curso». Every colour keeps WCAG AA on
    /// the black notch (white at 0.6 is about 7:1, the dark `warnText` about 10:1).
    var blockStatus: (text: String, color: NSColor) {
        let p = state.presentation
        if state.nudging, let notice = state.notice, !notice.isEmpty { return (notice, Theme.warnText) }
        return p.rest != nil ? ("Descanso", Theme.white.withAlphaComponent(0.6))
            : blockPaused ? ("En pausa", Theme.warnText) : ("En curso", Theme.white.withAlphaComponent(0.6))
    }
    var blockStatusRect: NSRect {
        let text = blockStatus.text
        let textWidth = min(ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width),
                            blockStatusRight - tabFrame(state.tabs.count).minX - 16)
        return NSRect(x: blockStatusRight - textWidth - 1, y: tabFrame(0).midY - 8, width: textWidth + 2, height: 16)
    }
    var blockStatusRight: CGFloat { contentLeft + contentWidth - (events.discard == nil ? 0 : 24 + 10) }

    /// Right of the tab bar on Bloque: «● En curso», «⏸ En pausa» or «Descanso», left of the ··· button.
    func drawBlockStatus() {
        let p = state.presentation, (text, color) = blockStatus, rect = blockStatusRect
        NotchText.draw(text, in: rect, size: 12, weight: .semibold, alpha: 1, alignment: .right, color: color)
        let mark = NSRect(x: rect.minX - 14, y: tabFrame(0).midY - 4.5, width: 9, height: 9)
        if p.rest == nil && blockPaused {
            Theme.warnText.setFill()
            NSBezierPath(roundedRect: NSRect(x: mark.minX + 1, y: mark.minY, width: 2.6, height: 9), xRadius: 0.8, yRadius: 0.8).fill()
            NSBezierPath(roundedRect: NSRect(x: mark.minX + 5.4, y: mark.minY, width: 2.6, height: 9), xRadius: 0.8, yRadius: 0.8).fill()
        } else if p.rest == nil {
            (state.nudging ? Theme.warnText : Theme.ok).setFill(); NSBezierPath(ovalIn: mark.insetBy(dx: 1, dy: 1)).fill()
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
        layoutBlockList(open: open)
        layoutBlockMore(open: open)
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

    /// The checklist's scroll view and one circle per shown row (reused); the titles are the rows' to draw.
    func layoutBlockList(open: Bool) {
        let list: NotchBlockList
        if let blockList { list = blockList } else { list = NotchBlockList(frame: blockListFrame); blockList = list; addSubview(list) }
        let shownTasks = shownBlockTasks, shows = open && !shownTasks.isEmpty
        while blockChecks.count < shownTasks.count {
            let check = NotchCheck()
            // An open task's circle completes it, a done one's reopens it (composition's `complete` toggles).
            // One pending operation per task, shared with Tareas: a press while the last one waits does nothing.
            let handler = NotchHandler { [weak self, weak check] in
                guard let self, let check else { return }
                self.pressBlockTask(check.taskID)
            }
            handlers.append(handler); check.target = handler; check.action = #selector(NotchHandler.clicked)
            // S on a focused pending row switches the block to it, as in Tareas; Space and Return stay the circle's press.
            check.keyAction = { [weak self, weak check] event in
                guard let self, let check, event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                      event.charactersIgnoringModifiers?.lowercased() == "s" else { return false }
                return self.switchBlockTask(check.taskID)
            }
            check.focusChanged = { [weak self] in self?.needsLayout = true }
            blockChecks.append(check); list.rows.addSubview(check)
        }
        if list.frame != blockListFrame { list.frame = blockListFrame }
        list.isHidden = !shows
        list.rows.switchTo = { [weak self] id in self?.switchBlockTask(id) ?? false }
        list.rows.switchTitle = feed.switchTitle
        // The row whose circle has keyboard focus (only while the panel is key, as its ring) shows its switch, as on hover.
        let keyFocus = (window?.firstResponder as? NotchCheck).flatMap { check in
            blockChecks.contains { $0 === check } && NotchKeyboard.showsFocus(check) ? check.taskID : nil
        }
        list.rows.entries = shownTasks.map { task in
            var shown = task; shown.done = blockDone(task)
            return .init(task: shown, focus: !shown.done && blockIsActive(task),
                         error: blockRefusals[task.id], saving: marks.isPending(task.id), queued: marks.isQueued(task.id),
                         switchable: blockSwitchable(task), keyFocus: task.id == keyFocus)
        }
        list.rows.overflow = blockExpanded ? feed.moreBlockTasks : 0
        list.update(contentHeight: blockListContentHeight, inset: blockListInset)
        // Focus follows its task by id when the list reorders (a done task moves down), not the row it was on.
        let focused = (window?.firstResponder as? NotchCheck).flatMap { check in blockChecks.contains { $0 === check } ? check : nil }
        let focusedTask = focused?.taskID
        for (index, check) in blockChecks.enumerated() {
            guard shows, index < shownTasks.count else { check.isHidden = true; check.saving = false; continue }
            let task = shownTasks[index]
            let done = blockDone(task)
            check.taskID = task.id; check.done = done; check.tint = task.tint ?? .white; check.isHidden = false
            check.saving = marks.isPending(task.id)
            // A checkbox, as the block card's: the task (with its project and origin), its value done or not.
            check.setAccessibilityLabel(NotchTasksView.accessibleName(task, done: done, active: task.id == feed.activeTaskID, refusal: blockRefusals[task.id],
                                                                      saving: check.saving, queued: marks.isQueued(task.id)))
            // VoiceOver offers what a pointer and the keyboard get: «Completar»/«Reabrir» and, on a pending row other than
            // the active one, the switch («Cambiar a esta tarea»).
            let id = task.id
            var actions = [NSAccessibilityCustomAction(name: done ? "Reabrir" : "Completar") { [weak self] in self?.pressBlockTask(id) ?? false }]
            var keys = "Espacio o Retorno: " + (done ? "reabrir" : "completar")
            if blockSwitchable(task), let title = feed.switchTitle {
                actions.append(NSAccessibilityCustomAction(name: title) { [weak self] in self?.switchBlockTask(id) ?? false })
                keys += " · S: " + title.lowercased()
            }
            check.setAccessibilityCustomActions(actions)
            check.setAccessibilityHelp(keys)
            let frame = NSRect(x: 0, y: list.rows.rowTop(index) + 1, width: 22, height: 22)
            if check.frame != frame { check.frame = frame }
            check.needsDisplay = true
        }
        // VoiceOver hears a circle's value change only when its task's state really changes (not when a row is reused).
        let shownChecks = blockChecks.filter { !$0.isHidden }
        for task in feed.blockTasks {
            let now = blockDone(task)
            if let was = blockExposed[task.id], was != now, let check = shownChecks.first(where: { $0.taskID == task.id }) { NotchAnnouncer.changed(check) }
            blockExposed[task.id] = now
        }
        blockExposed = blockExposed.filter { id, _ in feed.blockTasks.contains { $0.id == id } }
        if let focused, let focusedTask, let window {
            let visible = shownChecks
            if let same = visible.first(where: { $0.taskID == focusedTask }) {
                if same !== focused { window.makeFirstResponder(same) }
            } else if focused.isHidden {
                window.makeFirstResponder(visible.last ?? buttons["toggle"])
            }
        }
        // The undo toast's «Deshacer», in place of «Después».
        let undo: NotchButton
        if let existing = buttons["blockUndo"] as? NotchButton { undo = existing } else {
            undo = NotchButton.undo(label: "Deshacer", tip: "Deshacer")
            let handler = NotchHandler { [weak self] in self?.events.undo() }
            handlers.append(handler); undo.target = handler; undo.action = #selector(NotchHandler.clicked)
            buttons["blockUndo"] = undo; addSubview(undo)
        }
        if let notice = feed.undo {
            undo.setAccessibilityLabel(NotchUndoToast.buttonLabel(notice)); undo.toolTip = NotchUndoToast.buttonLabel(notice)
            undo.frame = NotchUndoToast.pillFrame(in: blockUndoRect, width: undo.pillWidth)
        }
        undo.isHidden = !open || feed.undo == nil
    }

    /// The task Bloque shows as the one being worked on (semibold): composition's active task, else the one titled as the block.
    func blockIsActive(_ task: ShellNotchTask) -> Bool { feed.activeTaskID.map { task.id == $0 } ?? (task.title == feed.blockTask) }
    /// Bloque offers «Cambiar a esta tarea» (`ShellNotchFeed.switchTitle`) on a pending row: open, not waiting for an answer,
    /// not the active task, with composition's `switchTask`. Never on a done row.
    func blockSwitchable(_ task: ShellNotchTask) -> Bool {
        events.switchTask != nil && feed.switchTitle != nil && !blockDone(task) && !marks.isPending(task.id) && !blockIsActive(task)
    }
    /// A click on a pending row's title, S on its focused circle or VoiceOver's action: the block works on that task now.
    @discardableResult func switchBlockTask(_ id: String) -> Bool {
        guard let task = feed.blockTasks.first(where: { $0.id == id }), blockSwitchable(task) else { return false }
        events.switchTask?(id); return true
    }
    /// A checklist circle's press (a click, Space/Return or VoiceOver's «Completar»/«Reabrir»): asks composition to toggle
    /// the task and draws the state asked for at once; nothing while that task's last press (here or in Tareas) waits.
    @discardableResult func pressBlockTask(_ id: String) -> Bool {
        guard let task = feed.blockTasks.first(where: { $0.id == id }), marks.press(id, wanted: !blockDone(task)) else { return false }
        if let check = blockChecks.first(where: { !$0.isHidden && $0.taskID == id }) { check.done = blockDone(task); check.needsDisplay = true }
        marksChanged()
        events.complete(id); return true
    }

    /// «y N más» under the last row, a quiet text button that unfolds the whole checklist in place; unfolded it reads
    /// «Mostrar menos» and folds it back. Tasks the feed left out are only counted: with nothing to unfold the line is
    /// plain text.
    func layoutBlockMore(open: Bool) {
        let hidden = hiddenBlockTasks
        let link: NotchTextButton
        if let existing = buttons["moreTasks"] as? NotchTextButton { link = existing } else {
            link = NotchTextButton(frame: .zero)
            let handler = NotchHandler { [weak self] in self?.toggleBlockList() }
            handlers.append(handler); link.target = handler; link.action = #selector(NotchHandler.clicked)
            buttons["moreTasks"] = link; addSubview(link)
        }
        let unfolds = blockExpanded || foldedBlockTasks > 0
        link.isEnabled = unfolds
        link.setAccessibilityRole(unfolds ? .button : .staticText)
        link.setAccessibilityExpanded(blockExpanded)
        if blockExpanded {
            link.text = "Mostrar menos"
            link.setAccessibilityLabel("Mostrar menos: ver solo \(ShellNotchFeed.blockTaskLimit) tareas del bloque")
            link.toolTip = "Ver solo las primeras \(ShellNotchFeed.blockTaskLimit)"
        } else if unfolds {
            link.text = "y \(hidden) más"
            link.setAccessibilityLabel("y \(hidden) " + (hidden == 1 ? "tarea" : "tareas") + " más: mostrar todas las del bloque")
            link.toolTip = "Mostrar todas las tareas del bloque"
        } else {
            link.text = "y \(hidden) más en Deep Work"
            link.setAccessibilityLabel(link.text); link.toolTip = nil
        }
        let width = ceil((link.text as NSString).size(withAttributes: [.font: NotchTextButton.font]).width) + 2 * NotchTextButton.inset
        link.frame = NSRect(x: contentLeft + 28 - NotchTextButton.inset, y: blockMoreTop + 1, width: width, height: 24)
        link.isHidden = !open || !blockToggleShown
    }
    /// «y N más» ⇄ «Mostrar menos». Folding scrolls the list back to its top; focus stays on the line.
    func toggleBlockList() {
        guard blockExpanded || foldedBlockTasks > 0 else { return }
        blockExpanded.toggle()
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
    override var acceptsFirstResponder: Bool { NotchKeyboard.accepts(self) }
    override var canBecomeKeyView: Bool { NotchKeyboard.accepts(self) }
    override var needsPanelToBecomeKey: Bool { false }
    override func keyDown(with event: NSEvent) { if !NotchKeyboard.activate(self, event) { super.keyDown(with: event) } }
    override init(frame: NSRect) { super.init(frame: frame); isBordered = false; title = ""; imagePosition = .noImage }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        Theme.white.withAlphaComponent(isHighlighted ? 0.22 : 0.1).setFill(); NSBezierPath(ovalIn: bounds).fill()
        Theme.white.setFill()
        for dx in [-4.5, 0, 4.5] as [CGFloat] {
            NSBezierPath(ovalIn: NSRect(x: bounds.midX + dx - 1.1, y: bounds.midY - 1.1, width: 2.2, height: 2.2)).fill()
        }
        if NotchKeyboard.showsFocus(self) {
            Theme.white.setStroke(); let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1)); ring.lineWidth = 1.5; ring.stroke()
        }
    }
}

/// A line of quiet text that answers a click («y N más»): drawn like the notch's other secondary text (12 pt regular,
/// white at 0.6, about 7:1 on black), a faint wash while pressed and a ring when it has keyboard focus.
final class NotchTextButton: NSButton {
    static let font = NSFont.systemFont(ofSize: 12, weight: .regular)
    static let inset: CGFloat = 4
    var text = "" { didSet { if oldValue != text { needsDisplay = true } } }
    override var isFlipped: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); isBordered = false; title = ""; imagePosition = .noImage }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override var acceptsFirstResponder: Bool { NotchKeyboard.accepts(self) }
    override var canBecomeKeyView: Bool { NotchKeyboard.accepts(self) }
    override var needsPanelToBecomeKey: Bool { false }
    override func keyDown(with event: NSEvent) { if !NotchKeyboard.activate(self, event) { super.keyDown(with: event) } }
    override func draw(_ dirtyRect: NSRect) {
        if isHighlighted {
            Theme.white.withAlphaComponent(0.12).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        NotchText.draw(text, in: NSRect(x: Self.inset, y: 4, width: bounds.width - Self.inset, height: 16), size: 12, weight: .regular,
                       alpha: 0.6, color: Theme.white)
        if NotchKeyboard.showsFocus(self) {
            Theme.white.setStroke(); let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6)
            ring.lineWidth = 1.5; ring.stroke()
        }
    }
}
