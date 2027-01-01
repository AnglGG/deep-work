import AppKit

/// Editing a task in its row: title, project (where it is saved), date and priority, and «Guardar ↵». Esc cancels; leaving it
/// saves, like a field in Todoist. Only what was changed is written, against the task as it was when editing began, so a
/// refresh that arrives meanwhile is never reverted.
final class TaskRowEditor: NSObject, NSTextFieldDelegate {
    unowned let row: TaskRowView
    let base: TaskItem
    let title: NSTextField, project: EditorChip, date: EditorChip, priority: EditorChip
    let save: SystemButton
    private(set) var chosenPriority: Int, chosenDate: String?
    /// nil: where it was.
    private(set) var chosenPlace: TaskPlace?
    private let places: [TaskPlace], home: String
    private(set) var error: String?
    var height: CGFloat { 12 + 32 + 10 + EditorTokens.chipHeight + 10 + EditorTokens.buttonHeight + 12 }
    var controls: [NSView] { [title, project, date, priority, save] }

    init(_ row: TaskRowView) {
        self.row = row; base = row.item
        chosenPriority = base.priority; chosenDate = base.due?.date
        let font = NSFont.systemFont(ofSize: 15, weight: .semibold), origin = TaskText.origin(base.origin)
        title = NSTextField(string: base.title)
        title.isBordered = false; title.isBezeled = false; title.drawsBackground = false; title.focusRingType = .none
        title.font = font; title.textColor = EditorTokens.ink; title.cell?.lineBreakMode = .byTruncatingTail
        title.placeholderAttributedString = NSAttributedString(string: "¿Qué hay que hacer?", attributes: [.font: font, .foregroundColor: EditorTokens.faint])
        title.setAccessibilityLabel("Título")
        // The project says where the task lives: another one may be in another service.
        home = row.look.project?.name ?? (base.project.isEmpty ? "Sin proyecto" : base.project)
        let home = home, places = row.places(base)
        self.places = places
        project = EditorChip(home, mark: row.look.project?.logo.map { .picture($0) } ?? .none, label: "Proyecto")
        project.isEnabled = places.contains { $0.project.name != home }
        project.toolTip = project.isEnabled ? "Se guarda en \(origin)" : base.parentID != nil ? "Va con su tarea" : "Se guarda en \(origin) y no puede ir a otro sitio"
        date = EditorChip("", label: "Fecha")
        priority = EditorChip("", label: "Prioridad")
        save = SystemButton("Guardar").prominent()
        super.init()
        save.toolTip = "Guarda en \(origin) (↵) · esc descarta"
        save.handler = { [weak self] in self?.commit() }
        title.delegate = self
        let refusal = TaskDateMenu.refusal(base, keepsDates: row.keepsDates())
        date.isEnabled = refusal == nil; date.toolTip = refusal
        date.items = { [weak self] in self?.dateItems() ?? [] }
        if project.isEnabled { project.items = { [weak self] in self?.projectItems() ?? [] } }
        priority.items = { [weak self] in
            (1...4).map { value in
                EditorChip.Item(value == 4 ? "Sin prioridad" : "Prioridad \(value)", key: "\(value)", on: self?.chosenPriority == value,
                                mark: .flag(priority: value)) { self?.choosePriority(value) }
            }
        }
        for chip in [project, date, priority] { chip.onBlur = { [weak self] in self?.saveIfFocusLeft() } }
        save.onBlur = { [weak self] in self?.saveIfFocusLeft() }
        // ⌘Q with it open: there is no later turn for `saveIfFocusLeft`.
        NotificationCenter.default.addObserver(self, selector: #selector(leaving), name: NSApplication.willTerminateNotification, object: nil)
        let loop: [NSView] = [title, project, date, priority, save]
        for (index, view) in loop.enumerated() { view.nextKeyView = loop[(index + 1) % loop.count] }
        choosePriority(chosenPriority); chooseDate(chosenDate)
    }

    func projectItems() -> [EditorChip.Item] {
        let current = chosenPlace?.project.name ?? home
        return places.map { place in
            EditorChip.Item(place.project.name, detail: place.detail, on: place.project.name == current, mark: Self.mark(place.project)) { [weak self] in self?.choosePlace(place) }
        }
    }
    private static func mark(_ project: TaskProject) -> EditorChip.Mark {
        project.logo.map { .picture($0) } ?? .logo(EditorTokens.muted, String(project.name.prefix(1)).uppercased())
    }
    func choosePlace(_ place: TaskPlace) {
        chosenPlace = place.project.name == home ? nil : place
        project.title = place.project.name; project.mark = Self.mark(place.project)
        project.toolTip = "Se guarda en \(TaskText.origin(place.origin))"; save.toolTip = "Guarda en \(TaskText.origin(place.origin)) (↵) · esc descarta"
        row.needsLayout = true; row.needsDisplay = true
    }
    func dateItems() -> [EditorChip.Item] {
        var items = TaskDateMenu.choices(chosenDate.map { TaskDue(date: $0) }, repeats: base.repeats != nil, today: row.today, calendar: row.calendar).map { choice in
            EditorChip.Item(choice.title, detail: choice.detail, on: choice.date == chosenDate) { [weak self] in self?.chooseDate(choice.date) }
        }
        items.insert(EditorChip.Item("Elegir día…") { [weak self] in
            guard let self else { return }
            TaskDayPicker.show(from: date, rect: date.bounds, date: chosenDate, today: row.today, calendar: row.calendar) { [weak self] in self?.chooseDate($0) }
        }, at: items.count - (items.last?.title == "Quitar fecha" ? 1 : 0))
        return items
    }
    func chooseDate(_ value: String?) {
        chosenDate = value
        let text = value.map { TaskText.when(TaskDue(date: $0), today: row.today, calendar: row.calendar) } ?? "Sin fecha"
        date.title = text.prefix(1).uppercased() + text.dropFirst()
        row.needsLayout = true
    }
    func choosePriority(_ value: Int) {
        chosenPriority = value
        priority.title = value >= 4 ? "" : "P\(value)"; priority.mark = .flag(priority: value)
        priority.setAccessibilityValue(value >= 4 ? "Sin prioridad" : "Prioridad \(value)")
        row.needsLayout = true
    }

    /// `refocus` puts the cursor back on an empty title; when focus has already gone elsewhere the error only shows.
    func commit(refocus: Bool = true) {
        guard let changes = changes() else {
            error = "Ponle un título"; row.needsDisplay = true
            if refocus { row.window?.makeFirstResponder(title) }
            return
        }
        row.endEditing()
        if !changes.isEmpty { row.onEdit(base.id, changes) }
    }

    var hasFocus: Bool {
        guard let responder = row.window?.firstResponder else { return false }
        return controls.contains { responder === $0 } || responder === title.currentEditor()
    }
    @objc private func leaving() { if row.editor === self { commit(refocus: false) } }
    /// Its row goes from the list with it open (done elsewhere, another day, a filter): what is written is saved all the same, once the list has settled.
    func rowGone() {
        guard row.editor === self, let changes = changes(), !changes.isEmpty else { return }
        row.editor = nil
        DispatchQueue.main.async { [edit = row.onEdit, id = base.id] in edit(id, changes) }
    }
    /// What he has changed; nil: the title is empty.
    private func changes() -> [TaskChange]? {
        guard var changes = TaskText.titleChange(base, title.stringValue) else { return nil }
        if chosenDate != base.due?.date { changes += TaskDateMenu.changes(base, to: chosenDate, now: row.today, calendar: row.calendar) }
        if chosenPriority != base.priority { changes.append(.setPriority(chosenPriority)) }
        // Last: what else changed is written where it was, and goes with it.
        if let place = chosenPlace { changes.append(.move(to: place.origin, place: place.place)) }
        return changes
    }
    /// Checked once focus has settled: moving between its own controls does not save.
    func saveIfFocusLeft() {
        DispatchQueue.main.async { [weak self] in
            guard let self, row.editor === self, row.window != nil, !hasFocus else { return }
            commit(refocus: false)
        }
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): commit(); return true
        case #selector(NSResponder.cancelOperation(_:)): row.endEditing(); return true
        default: return false
        }
    }
    func controlTextDidBeginEditing(_ notification: Notification) { row.needsDisplay = true }
    func controlTextDidEndEditing(_ notification: Notification) { row.needsDisplay = true; saveIfFocusLeft() }

    // MARK: Layout and drawing

    func layout(in width: CGFloat) {
        let left: CGFloat = 12, right = width - 12, chip = EditorTokens.chipHeight, y: CGFloat = 12 + 32 + 10
        title.frame = NSRect(x: left + 10, y: 12 + 6, width: right - left - 20, height: 20)
        let flag = priority.intrinsicContentSize.width, when = date.intrinsicContentSize.width
        let whole = project.intrinsicContentSize.width, room = right - left - flag - when - 2 * EditorTokens.chipGap
        // A project's name is not cut for the flag: it goes down beside «Guardar».
        let below = project.isEnabled && whole > room
        let name = max(50, min(whole, below ? right - left - when - EditorTokens.chipGap : room))
        project.frame = NSRect(x: left, y: y, width: name, height: chip)
        date.frame = NSRect(x: project.frame.maxX + EditorTokens.chipGap, y: y, width: when, height: chip)
        priority.frame = below ? NSRect(x: left, y: y + chip + 10 + (EditorTokens.buttonHeight - chip) / 2, width: flag, height: chip)
            : NSRect(x: date.frame.maxX + EditorTokens.chipGap, y: y, width: flag, height: chip)
        let size = save.intrinsicContentSize.width
        save.frame = NSRect(x: right - size, y: y + chip + 10, width: size, height: EditorTokens.buttonHeight)
    }
    func draw(in shape: NSBezierPath) {
        EditorTokens.card.setFill(); shape.fill()
        shape.lineWidth = 1; EditorTokens.hairline.setStroke(); shape.stroke()
        EditorTokens.drawField(NSRect(x: 12, y: 12, width: row.bounds.width - 24, height: 32), focused: row.window?.firstResponder === title.currentEditor(), radius: 10)
        if let error {
            let x = priority.frame.minY >= save.frame.minY - 4 ? priority.frame.maxX + 8 : 14
            row.style.line(error, x: x, top: save.frame.minY, width: save.frame.minX - x - 8, height: save.frame.height, font: row.style.font(12), color: row.style.danger)
        }
    }
}

extension TaskRowView {
    public func beginEditing() {
        guard !look.placeholder, editor == nil else { return }
        let editor = TaskRowEditor(self)
        self.editor = editor
        for view in editor.controls { addSubview(view) }
        editingChanged()
        layoutSubtreeIfNeeded()
        for (index, view) in editor.controls.dropFirst().enumerated() { Motion.showEditorField(view, delay: Double(index) * 0.03) }
        window?.makeFirstResponder(editor.title)
        editor.title.currentEditor()?.selectAll(nil)
    }
    func endEditing() {
        guard let editor else { return }
        let hadFocus = editor.hasFocus
        self.editor = nil
        editor.title.delegate = nil
        for view in editor.controls { view.removeFromSuperview() }
        editingChanged()
        if hadFocus || window?.firstResponder == nil || window?.firstResponder === window { window?.makeFirstResponder(self) }
    }
    /// The card is the editor's alone while it is open: no circles under it.
    private func editingChanged() {
        checkbox.isHidden = editor != nil; childBoxes.forEach { $0.isHidden = editor != nil }; keepButton?.isHidden = editor != nil; openButton?.isHidden = editor != nil
        frame.size.height = preferredHeight
        refreshControls(); onResize()
    }
}
