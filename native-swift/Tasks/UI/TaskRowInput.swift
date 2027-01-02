import AppKit

/// A row's mouse, keys, menu and VoiceOver actions.
extension TaskRowView: NSDraggingSource, PointerCursor {
    public override var acceptsFirstResponder: Bool { true }

    func toggleComplete() {
        guard !look.placeholder, !look.free else { return }
        // «¿Qué haces a las 13:00?»: the circle answers as the rest of the row, it never marks the task done.
        if look.filling { choose(); return }
        if item.completed { onEdit(item.id, [.uncomplete]); return }
        // Checked at once; a refusal brings the row back with its reason (`configure`).
        checkbox.kind = .checkbox(done: true, small: false)
        Motion.reveal(checkbox, rise: 0, scale: 0.6, spring: .snappy)
        onComplete(item.id)
    }
    /// Once for a double click: the second one would land on the question for the next hour.
    func choose() { if (NSApp.currentEvent.map { $0.type == .leftMouseUp || $0.type == .leftMouseDown ? $0.clickCount : 1 } ?? 1) < 2 { onClick() } }
    func start() { onStart(item.id) }
    /// The keyboard goes on to the next one, as when one of his is done.
    func take() { onAnswer { onTake(item.id) } }

    // MARK: Actions

    var actions: [TaskAction] {
        guard !look.placeholder, !look.free else { return [] }
        var base = TaskActions.available(item)
        // Where it does not stand yet; its origin knows nothing of these two.
        if look.plain, !item.completed, !look.active { base.insert(contentsOf: [TaskAction.doing, .next].filter { $0 == .doing ? look.bucket != .doing : look.bucket != .next }, at: 1) }
        return onPlan != nil && !item.completed ? [.plan] + base : base
    }
    func perform(_ action: TaskAction) {
        switch action {
        case .plan: onPlan?()
        case .edit: beginEditing()
        case .date: showDates()
        case .doing: onPlace(.doing)
        case .next: onPlace(.next)
        default:
            guard let changes = TaskActions.changes(action, item), !changes.isEmpty else { return }
            changes.contains(.delete) ? onAnswer { onEdit(item.id, changes) } : onEdit(item.id, changes)
        }
    }
    func showActions() { menu()?.popUp(positioning: nil, at: NSPoint(x: moreButton.frame.minX, y: moreButton.frame.maxY + 4), in: self) }
    public override func menu(for event: NSEvent) -> NSMenu? { menu() }
    /// `bar`: for the menu bar, where «Fecha…» shows its key (a line with a submenu shows none) and opens the days on the row.
    func menu(bar: Bool = false) -> NSMenu? {
        if look.free {
            let menu = NSMenu(title: "Tarea"); menu.autoenablesItems = false
            menu.addItem(TaskMenuAction(title: "Asignarme", keyEquivalent: "") { [weak self] in self?.take() })
            if !item.url.isEmpty { menu.addItem(TaskMenuAction(title: "Abrir en \(TaskText.origin(item.origin))", keyEquivalent: "") { [weak self] in self.map { $0.onOpen($0.item.id) } }) }
            return menu
        }
        guard editor == nil, !actions.isEmpty else { return nil }
        guard look.filling else { return rowMenu(bar: bar) }
        // While composing a block, the row toggles membership in the block.
        let menu = NSMenu(title: "Tarea"); menu.autoenablesItems = false
        let choose = TaskMenuAction(title: look.picked ? "Quitar del bloque" : "Añadir al bloque", keyEquivalent: "\r") { [weak self] in self?.onClick() }
        choose.keyEquivalentModifierMask = []; menu.addItem(choose)
        return menu
    }

