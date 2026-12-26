import AppKit

/// The calendar's shortcuts and the context menu of a block or a free slot (BloqueGestos 2, 4, 5).
extension PlannerGrid {
    var selectedItem: PlannerItem? { selectedID.flatMap { id in state.items.first { $0.id == id } } }
    /// The next block of today that can still start (none while one runs).
    var nextID: String? {
        guard !state.items.contains(where: { $0.kind == .block && $0.active }) else { return nil }
        return state.items.filter { $0.kind == .block && !$0.done && !$0.finished && $0.end > state.now
            && state.calendar.isDate($0.start, inSameDayAs: state.now) }.min { $0.start < $1.start }?.id
    }
    /// The boxes in the order ↑ ↓ walk them, and the first that is not over.
    private var walk: [PlannerItem] { placements.map(\.item).filter { [.block, .event].contains($0.kind) }.sorted { a, b in a.start != b.start ? a.start < b.start : a.id < b.id } }
    var upcoming: PlannerItem? { let boxes = walk; return boxes.first { $0.end > state.now } ?? boxes.last }
    /// ⌫ ↵ esc ⌥↑ ⌥↓ ⌃⌥ and an arrow, c and ⌘E ⌘D ⌘C ⌘V. True when handled.
    func handleKey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if composing != nil {
            if flags == .command, event.keyCode == 36 || event.keyCode == 76 { onComposeCommit(); return true }
            if flags == .command, (event.charactersIgnoringModifiers ?? "").lowercased() == "e" { onComposeMore(); return true }
            if flags == .option || flags == [.option, .shift], event.keyCode == 126 || event.keyCode == 125 {
                onComposeStep(event.keyCode == 125 ? 1 : -1, flags.contains(.shift)); return true
            }
            if event.keyCode == 53 { onComposeCancel(); return true }
        }
        if draft != nil, flags == .command, event.keyCode == 36 || event.keyCode == 76 { commitDraft(more: true); return true }
        // ⌥↑ ⌥↓ resize the draft; ⇧⌥↓ lets it run over the next busy item on purpose (as ⇧ while dragging).
        if draft != nil, flags == .option || flags == [.option, .shift], event.keyCode == 126 || event.keyCode == 125 {
            adjustDraftDuration(step: event.keyCode == 125 ? 1 : -1, overlap: flags.contains(.shift)); return true
        }
        if draft != nil, event.keyCode != 53 { return false }
        if event.keyCode == 53 { if correction != nil || gesture != nil || draft != nil || selectedID != nil { cancel(); return true }; return false }
        if flags == [], (event.charactersIgnoringModifiers ?? "").lowercased() == "c" {
            onQuickCreate(); return true
        }
        if flags == .command, event.charactersIgnoringModifiers == "v" {
            guard canPaste(), let time = pointerTime ?? selectedItem?.end else { return false }
            onPaste(time); return true
        }
        // ↑ ↓ walk the blocks and events by time (keyboard reach to every box); the first ↓ picks what comes next.
        if flags == [], event.keyCode == 125 || event.keyCode == 126 {
            let ordered = walk
            guard let upcoming else { return false }
            let step = event.keyCode == 125 ? 1 : -1
            let target: PlannerItem
            if let current = ordered.firstIndex(where: { $0.id == selectedID }) {
                target = ordered[max(0, min(ordered.count - 1, current + step))]
            } else { target = upcoming }
            select(target.id, grip: false); showsFocus = true
            if let view = itemViews[target.id] { scrollToVisible(view.frame.insetBy(dx: 0, dy: -24)) }
            NSAccessibility.post(element: itemViews[target.id] as Any, notification: .focusedUIElementChanged)
            return true
        }
        // ↵ with nothing selected: «¿Qué haces a las 13:00?» for the first free time in view.
        if flags == [], event.keyCode == 36 || event.keyCode == 76, selectedID == nil, let gap = gaps.first {
            if let fn = onGapAt { fn(gap, gap.start) } else { onGap(gap) }
            return true
        }
        guard let item = selectedItem else { return false }
        // The event's own fields change by key only where the menu offers them (`fieldsEditable`, the card's
        // `editable`): a worked or running block, a stale or foreign event take no ⌫, ⌘E, ⌘D or ⌥↑/⌥↓.
        let editable = fieldsChange(item)
        switch (flags, event.keyCode, event.charactersIgnoringModifiers ?? "") {
        // Never while the block's card is open (`detailOpen`): there ⌫ belongs to the card's rows.
        case ([], 51, _), ([], 117, _): guard editable, !detailOpen() else { return false }; onDelete(item.id)
        // ↵ opens the selected block's card, as a click (Abrir ↵); starting it is ▶, its action or «Empezar ahora».
        case ([], 36, _), ([], 76, _): onOpenFocused(item.id)
        case (.command, _, "e"): guard editable else { return false }; onEdit(item.id)
        case (.command, _, "d"): guard editable else { return false }; onDuplicate(item.id)
        case (.command, _, "c"): onCopy(item.id)
        case (.option, 126, _), (.option, 125, _):
            guard editable else { return false }
            stretch(item, longer: event.keyCode == 125)
        // ⌃⌥ and an arrow, Calendar's own: a quarter earlier or later, or the day before or after. One press, one step.
        case ([.control, .option], 123...126, _):
            guard editable, !detailOpen() else { return false }
            return event.isARepeat || moveByKey(item, event.keyCode)
        default: return false
        }
        return true
    }
    private func stretch(_ item: PlannerItem, longer: Bool) {
        let step = TimeInterval(PlannerGeometry.snapMinutes * 60)
        let end = max(item.start.addingTimeInterval(step), item.end.addingTimeInterval(longer ? step : -step))
        guard end != item.end else { return }
        commit(arrange(item.id, start: item.start, end: end, resizing: true) ?? PlannerRearrangement(block: .init(id: item.id, start: item.start, end: end)))
    }
    /// Moves a block as dragging it there would, with the day stepping aside. False: that day is not in view.
    @discardableResult private func moveByKey(_ item: PlannerItem, _ key: UInt16) -> Bool {
        let change: PlannerRearrangement?
        if key == 123 || key == 124 {
            guard let start = state.calendar.date(byAdding: .day, value: key == 124 ? 1 : -1, to: item.start), geometry.dayIndex(start) != nil else { return false }
            change = arrange(item.id, start: start, end: start.addingTimeInterval(item.end.timeIntervalSince(item.start)), resizing: false)
        } else { change = stepped(item, later: key == 125) }
        guard let change, change.block.start != item.start else { return true }
        commit(change)
        select(item.id, grip: false); showsFocus = true
        if let view = itemViews[item.id] {
            scrollToVisible(view.frame.insetBy(dx: 0, dy: -24))
            NSAccessibility.post(element: view, notification: .valueChanged)
        }
        return true
    }
    /// The next quarter of an hour that way. Against a meeting it goes past it, also upwards; within its own day.
    private func stepped(_ item: PlannerItem, later: Bool) -> PlannerRearrangement? {
        let step = TimeInterval(PlannerGeometry.snapMinutes * 60), quarter = item.start.timeIntervalSince1970 / step
        var start = Date(timeIntervalSince1970: (later ? quarter.rounded(.down) + 1 : quarter.rounded(.up) - 1) * step)
        while state.calendar.isDate(start, inSameDayAs: item.start) {
            if let change = arrange(item.id, start: start, end: start.addingTimeInterval(item.end.timeIntervalSince(item.start)), resizing: false),
               state.calendar.isDate(change.block.end.addingTimeInterval(-1), inSameDayAs: item.start),
               later ? change.block.start > item.start : change.block.start < item.start { return change }
            start.addTimeInterval(later ? step : -step)
        }
        return nil
    }
    /// The one rule for Editar, Duplicar, Color, Eliminar and resizing by key, in the menu and the shortcuts alike: an
    /// own item whose card lets its event fields change (`fieldsEditable`, i.e. `detail(id)?.editable ?? item.editable`).
    func fieldsChange(_ item: PlannerItem) -> Bool { item.editable && fieldsEditable(item.id) }

    /// Abrir, Editar, Duplicar, Copiar, Pegar · Empezar ahora, Color · Eliminar; on free time Pegar (and, on past free
    /// time, «Apuntar trabajo aquí…»).
    /// `bar`: from the menu bar, where the pointer is nowhere on the day: «Pegar» goes after the block.
    func contextMenu(for item: PlannerItem?, bar: Bool = false) -> NSMenu {
        let menu = NSMenu(); menu.autoenablesItems = false
        func add(_ title: String, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, enabled: Bool = true, _ run: @escaping () -> Void) {
            let entry = PlannerMenuItem(title, key: key, modifiers: modifiers, run: run); entry.isEnabled = enabled; menu.addItem(entry)
        }
        let time = bar ? item?.end : pointerTime
        guard let item else {
            add("Pegar", "v", enabled: canPaste() && time != nil) { [weak self] in if let time { self?.onPaste(time) } }
            // Past free time can be noted as work.
            if let time, let work = workRange(at: time) {
                menu.addItem(.separator())
                add("Apuntar trabajo aquí…", "", []) { [weak self] in self?.beginDraft(work.start, work.end, noting: true) }
            }
            return menu
        }
        // The event's own fields (Editar, Duplicar, Color, Eliminar) only where the caller lets them change: a foreign
        // event, a stale one or a worked block (its card is read-only, `fieldsEditable`) leaves them out of the menu.
        let id = item.id, editable = fieldsChange(item)
        add("Abrir", "\r", []) { [weak self] in self?.onOpen(id) }
        if !item.guests, let parts = item.stretches {
            for part in parts {
                let hour = part.start.formatted(date: .omitted, time: .shortened)
                add("Ajustar trabajo de las " + hour + "…", "", []) { [weak self] in self?.editTime(item.pauseOwner ?? id, part) }
            }
        }
        if editable {
            add("Editar", "e") { [weak self] in self?.onEdit(id) }
            if let action = taskTransfer(id) { add(action.title, "", [], action.run) }
            add("Duplicar", "d") { [weak self] in self?.onDuplicate(id) }
        }
        add("Copiar", "c") { [weak self] in self?.onCopy(id) }
        add("Pegar", "v", enabled: canPaste() && time != nil) { [weak self] in if let time { self?.onPaste(time) } }
        menu.addItem(.separator())
        if let link = item.joinURL { add("Unirse") { [weak self] in self?.onJoin(link) } }
        if item.kind == .block {
            if item.active { add(PlannerStartButton.finishLabel) { [weak self] in self?.onFinish(id) } }
            else if item.finished { add(PlannerStartButton.resumeLabel, enabled: item.resumable) { [weak self] in self?.onResume(id) } }
            else if item.end > state.now || item.session != nil { add("Empezar ahora", enabled: !item.done) { [weak self] in self?.onStart(id) } }
            if itemViews[id]?.canClaim == true { add("Lo hice") { [weak self] in self?.onDidIt(id) } }
            if let to = item.moveTo, let text = itemViews[id]?.moveLabel(whole: true) { add(text) { [weak self] in self?.moveLater(id, to) } }
            if item.clash, !item.guests { add("Reajustar") { [weak self] in self?.onReadjust(id) } }
        }
        guard editable else {
            if menu.items.last?.isSeparatorItem == true { menu.removeItem(at: menu.numberOfItems - 1) }
            return menu
        }
        let moves = NSMenu(); moves.autoenablesItems = false
        func arrow(_ code: Int) -> String { String(Character(UnicodeScalar(UInt16(code))!)) }
        func move(_ title: String, _ key: Int, _ modifiers: NSEvent.ModifierFlags, enabled: Bool = true, _ run: @escaping (PlannerGrid, PlannerItem) -> Void) {
            let entry = PlannerMenuItem(title, key: arrow(key), modifiers: modifiers) { [weak self] in
                guard let self, let now = state.items.first(where: { $0.id == id }) else { return }
                run(self, now)
            }
            entry.isEnabled = enabled; moves.addItem(entry)
        }
        func inView(_ days: Int) -> Bool { state.calendar.date(byAdding: .day, value: days, to: item.start).map { geometry.dayIndex($0) != nil } ?? false }
        move("15 minutos antes", NSUpArrowFunctionKey, [.control, .option]) { $0.moveByKey($1, 126) }
        move("15 minutos después", NSDownArrowFunctionKey, [.control, .option]) { $0.moveByKey($1, 125) }
        move("Al día anterior", NSLeftArrowFunctionKey, [.control, .option], enabled: inView(-1)) { $0.moveByKey($1, 123) }
        move("Al día siguiente", NSRightArrowFunctionKey, [.control, .option], enabled: inView(1)) { $0.moveByKey($1, 124) }
        moves.addItem(.separator())
        move("Alargar 15 minutos", NSDownArrowFunctionKey, .option) { $0.stretch($1, longer: true) }
        move("Acortar 15 minutos", NSUpArrowFunctionKey, .option) { $0.stretch($1, longer: false) }
        let place = NSMenuItem(title: "Mover", action: nil, keyEquivalent: ""); place.submenu = moves
        menu.addItem(place)
        let colors = NSMenu()
        for (colorID, name, color) in [("", "Color del calendario", palette.muted)] + Theme.googleColors.map({ ($0.id, $0.name, $0.color) }) {
            let entry = PlannerMenuItem(name, key: "", modifiers: [], run: { [weak self] in self?.onColor(id, colorID) })
            entry.image = PlannerMenuItem.swatch(color, dashed: colorID.isEmpty)
            colors.addItem(entry)
        }
        let color = NSMenuItem(title: "Color", action: nil, keyEquivalent: ""); color.submenu = colors
        menu.addItem(color)
        menu.addItem(.separator())
        add("Eliminar", String(UnicodeScalar(NSBackspaceCharacter)!), []) { [weak self] in self?.onDelete(id) }
        return menu
    }

    /// What «Apuntar trabajo aquí…» drafts: the half hour from the slot at `time`, never past now. Nil for the future.
    func workRange(at time: Date) -> DateInterval? {
        let step = TimeInterval(PlannerGeometry.snapMinutes * 60)
        let start = Date(timeIntervalSince1970: (time.timeIntervalSince1970 / step).rounded(.down) * step)
        let end = min(start.addingTimeInterval(1800), state.now)
        return end > start ? DateInterval(start: start, end: end) : nil
    }
}
