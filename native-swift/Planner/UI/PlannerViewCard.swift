import AppKit

/// What floats over the calendar: the block's card and the task picker, with their keys; and the question of a block that repeats.
extension PlannerView {
    func markRelated() {
        for view in grid.itemViews.values {
            view.related = relatedTask.map { id in view.item.taskID == id || view.item.parts.contains { $0.id == id } } ?? false
        }
    }
    /// Opens an inline block draft directly on the grid at `[start, end)` and scrolls it into view (used by ⌘N and `c`).
    public func beginQuickDraft(start: Date, end: Date, title: String = "") {
        closeDetail()
        let hour = Double(state.calendar.component(.hour, from: start)) + Double(state.calendar.component(.minute, from: start)) / 60
        scroll(toHour: max(0, hour - 1))
        grid.beginDraft(start, end, title: title)
    }
    /// Opens BloquePopover beside the item (a click does it); nothing when the caller has no detail for it.
    /// Called again for the card already open (after a check, a task added or taken out), it updates that card in place:
    /// same view, same scroll offset, the focused row kept by task id. `focusing` (↵ or VoiceOver's press on the block)
    /// also moves the keyboard focus into the card, on its first useful control (`focusCard`); closing it gives the focus
    /// back to the block in the calendar.
    public func showDetail(_ id: String, focusing: Bool = false) {
        if let pause = state.items.first(where: { $0.id == id }), let owner = pause.pauseOwner, let window {
            if pause.kind == .session { showDetail(owner, focusing: focusing); return }
            closeDetail()
            let alert = NSAlert(), field = NSTextField(string: pause.pauseName ?? "")
            alert.messageText = "Pausa · " + PlannerText.range(pause, state.calendar)
            field.placeholderString = "¿Qué hiciste?"
            field.frame.size = NSSize(width: 290, height: 24)
            alert.accessoryView = field
            alert.addButton(withTitle: "Guardar")
            alert.addButton(withTitle: "Cancelar")
            if !pause.openBreak { alert.addButton(withTitle: "Registrar como trabajo") }
            alert.window.initialFirstResponder = field
            alert.beginSheetModal(for: window) { [weak self] response in
                guard response == .alertFirstButtonReturn || response == .alertThirdButtonReturn else { return }
                self?.onDescribePause(owner, pause.start, pause.pauseName, field.stringValue, response == .alertThirdButtonReturn)
            }
            return
        }
        if let card, card.detail.id == id, grid.selectedID == id || allDayStrip.rect(for: id) != nil {
            guard let detail = detail(id) else { closeDetail(); return }
            card.update(detail)
            if let popover { popover.follow() } else if let anchor = anchorRect(id) { place(card, beside: anchor) }
            if focusing { focusCard() }
            return
        }
        // The press that closed this block's popover does not open it again.
        if let closedBy, closedBy.id == id, closedBy.click == Self.click { self.closedBy = nil; grid.select(id); return }
        closeDetail()
        grid.select(id)
        guard let detail = detail(id), let anchorRect = anchorRect(id) else { return }
        let card = PlannerBlockCard(detail)
        card.onClose = { [weak self] in self?.closeDetail() }
        card.onRetryMove = { [weak self] in self?.closeDetail(); self?.onRetryMove(id) }
        card.onEdit = { [weak self] in self?.closeDetail(); self?.onEdit(id) }
        card.onDuplicate = { [weak self] in self?.closeDetail(); self?.onDuplicate(id) }
        card.onDelete = { [weak self] in self?.closeDetail(); self?.onDelete(id) }
        card.onJoin = { [weak self] in self?.onJoinMeet($0) }
        card.onOpenTask = { [weak self] in self?.onOpenTask($0) }
        card.onAddTasks = { [weak self] in self?.onAddTasks(id) }
        card.onOutcome = { [weak self] task, outcome in self?.onBlockTaskOutcome(id, task, outcome) }
        card.onRemove = { [weak self] task in self?.onBlockTaskRemove(id, task) }
        card.onOpenRow = { [weak self] task in self?.onBlockTaskOpen(id, task) }
        card.onSwitch = { [weak self] task in self?.onBlockTaskSwitch(id, task) }
        self.card = card
        card.onKey = { [weak self] in self?.handleKey($0) ?? false }
        card.floats = false; card.maxHeight = min(640, max(320, cardRoom.height))
        if !float(card, beside: anchorRect, onClose: { [weak self] in
            self?.closedBy = Self.click.map { (id, $0) }; self?.closeDetail()
        }) { card.floats = true; addSubview(card); place(card, beside: anchorRect) }
        if focusing { focusCard() }
    }
    /// The click being handled: the same number when it goes down and when it comes up.
    static var click: Int? { NSApp.currentEvent.flatMap { [.leftMouseDown, .leftMouseUp].contains($0.type) ? $0.eventNumber : nil } }
    /// `content` in the system's popover beside `anchor`; false where there is none (the checks' windows).
    private func float(_ content: NSView, beside anchor: NSRect, onClose: @escaping () -> Void) -> Bool {
        let popover = SystemPopover(content, behavior: .transient, onClose: { [weak self] in self?.popover = nil; onClose() })
        let visible = anchor.intersection(scroll.frame.union(allDayStrip.frame))
        self.popover = popover
        if popover.show(beside: visible.isEmpty ? anchor : visible, of: self, edge: state.mode == .day ? .minX : .maxX) { return true }
        self.popover = nil
        return false
    }
    /// The window that has the card's or the picker's keyboard: the popover's own, or this one.
    var floatingWindow: NSWindow? { card?.window ?? taskPicker?.window ?? window }
    /// The keyboard focus on the open card's first useful control: its first task row, else «+ Añadir tarea», the linked
    /// task, «Unirse con Google Meet», and ✕ last. VoiceOver follows it.
    func focusCard() {
        guard let card, let window = card.window else { return }
        let target: NSView = card.checks.first ?? [card.addTasks, card.task, card.join].first { $0.superview != nil } ?? card.close
        window.makeFirstResponder(target)
        NSAccessibility.post(element: target, notification: .focusedUIElementChanged)
    }
    /// One white border at a time, the one of what has the keyboard. With it on the list, its task's block is only tinted; the
    /// block of an open card or editor keeps its own.
    func keyboardMoved() {
        guard let first = window?.firstResponder as? NSView, first !== window?.contentView else { return }
        if first.isDescendant(of: self) { relatedTask = nil } else if card == nil, taskPicker == nil { grid.leave() }
    }
    /// The keyboard on the calendar, on block `id` if it is in sight (its editor closed).
    public func takeKeyboard(_ id: String?) {
        window?.makeFirstResponder(grid)
        if let id, grid.itemViews[id] != nil { grid.select(id, grip: false) }
    }
    /// The focus was inside the card that closes: back to its block in the calendar (still selected), for VoiceOver too.
    func returnFocusToGrid() {
        guard let window else { return }
        window.makeFirstResponder(grid)
        if let id = grid.selectedID, let view = grid.itemViews[id] { NSAccessibility.post(element: view, notification: .focusedUIElementChanged) }
    }
    /// A block looked for from outside: chosen, and the keyboard is in the calendar with it. An all-day one, which is a chip over
    /// the hours, opens its card.
    public func reveal(_ id: String) {
        if grid.itemViews[id] == nil { showDetail(id) } else { grid.select(id); returnFocusToGrid() }
    }
    /// The open card and picker follow each new state (the caller sends one on every render): a card whose block is gone
    /// from the visible items closes, and one whose detail (`detail(id)`) changed updates in place — same view, controls,
    /// focus and scroll offset — and moves with its block. The picker closes with its block.
    func followModel() {
        if let picker = taskPickerBlock, grid.itemViews[picker] == nil { closeTaskPicker() }
        guard let card else { return }
        let id = card.detail.id
        guard let anchor = anchorRect(id), let detail = detail(id) else { closeDetail(); return }
        if detail != card.detail { card.update(detail) }
        defer { if let pending = pendingRowFocus, pending.block == id, let row = card.control(for: pending.task) { pendingRowFocus = nil; card.window?.makeFirstResponder(row) } }
        if let popover { popover.follow(anchor); return }
        place(card, beside: anchor)
    }
    /// The item's box (or its all-day chip) in this view's coordinates.
    func anchorRect(_ id: String) -> NSRect? {
        grid.itemViews[id].map { convert($0.frame, from: grid) } ?? allDayStrip.rect(for: id).map { convert($0, from: allDayStrip) }
    }
    /// Beside the block, on the side with room (right first), kept inside the calendar; the arrow points at the block.
    /// Never taller than the calendar's visible height less 6 pt above and below: a longer card scrolls its rows.
    func place(_ card: PlannerBlockCard, beside item: NSView) {
        place(card, beside: convert(item.frame, from: grid))
    }
    func place(_ card: PlannerBlockCard, beside frame: NSRect) {
        // In the system's popover it is the popover that places it: moved to the calendar's coordinates, it left it empty.
        guard card.floats else { return }
        card.maxHeight = cardRoom.height
        let width = PlannerBlockCard.width, height = card.frame.height
        let calendarWidth = scroll.frame.width
        let right = frame.maxX + 10 + width <= calendarWidth
        // A day's block takes the whole width: the card sits over its right end, clear of its title.
        let x = right ? frame.maxX + 10 : frame.minX - 10 - width >= 8 ? frame.minX - 10 - width : max(8, min(frame.maxX, calendarWidth) - width - 12)
        let anchor = max(frame.minY, min(frame.maxY, frame.minY + 22))
        let y = max(cardRoom.minY, min(anchor - 40, cardRoom.maxY - height))
        card.frame = NSRect(x: x, y: y, width: width, height: height)
        // The arrow sits on the side facing the block.
        card.arrowRight = !right; card.arrowY = anchor - y
    }
    public func closeDetail() {
        let focused = card.map { card in (card.window?.firstResponder as? NSView)?.isDescendant(of: card) ?? false } ?? false
        popover?.close(); popover = nil
        card?.removeFromSuperview(); card = nil; pendingRowFocus = nil; closeTaskPicker()
        if focused { returnFocusToGrid() } else { keyboardMoved() }
    }
    /// Where the card may sit: from 6 pt under the day titles to 6 pt above the calendar's bottom edge.
    var cardRoom: NSRect {
        let top = header.frame.maxY + 6
        return NSRect(x: 0, y: top, width: scroll.frame.width, height: max(0, scroll.frame.maxY - 6 - top))
    }