    /// The actions, with «Fecha ▸» and «Añadir a ▸» (what is ahead in the calendar, and each block not ended yet).
    func rowMenu(bar: Bool = false) -> NSMenu {
        let menu = TaskActions.menu(actions) { [weak self] in self?.perform($0) }
        if openButton != nil { menu.insertItem(TaskMenuAction(title: "Abrir enlace", keyEquivalent: "") { [weak self] in self.map { $0.onOpenLink($0.item.id) } }, at: 0) }
        guard !item.completed, !look.placeholder else { return menu }
        if let index = menu.items.firstIndex(where: { $0.title == TaskAction.date.title }) {
            if bar { menu.items[index].title += "…" } else { menu.items[index].submenu = TaskDateMenu.menu(dateItems()) }
        }
        let blocks = blockOptions()
        if !blocks.isEmpty {
            let parent = NSMenuItem(title: "Añadir a", action: nil, keyEquivalent: ""), submenu = NSMenu(title: parent.title)
            submenu.autoenablesItems = false
            for block in blocks { submenu.addItem(TaskMenuAction(title: block.label, keyEquivalent: "") { [weak self] in self?.onAddToBlock(block.id) }) }
            parent.submenu = submenu
            menu.insertItem(parent, at: menu.items.firstIndex(where: \.isSeparatorItem) ?? menu.items.count)
        }
        return menu
    }

    // MARK: Date

    func dateItems() -> [NSMenuItem] {
        TaskDateMenu.items(item, due: item.due, refusal: TaskDateMenu.refusal(item, keepsDates: keepsDates()), today: today, calendar: calendar,
                           choose: { [weak self] in self?.setDate($0) }, other: { [weak self] in self?.pickDay() })
    }
    func showDates() {
        if look.filling { choose(); return }
        guard !item.completed, !look.placeholder else { return }
        TaskDateMenu.menu(dateItems()).popUp(positioning: nil, at: NSPoint(x: dateButton.frame.minX, y: dateButton.frame.maxY + 2), in: self)
    }
    func setDate(_ date: String?) {
        let changes = TaskDateMenu.changes(item, to: date, now: today, calendar: calendar)
        if !changes.isEmpty { onEdit(item.id, changes) }
    }
    private func pickDay() {
        TaskDayPicker.show(from: self, rect: dateButton.frame, date: item.due?.date, today: today, calendar: calendar) { [weak self] in self?.setDate($0) }
    }

    // MARK: VoiceOver