    /// «Añadir tareas al bloque» for block `id`, where its card was: the open tasks to add to it; `onAdd` gets the picks,
    /// each with `complete` false unless its «Hecha» was pressed. Closing it brings the block's card back: Cancelar (or
    /// esc, ✕) with the focus on its «+ Añadir tarea»; Añadir with the focus on the first added row of its list.
    /// `allowDone` false (a block that has not started) leaves out each row's «Hecha»: nothing can be completed yet.
    public func showTaskPicker(_ id: String, choices: [PlannerBlockDetail.Task], allowDone: Bool = true, onAdd: @escaping ([PlannerTaskPick]) -> Void) {
        popover?.close(); popover = nil
        card?.removeFromSuperview(); card = nil; closeTaskPicker()
        guard let item = grid.itemViews[id] else { return }
        let picker = PlannerTaskPicker(choices, allowDone: allowDone)
        picker.onCancel = { [weak self] in self?.cancelTaskPicker() }
        picker.onAdd = { [weak self] picks in
            self?.closeTaskPicker(); onAdd(picks)
            self?.returnToCard(id, focusing: picks.first?.id)
        }
        taskPicker = picker; taskPickerBlock = id
        picker.floats = false
        if float(picker, beside: convert(item.frame, from: grid), onClose: { [weak self] in self?.closeTaskPicker() }) { picker.window?.makeFirstResponder(picker.search); return }
        picker.floats = true; addSubview(picker)
        let frame = convert(item.frame, from: grid), width = PlannerTaskPicker.width, height = picker.frame.height
        let right = frame.maxX + 10 + width <= scroll.frame.width
        let x = right ? frame.maxX + 10 : max(8, frame.minX - 10 - width)
        let anchor = max(frame.minY, min(frame.maxY, frame.minY + 22))
        let y = max(scroll.frame.minY + 6, min(anchor - 40, scroll.frame.maxY - height - 6))
        picker.frame = NSRect(x: x, y: y, width: width, height: height)
        picker.arrowRight = !right; picker.arrowY = anchor - y
        window?.makeFirstResponder(picker.search.field)
    }
    public func closeTaskPicker() {
        guard let picker = taskPicker else { taskPickerBlock = nil; return }
        popover?.close(); popover = nil; picker.removeFromSuperview(); taskPicker = nil; taskPickerBlock = nil
        keyboardMoved()
    }
    /// Cancelar, esc or ✕ on the picker: back to the block's card, the focus on its «+ Añadir tarea».
    func cancelTaskPicker() {
        guard let id = taskPickerBlock else { closeTaskPicker(); return }
        closeTaskPicker()
        returnToCard(id, focusing: nil)
    }
    /// The card of block `id` again, with the focus on row `task` (the first added; once the caller's state has it, if it
    /// comes later) or on «+ Añadir tarea».
    func returnToCard(_ id: String, focusing task: String?) {
        pendingRowFocus = nil
        showDetail(id)
        guard let card, card.detail.id == id else { window?.makeFirstResponder(grid); return }
        if let task, let row = card.control(for: task) { card.window?.makeFirstResponder(row); return }
        if let task { pendingRowFocus = (id, task) }
        card.window?.makeFirstResponder(card.addTasks.superview != nil ? card.addTasks : card)
    }
    /// The calendar takes the keyboard when the window opens.
    public var firstFocus: NSView { grid }
    /// Where ⇥ stops here: the hours and, with nothing in them, the button that makes the first block.
    public var keyStops: [NSView] { (allDayStrip.pills.isEmpty ? [] : [allDayStrip]) + [grid] + (firstBlock.isHidden ? [] : [firstBlock]) }
    public var detailShown: Bool { card != nil }

    /// BloqueGestos 6: «Mover «X»» with Solo este / Este y los siguientes / Todos; nil on Cancelar.
    /// One that does not repeat has a single yes, `button`; `note` says what it does to its guests, and `writes` which answers do.
    /// `held`: answers that cannot be given yet; `note` says why.
    public func askScope(verb: String, title: String, repeats: Bool = true, note: String? = nil, button: String = "", writes: Set<PlannerScope> = [], held: Set<PlannerScope> = [], _ answer: @escaping (PlannerScope?) -> Void) {
        closeScope()
        let dialog = PlannerScopeDialog(verb: verb, title: title, repeats: repeats, note: note, button: button, writes: writes, held: held)
        dialog.onChoose = { [weak self] scope in self?.scopeDialog = nil; answer(scope) }
        dialog.onCancel = { [weak self] in self?.scopeDialog = nil; answer(nil) }
        scopeDialog = dialog
        // With the window closed nobody would see it: it opens, and if it cannot, nothing is done.
        if window?.isVisible != true, let onUnseen { onUnseen(); if window?.isVisible != true { closeScope(); return } }
        let last = lastQuestion; lastQuestion = dialog.alert.window
        if window?.isVisible == true { show(dialog, after: last) }
    }
    /// Over the editor, when it is what asks: the window shows one sheet at a time. Never over the question just answered, which takes itself away.
    private func show(_ dialog: PlannerScopeDialog, after last: NSWindow?) {
        guard scopeDialog === dialog else { return }
        guard let window, window.isVisible else { closeScope(); return }
        if let last, last.sheetParent != nil || window.attachedSheet === last {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in self?.show(dialog, after: last) }
        } else { dialog.show(over: window.attachedSheet ?? window) }
    }
    /// The question goes, answered «Cancelar».
    public func closeScope() {
        guard let dialog = scopeDialog else { return }
        let cancel = dialog.onCancel
        dialog.onChoose = { _ in }; dialog.onCancel = {}
        if let parent = dialog.alert.window.sheetParent { parent.endSheet(dialog.alert.window) }
        cancel()
    }
    /// Keys before the window's own shortcuts: the card first (esc), then the grid's (⌫ ⌘E ⌘D ⌘C ⌘V ⌥↑↓).
    public func handleKey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        if grid.picking != nil, event.keyCode == 53 { onPickCancel(); return true }
        // Typing elsewhere (a text field, the draft's title) keeps its keys; the draft still takes ⌘↵.
        if let text = floatingWindow?.firstResponder as? NSTextView, !(grid.draft != nil && text.isDescendant(of: grid)) { return false }
        if taskPicker != nil, event.keyCode == 53 { cancelTaskPicker(); return true }
        if card != nil, event.keyCode == 53 { closeDetail(); return true }
        // While the card is open ⌫ never reaches the calendar: on a focused task row of an editable list it takes the task
        // out of the block (never the block itself); anywhere else it does nothing.
        if let card, event.keyCode == 51 || event.keyCode == 117 {
            if let control = card.window?.firstResponder as? BlockButton, control.isDescendant(of: card), let remove = control.onDeleteKey { remove(); return true }
            return false
        }
        // S on a focused row of the running block's card: «Cambiar a esta tarea».
        if let card, let control = card.window?.firstResponder as? BlockButton, control.isDescendant(of: card), BlockButton.isSwitchKey(event) {
            if let change = control.onSwitchKey { change(); return true }
            return false
        }
        // ⌘O or ⌘↩ on a focused task row of the card opens that task.
        if let card, let control = card.window?.firstResponder as? BlockButton, control.isDescendant(of: card), BlockButton.isOpenKey(event) {
            if let open = control.onOpenKey { open(); return true }
            return false
        }
        // Block shortcuts (⌘D, ⌘C, ⌫…) only while the calendar has the focus: the shell keeps its own elsewhere.
        if popover == nil, let window, window.firstResponder !== grid, grid.draft == nil { return false }
        return grid.handleKey(event)
    }
}