    /// Built on demand, so offscreen rows keep no closures.
    public override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        guard !look.placeholder else { return [] }
        func action(_ name: String, _ run: @escaping (TaskRowView) -> Void) -> NSAccessibilityCustomAction {
            NSAccessibilityCustomAction(name: name) { [weak self] in guard let self else { return false }; run(self); return true }
        }
        if look.free { return [action("Asignarme") { $0.take() }, action("Ver detalles") { $0.onClick() }] }
        if look.filling { return [action(look.picked ? "Quitar del bloque" : "Añadir al bloque") { $0.onClick() }] }
        var result = [action(item.completed ? "Marcar como pendiente" : "Completar") { $0.toggleComplete() }]
        if !item.completed && !look.active { result.append(action(look.switching ? "Cambiar a esta tarea" : "Preparar bloque") { $0.start() }) }
        if openButton != nil { result.append(action("Abrir enlace") { $0.onOpenLink($0.item.id) }) }
        result.append(action("Ver detalles") { $0.onClick() })
        for each in actions where each != .date { result.append(action(each.title) { $0.perform(each) }) }
        if !item.completed, TaskDateMenu.refusal(item, keepsDates: keepsDates()) == nil {
            for choice in TaskDateMenu.choices(item.due, repeats: item.repeats != nil, today: today, calendar: calendar) {
                result.append(action(choice.date == nil ? choice.title : "Fecha: " + choice.title) { $0.setDate(choice.date) })
            }
            for block in blockOptions() { result.append(action("Añadir al bloque " + block.label) { $0.onAddToBlock(block.id) }) }
        }
        if look.state == .conflict { result.append(action("Quedarme con esta") { $0.onKeepMine($0.item.id) }) }
        return result
    }

    // MARK: Mouse and keyboard

    public override func becomeFirstResponder() -> Bool { onFocus(); DispatchQueue.main.async { [weak self] in self?.refreshControls() }; return true }
    public override func resignFirstResponder() -> Bool { DispatchQueue.main.async { [weak self] in self?.refreshControls() }; return true }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // A row that moves under a still pointer gets no mouseExited: ask where the pointer is now.
        settleHover()
    }
    /// Drops a hover the pointer already left: after a move, a resize or a scroll.
    func settleHover() {
        if pointerInside, let window, let point = Self.pointer(window), !bounds.contains(convert(point, from: nil)) { pointerInside = false; hovered = false }
    }
    public override func mouseEntered(with event: NSEvent) { pointerInside = true; hovered = true }
    public override func mouseExited(with event: NSEvent) { pointerInside = false; hovered = false }
    public override func cursorUpdate(with event: NSEvent) { Pointer.update(event) }
    public func pointerCursor(at point: NSPoint) -> NSCursor? { nil }

    public override func mouseDown(with event: NSEvent) {
        if look.placeholder { window?.makeFirstResponder(self); return }
        if event.clickCount == 2, !look.filling, !look.free { dragStart = nil; _ = onEscape(); beginEditing(); return }
        dragStart = convert(event.locationInWindow, from: nil)
        if editor == nil { window?.makeFirstResponder(self) }
    }
    public override func mouseDragged(with event: NSEvent) {
        guard editor == nil, let start = dragStart else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - start.x, point.y - start.y) > 4 else { return }
        dragStart = nil
        let dragging = NSDraggingItem(pasteboardWriter: pasteboardItem()), image = NSImage(size: bounds.size)
        if let rep = bitmapImageRepForCachingDisplay(in: bounds) { cacheDisplay(in: bounds, to: rep); image.addRepresentation(rep) }
        dragging.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [dragging], event: event, source: self)
    }
    public override func mouseUp(with event: NSEvent) {
        let clicked = dragStart != nil && event.clickCount == 1
        dragStart = nil
        if clicked && editor == nil { onClick() }
    }
    /// What a drag carries: the task id under `TasksUI.dragType`, and the title as plain text.
    func pasteboardItem() -> NSPasteboardItem {
        let value = NSPasteboardItem()
        value.setString(item.id, forType: TasksUI.dragType); value.setString(item.title, forType: .string)
        return value
    }
    public func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.copy, .generic] : []
    }

    public override func keyDown(with event: NSEvent) {
        // Held down, only ⇥ and the arrows go on: the focus moves to the next task, and a held ⌫ would take one after another.
        if event.isARepeat, ![48, 123, 124, 125, 126].contains(event.keyCode) { return }
        if look.placeholder, ![125, 126].contains(event.keyCode) { super.keyDown(with: event); return }
        switch event.keyCode {
        case 36, 76, 49 where look.free: onClick()
        case 36, 76: look.filling ? onClick() : beginEditing()
        case 49: look.filling ? onClick() : (item.completed ? toggleComplete() : onAnswer(toggleComplete))
        case 53: if editor != nil { endEditing() } else if !onEscape() { super.keyDown(with: event) }
        case 123 where !event.modifierFlags.contains(.command): onLane(-1)
        case 124 where !event.modifierFlags.contains(.command): onLane(1)
        case 125 where !event.modifierFlags.contains(.option): onMove(1)
        case 126 where !event.modifierFlags.contains(.option): onMove(-1)
        default:
            let plain = event.modifierFlags.intersection([.command, .control, .option]).isEmpty, key = event.charactersIgnoringModifiers ?? ""
            if plain, editor == nil, !actions.isEmpty, key.lowercased() == "k" { showActions() }
            else if plain, openButton != nil, editor == nil, key.lowercased() == "o" { onOpenLink(item.id) }
            else if plain, let action = TaskActions.action(forKey: key, keyCode: event.keyCode), actions.contains(action) { perform(action) }
            else { super.keyDown(with: event) }
        }
    }
    /// ⌘1–4 choose the priority while the editor is open, as the capture does.
    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let editor, event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
           let digit = event.charactersIgnoringModifiers.flatMap(Int.init), (1...4).contains(digit) {
            editor.choosePriority(digit); return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
