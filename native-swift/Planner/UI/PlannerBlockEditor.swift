import AppKit

/// A one-line `ed-field` text box (BloqueEditor): control fill, strong line, radius 6, 28 pt high.
final class BlockInput: NSView, NSTextFieldDelegate {
    let field = NSTextField()
    var invalid = false { didSet { needsDisplay = true } }
    var onChange: (String) -> Void = { _ in }
    var onEnter: (() -> Void)?
    override var isFlipped: Bool { true }
    init(_ text: String, placeholder: String = "", centered: Bool = false, label: String) {
        super.init(frame: .zero)
        field.stringValue = text; field.placeholderString = placeholder
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.font = NSFont.systemFont(ofSize: 13); field.textColor = Theme.text
        field.alignment = centered ? .center : .natural; field.cell?.isScrollable = true; field.cell?.wraps = false
        field.delegate = self; field.setAccessibilityLabel(label)
        addSubview(field)
    }
    required init?(coder: NSCoder) { fatalError() }
    var text: String { get { field.stringValue } set { field.stringValue = newValue } }
    override func layout() { super.layout(); field.frame = NSRect(x: 8, y: (bounds.height - 17) / 2, width: bounds.width - 16, height: 17) }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: 7.5)
        Theme.control.setFill(); path.fill(); (invalid ? Theme.error : Theme.cardBorder(Theme.control)).setStroke(); path.stroke()
    }
    func controlTextDidChange(_ notification: Notification) { invalid = false; onChange(field.stringValue) }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)), let onEnter, NSApp.currentEvent?.modifierFlags.contains(.command) != true {
            onEnter(); return true
        }
        return false
    }
}

/// BloqueEditor: the sheet that drops from the top bar over a scrim, with every field of a Google Calendar event
/// (title, when, all day, repetition, calendar, the 11 colours, Meet, guests, linked task, description). It edits a
/// `PlannerBlockDraft` and hands it back on «Guardar» (⌘↵); «Cancelar» and esc leave nothing written. The view
/// fills the area under the top bar; the sheet sits at `sheetX` and the repeat menu and custom panel beside it.
public final class PlannerBlockEditor: NSView {
    public private(set) var draft: PlannerBlockDraft
    public var onSave: (PlannerBlockDraft) -> Void = { _ in }
    public var onCancel: () -> Void = {}
    /// Tasks offered by «Cambiar» (today's open tasks), already worded.
    public var taskChoices: [PlannerBlockDetail.Task] = []
    /// Recent guests from cached Google Calendar events, used to autocomplete partial names/emails in `guestInput`.
    public var recentGuests: [PlannerBlockDraft.Guest] = []
    public var sheetX: CGFloat = 228 { didSet { needsLayout = true } }
    let calendar: Calendar
    static let sheetWidth: CGFloat = 610, labelX: CGFloat = 22, fieldX: CGFloat = 138
    let sheet = BlockSheet()
    let title = NSTextField()
    let date = BlockInput("", label: "Fecha"), start = BlockInput("", centered: true, label: "Empieza"), end = BlockInput("", centered: true, label: "Termina")
    /// The end's own date, on a second «Cuándo» line, for a timed event that ends on another day.
    let endDate = BlockInput("", label: "Fecha de fin")
    var spansDays = false
    lazy var allDay = BlockButton("Todo el día", style: .check(false)) { [weak self] in self?.toggleAllDay() }
    lazy var repeats = BlockButton("", style: .field, label: "Repetición") { [weak self] in self?.toggleRepeatMenu() }
    /// Deep work or a normal block: unchecked, the block is not focus and its distraction is not counted.
    lazy var deepWork = BlockButton("Deep work", style: .check(true)) { [weak self] in self?.draft.deep.toggle(); self?.relayout() }
    lazy var calendarButton = BlockButton("", style: .field, label: "Calendario") { [weak self] in self?.chooseCalendar() }
    var swatches: [BlockButton] = []
    lazy var meet = BlockButton("Añadir Google Meet", style: .bordered) { [weak self] in self?.toggleMeet() }
    let guestInput = BlockInput("", placeholder: "Añadir por nombre o correo", label: "Añadir invitado")
    var guestRemovers: [BlockButton] = []
    lazy var changeTask = BlockButton("Cambiar", style: .link) { [weak self] in self?.chooseTask() }
    lazy var removeTask = BlockButton("Quitar", style: .link) { [weak self] in self?.draft.task = nil; self?.relayout() }
    let notesScroll = NSScrollView(), notes = NSTextView()
    lazy var cancel = BlockButton("Cancelar", style: .bordered) { [weak self] in self?.onCancel() }
    lazy var save = BlockButton("Guardar", style: .primary) { [weak self] in self?.commit() }
    var repeatMenu: PlannerRepeatMenu?
    var panel: PlannerRepeatPanel?
    public override var isFlipped: Bool { true }

    public init(_ draft: PlannerBlockDraft, calendar: Calendar) {
        self.draft = draft; self.calendar = calendar
        super.init(frame: NSRect(x: 0, y: 0, width: 1200, height: 800))
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Editar bloque")
        addSubview(sheet)
        title.stringValue = draft.title; title.placeholderString = "Añadir título"
        title.isBordered = false; title.drawsBackground = false; title.focusRingType = .none
        title.font = NSFont.systemFont(ofSize: 20, weight: .semibold); title.textColor = Theme.text
        title.cell?.isScrollable = true; title.cell?.wraps = false; title.setAccessibilityLabel("Título")
        for view in [title, date, start, end, endDate, allDay, repeats, deepWork, calendarButton, meet, guestInput, changeTask, removeTask, notesScroll, cancel, save] as [NSView] {
            sheet.addSubview(view)
        }
        date.text = Self.dateText(draft.start, calendar)
        start.text = PlannerText.clock(draft.start, calendar); end.text = PlannerText.clock(draft.end, calendar)
        spansDays = !draft.allDay && calendar.startOfDay(for: draft.end.addingTimeInterval(-1)) != calendar.startOfDay(for: draft.start)
        endDate.text = Self.dateText(draft.end, calendar)
        for field in [date, start, end, endDate] { field.onChange = { [weak self] _ in self?.readWhen(); self?.sheet.needsDisplay = true } }
        for input in [date, start, end, endDate] { input.onEnter = { [weak self] in self?.commit() } }
        title.target = self; title.action = #selector(confirmTitle)
        guestInput.onEnter = { [weak self] in self?.addGuest() }
        repeats.chevron = true; calendarButton.chevron = true
        meet.leading = (.video, Theme.meet); save.trailing = "⌘↵"
        let swatchColors: [(String, NSColor?)] = [("", nil)] + Theme.googleColors.map { ($0.id, $0.color) }
        for (id, color) in swatchColors {
            let name = Theme.googleColors.first { $0.id == id }?.name ?? "Color del calendario"
            let button = BlockButton("", style: .swatch(color, false), label: name) { [weak self] in self?.draft.colorID = id; self?.relayout() }
            button.toolTip = name; swatches.append(button); sheet.addSubview(button)
        }
        notesScroll.drawsBackground = false; notesScroll.hasVerticalScroller = false; notesScroll.borderType = .noBorder
        notes.string = draft.notes; notes.font = NSFont.systemFont(ofSize: 13); notes.textColor = Theme.text; notes.drawsBackground = false
        notes.isRichText = false; notes.textContainerInset = NSSize(width: 6, height: 7); notes.setAccessibilityLabel("Descripción")
        notes.isVerticallyResizable = true; notes.autoresizingMask = [.width]
        notesScroll.documentView = notes
        sheet.editor = self
        relayout()
    }
    required init?(coder: NSCoder) { fatalError() }

    /// The title takes the keys with the caret after its text.
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window?.makeFirstResponder(title) == true else { return }
        title.currentEditor()?.selectedRange = NSRange(location: (title.stringValue as NSString).length, length: 0)
    }
    public override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) ?? self }
    public override func mouseDown(with event: NSEvent) {
        // A click on the scrim closes the open menu first, then the editor.
        if repeatMenu != nil || panel != nil { closeMenus() } else { onCancel() }
    }

    static func dateText(_ date: Date, _ calendar: Calendar) -> String {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "es_ES"); formatter.calendar = calendar; formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEE, d MMM yyyy"
        return formatter.string(from: date).replacingOccurrences(of: ".", with: "")
    }
    /// «sáb, 15 nov 2026», «15 nov 2026», «15/11/2026» or «15/11».
    static func parseDate(_ text: String, _ calendar: Calendar, near: Date) -> Date? {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "es_ES"); formatter.calendar = calendar; formatter.timeZone = calendar.timeZone
        formatter.isLenient = true
        let clean = text.trimmingCharacters(in: .whitespaces)
        for format in ["EEE, d MMM yyyy", "EEE d MMM yyyy", "d MMM yyyy", "d/M/yyyy", "d-M-yyyy"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: clean) ?? formatter.date(from: clean.replacingOccurrences(of: "  ", with: " ")) { return calendar.startOfDay(for: date) }
        }
        let parts = clean.split(separator: "/").compactMap { Int($0) }
        if parts.count == 2, var components = Optional(calendar.dateComponents([.year], from: near)) {
            components.day = parts[0]; components.month = parts[1]; return calendar.date(from: components)
        }
        return nil
    }
    /// «9:30», «09:30» or «9».
    static func parseClock(_ text: String) -> (Int, Int)? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":").map(String.init)
        guard let hour = parts.first.flatMap(Int.init), (0...24).contains(hour) else { return nil }
        let minute = parts.count > 1 ? Int(parts[1]) : 0
        guard let minute, (0..<60).contains(minute), parts.count <= 2, hour < 24 || minute == 0 else { return nil }
        return (hour, minute)
    }
    /// Reads the date and times into the draft; false (and the field marked) when one does not parse or end ≤ start.
    @discardableResult func readWhen() -> Bool {
        guard let day = Self.parseDate(date.text, calendar, near: draft.start) else { date.invalid = true; return false }
        if draft.allDay {
            let length = max(1, calendar.dateComponents([.day], from: calendar.startOfDay(for: draft.start), to: calendar.startOfDay(for: draft.end)).day ?? 1)
            draft.start = day; draft.end = calendar.date(byAdding: .day, value: length, to: day)!; return true
        }
        guard let from = Self.parseClock(start.text) else { start.invalid = true; return false }
        guard let to = Self.parseClock(end.text) else { end.invalid = true; return false }
        let begin = calendar.date(bySettingHour: from.0, minute: from.1, second: 0, of: day)!
        if spansDays {
            guard let last = Self.parseDate(endDate.text, calendar, near: draft.end) else { endDate.invalid = true; return false }
            let finish = to.0 == 24 ? calendar.date(byAdding: .day, value: 1, to: last)! : calendar.date(bySettingHour: to.0, minute: to.1, second: 0, of: last)!
            guard finish > begin else { end.invalid = true; return false }
            draft.start = begin; draft.end = finish; return true
        }
        var finish = to.0 == 24 ? calendar.date(byAdding: .day, value: 1, to: day)! : calendar.date(bySettingHour: to.0, minute: to.1, second: 0, of: day)!
        if finish <= begin { finish = calendar.date(byAdding: .day, value: 1, to: finish)! }
        draft.start = begin; draft.end = finish
        return true
    }
    func toggleAllDay() {
        readWhen(); draft.allDay.toggle(); spansDays = false
        if draft.allDay {
            let day = calendar.startOfDay(for: draft.start); draft.start = day; draft.end = calendar.date(byAdding: .day, value: 1, to: day)!
        } else {
            let day = calendar.startOfDay(for: draft.start), hour = max(8, min(22, calendar.component(.hour, from: Date())))
            draft.start = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)!; draft.end = draft.start.addingTimeInterval(3600)
            start.text = PlannerText.clock(draft.start, calendar); end.text = PlannerText.clock(draft.end, calendar)
        }
        relayout()
    }
    func toggleMeet() {
        if draft.meetURL.isEmpty { draft.addMeet.toggle() } else { draft.meetURL = ""; draft.addMeet = false }
        relayout()
    }
    func addGuest() {
        let raw = guestInput.text.trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty else { return }
        var email = raw, name = ""
        if !raw.contains("@") {
            let needle = raw.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_ES"))
            if let match = recentGuests.first(where: { guest in
                let hayEmail = guest.email.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_ES"))
                let hayName = guest.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_ES"))
                return (hayName.hasPrefix(needle) || hayEmail.hasPrefix(needle))
                    && !draft.guests.contains(where: { $0.email.lowercased() == guest.email.lowercased() })
            }) {
                email = match.email; name = match.name
            }
        }
        guard email.contains("@"), email.contains("."), !draft.guests.contains(where: { $0.email.lowercased() == email.lowercased() }) else {
            guestInput.invalid = true; return
        }
        draft.guests.append(.init(email: email, name: name, note: "se le enviará la invitación al guardar")); guestInput.text = ""; relayout()
    }
    func chooseCalendar() {
        let menu = NSMenu()
        for choice in draft.calendars {
            let item = PlannerMenuItem(choice.title, key: "", modifiers: []) { [weak self] in self?.draft.calendarID = choice.id; self?.relayout() }
            item.image = PlannerMenuItem.swatch(choice.color, dashed: false); item.state = choice.id == draft.calendarID ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: calendarButton.bounds.height + 4), in: calendarButton)
    }
    func chooseTask() {
        let menu = NSMenu()
        for task in taskChoices {
            let item = PlannerMenuItem(task.title, key: "", modifiers: []) { [weak self] in self?.draft.task = task; self?.relayout() }
            item.state = task.id == draft.task?.id ? .on : .off; menu.addItem(item)
        }
        if menu.items.isEmpty { menu.addItem(NSMenuItem(title: "No hay tareas abiertas", action: nil, keyEquivalent: "")) }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: changeTask.bounds.height + 4), in: changeTask)
    }
    /// Guardar: the draft with the typed title, times and description, or nothing when a field is wrong.
    @objc private func confirmTitle() { commit() }
    func commit() {
        guard readWhen() else { return }
        draft.title = title.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.notes = notes.string
        if !guestInput.text.isEmpty { addGuest() }
        onSave(draft)
    }
    /// esc closes the open menu, then the editor; ⌘↵ saves.
    public func handleKey(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 { if repeatMenu != nil || panel != nil { closeMenus() } else { onCancel() }; return true }
        if event.keyCode == 36 || event.keyCode == 76, event.modifierFlags.contains(.command) { commit(); return true }
        return false
    }
    public override func performKeyEquivalent(with event: NSEvent) -> Bool { handleKey(event) || super.performKeyEquivalent(with: event) }
    public override func cancelOperation(_ sender: Any?) { if repeatMenu != nil || panel != nil { closeMenus() } else { onCancel() } }

    // MARK: Repetition

    func repeatTitle() -> String {
        if draft.recurrence.isEmpty { return "No se repite" }
        return PlannerRepeat(rules: draft.recurrence)?.describe(draft.start, calendar) ?? "Personalizada"
    }
    func toggleRepeatMenu() { if repeatMenu == nil { showRepeatMenu() } else { closeMenus() } }
    /// Opens the Repetición menu beside the sheet (renders call it too).
    public func showRepeatMenu() {
        readWhen()
        let current = PlannerRepeat(rules: draft.recurrence)
        let presets = PlannerRepeat.presets(draft.start, calendar)
        var rows: [(String, Bool)] = [("No se repite", draft.recurrence.isEmpty)]
        rows += presets.map { ($0.describe(draft.start, calendar), $0 == current) }
        let custom = !draft.recurrence.isEmpty && !presets.contains { $0 == current }
        rows.append(("Personalizada…", custom))
        let menu = PlannerRepeatMenu(rows) { [weak self] index in
            guard let self else { return }
            if index == 0 { self.draft.recurrence = []; self.closeMenus() }
            else if index <= presets.count { self.draft.recurrence = presets[index - 1].rules; self.closeMenus() }
            else { self.showCustomRepeat() }
            self.relayout()
        }
        self.repeatMenu?.removeFromSuperview(); self.repeatMenu = menu; addSubview(menu); repeats.focused = true; needsLayout = true
    }
    /// «Repetición personalizada», under the menu.
    public func showCustomRepeat() {
        if repeatMenu == nil { showRepeatMenu() }
        let rule = PlannerRepeat(rules: draft.recurrence) ?? PlannerRepeat(.weekly, weekdays: [PlannerRepeat.weekday(draft.start, calendar)])
        let panel = PlannerRepeatPanel(rule, start: draft.start, calendar: calendar)
        panel.onDone = { [weak self] rule in self?.draft.recurrence = rule.rules; self?.closeMenus(); self?.relayout() }
        panel.onCancel = { [weak self] in self?.closeMenus() }
        self.panel?.removeFromSuperview(); self.panel = panel; addSubview(panel); needsLayout = true
    }
    func closeMenus() {
        repeatMenu?.removeFromSuperview(); panel?.removeFromSuperview(); repeatMenu = nil; panel = nil; repeats.focused = false
    }

    // MARK: Layout

    /// Row tops in the sheet, from the mockup: rows 40 apart, the colour row with its caption, guests and task as they exist.
    struct Rows { var when: CGFloat = 74.5, whenEnd: CGFloat = 0, repeats: CGFloat = 114.5, calendar: CGFloat = 154.5, color: CGFloat = 194.5, caption: CGFloat = 219
        var meet: CGFloat = 243.5, guests: CGFloat = 283, guestList: CGFloat = 0, task: CGFloat = 0, notes: CGFloat = 0, footer: CGFloat = 0 }
    var rows: Rows {
        var rows = Rows()
        rows.whenEnd = rows.when + 40
        if spansDays && !draft.allDay { for row in [\Rows.repeats, \.calendar, \.color, \.caption, \.meet, \.guests] { rows[keyPath: row] += 40 } }
        rows.guestList = rows.guests + 28 + 6
        let afterGuests = rows.guestList + CGFloat(draft.guests.count) * 30 + (draft.guests.isEmpty ? 0 : 5)
        rows.task = afterGuests + 5
        rows.notes = rows.task + 43 + 11
        rows.footer = rows.notes + 59 + 17
        return rows
    }
    func relayout() {
        let rows = self.rows
        repeats.title = repeatTitle(); repeats.needsDisplay = true
        let choice = draft.calendar
        calendarButton.title = choice?.title ?? "Calendario"; calendarButton.dot = choice?.color
        for (index, button) in swatches.enumerated() {
            let id = index == 0 ? "" : Theme.googleColors[index - 1].id
            button.style = .swatch(index == 0 ? nil : Theme.googleColors[index - 1].color, draft.colorID == id)
            button.dot = choice?.color
        }
        allDay.style = .check(draft.allDay)
        deepWork.style = .check(draft.deep)
        deepWork.toolTip = draft.deep ? "Bloque de foco: cuenta las distracciones" : "Bloque normal: sin foco ni distracciones"
        for field in [start, end] { field.isHidden = draft.allDay }
        endDate.isHidden = draft.allDay || !spansDays
        if !draft.meetURL.isEmpty { meet.title = "Quitar Google Meet" }
        else { meet.title = draft.addMeet ? "Google Meet · se crea al guardar" : "Añadir Google Meet" }
        guestRemovers.forEach { $0.removeFromSuperview() }
        guestRemovers = draft.guests.enumerated().map { index, guest in
            let button = BlockButton("", style: .icon(.x), label: "Quitar a \(guest.email)") { [weak self] in self?.draft.guests.remove(at: index); self?.relayout() }
            sheet.addSubview(button); return button
        }
        changeTask.isHidden = false; removeTask.isHidden = draft.task == nil
        changeTask.title = draft.task == nil ? "Enlazar una tarea" : "Cambiar"
        sheet.frame.size.height = rows.footer + 53
        needsLayout = true; sheet.needsLayout = true; sheet.needsDisplay = true
    }
    public override func layout() {
        super.layout()
        let rows = self.rows
        sheet.frame = NSRect(x: sheetX, y: 0, width: Self.sheetWidth, height: rows.footer + 53)
        let x = Self.fieldX, right = Self.sheetWidth - 22
        title.frame = NSRect(x: 22, y: 22, width: Self.sheetWidth - 44, height: 28)
        let dateWidth = max(123, PlannerText.width(date.text, NSFont.systemFont(ofSize: 13)) + 22)
        date.frame = NSRect(x: x, y: rows.when, width: dateWidth, height: 28)
        start.frame = NSRect(x: date.frame.maxX + 12.5, y: rows.when, width: 56, height: 28)
        end.frame = NSRect(x: start.frame.maxX + 31.5, y: rows.when, width: 56, height: 28)
        if spansDays {
            endDate.frame = NSRect(x: x, y: rows.whenEnd, width: max(123, PlannerText.width(endDate.text, NSFont.systemFont(ofSize: 13)) + 22), height: 28)
            end.frame = NSRect(x: endDate.frame.maxX + 12.5, y: rows.whenEnd, width: 56, height: 28)
        }
        allDay.frame = NSRect(x: right - allDay.fittingWidth, y: rows.when, width: allDay.fittingWidth, height: 28)
        deepWork.frame = NSRect(x: right - deepWork.fittingWidth, y: rows.repeats, width: deepWork.fittingWidth, height: 28)
        repeats.frame = NSRect(x: x, y: rows.repeats, width: min(deepWork.frame.minX - 12 - x, repeats.fittingWidth + 4), height: 28)
        calendarButton.frame = NSRect(x: x, y: rows.calendar, width: calendarButton.fittingWidth + 8, height: 28)
        for (index, button) in swatches.enumerated() {
            let center = index == 0 ? x + 9.5 : x + 48.4 + CGFloat(index - 1) * 27.4
            button.frame = NSRect(x: center - 13, y: rows.color - 3, width: 26, height: 26)
        }
        meet.frame = NSRect(x: x, y: rows.meet, width: meet.fittingWidth, height: 28)
        guestInput.frame = NSRect(x: x, y: rows.guests, width: right - x, height: 28)
        for (index, button) in guestRemovers.enumerated() {
            button.frame = NSRect(x: right - 22, y: rows.guestList + CGFloat(index) * 30, width: 22, height: 22)
        }
        removeTask.frame = NSRect(x: right - 11 - removeTask.fittingWidth, y: rows.task + 13, width: removeTask.fittingWidth, height: 17)
        changeTask.frame = NSRect(x: (draft.task == nil ? x + 12 : removeTask.frame.minX - 14 - changeTask.fittingWidth), y: rows.task + 13,
                                  width: changeTask.fittingWidth, height: 17)
        notesScroll.frame = NSRect(x: x + 1, y: rows.notes + 1, width: right - x - 2, height: 57)
        notes.frame.size.width = notesScroll.contentSize.width
        save.frame = NSRect(x: right - 111, y: rows.footer + 12.5, width: 111, height: 29)
        cancel.frame = NSRect(x: save.frame.minX - 9 - 82, y: rows.footer + 12.5, width: 82, height: 29)
        let side = sheet.frame.maxX + 23
        repeatMenu?.frame = NSRect(x: side, y: 77, width: 340, height: repeatMenu?.height ?? 0)
        panel?.frame = NSRect(x: side, y: (repeatMenu?.frame.maxY ?? 77) + 16, width: 340, height: 302)
    }
    public override func draw(_ dirtyRect: NSRect) { Theme.scrim.setFill(); bounds.fill() }
}

/// The sheet's own drawing: labels, the title rule, duration, colour caption, guest rows, task box, notes box, footer.
final class BlockSheet: NSView {
    weak var editor: PlannerBlockEditor?
    override var isFlipped: Bool { true }
    static let label = NSFont.systemFont(ofSize: 12), body = NSFont.systemFont(ofSize: 13)
    override func draw(_ dirtyRect: NSRect) {
        guard let editor else { return }
        let draft = editor.draft, rows = editor.rows, calendar = editor.calendar
        let path = NSBezierPath(continuousRect: NSRect(x: 0, y: -16, width: bounds.width, height: bounds.height + 16), radius: 18)
        Theme.drawPopover(path, fill: Theme.surface)
        // The title reads as text, Apple-style: a hairline under it instead of an accent rule.
        Theme.line.setFill()
        NSRect(x: 22, y: 54, width: bounds.width - 44, height: 1).fill()
        func label(_ text: String, _ top: CGFloat, center: Bool = true) {
            BlockText.draw(text, at: NSPoint(x: PlannerBlockEditor.labelX, y: center ? top + 6 : top), font: Self.label, color: Theme.text2)
        }
        let x = PlannerBlockEditor.fieldX
        label("Cuándo", rows.when); label("Repetición", rows.repeats); label("Calendario", rows.calendar)
        label("Color", rows.color + 3); label("Videollamada", rows.meet); label("Invitados", rows.guests)
        label("Tarea enlazada", rows.task + 13.5); label("Descripción", rows.notes + 7, center: false)
        if !draft.allDay {
            BlockText.draw("–", at: NSPoint(x: editor.start.frame.maxX + 12, y: rows.when + 6), font: Self.body, color: Theme.text2)
            let minutes = Int(draft.end.timeIntervalSince(draft.start) / 60)
            if minutes > 0 { BlockText.draw(PlannerText.duration(minutes), at: NSPoint(x: editor.end.frame.maxX + 13, y: editor.end.frame.minY + 6), font: Self.label, color: Theme.text2) }
        }
        if let choice = draft.calendar {
            // «Google · cuenta» repeats the calendar's own name when the calendar is the account: then only «Google».
            let source = choice.source.contains(choice.title) ? (choice.source.components(separatedBy: " · ").first ?? choice.source) : choice.source
            BlockText.draw(source, at: NSPoint(x: editor.calendarButton.frame.maxX + 12, y: rows.calendar + 6), font: Self.body, color: Theme.text2)
        }
        Theme.line.setFill(); NSRect(x: x + 28, y: rows.color + 1, width: 1, height: 18).fill()
        let name = Theme.googleColors.first { $0.id == draft.colorID }?.name
        let caption = name.map { $0 + " · el borde del bloque toma este color en Deep Work y en Google" } ?? "Color del calendario · el borde del bloque lo toma de su calendario"
        BlockText.draw(caption, at: NSPoint(x: x, y: rows.caption), font: NSFont.systemFont(ofSize: 11), color: Theme.text2)
        if !draft.meetURL.isEmpty {
            BlockText.draw(draft.meetURL.replacingOccurrences(of: "https://", with: ""), at: NSPoint(x: editor.meet.frame.maxX + 12, y: rows.meet + 6), font: Self.label, color: Theme.text2)
        }
        for (index, guest) in draft.guests.enumerated() {
            let top = rows.guestList + CGFloat(index) * 30, name = guest.name.isEmpty ? guest.email : guest.name
            BlockText.avatar(BlockText.initials(name), center: NSPoint(x: x + 11, y: top + 11), color: PlannerPalette.avatar(guest.email))
            BlockText.draw(name, at: NSPoint(x: x + 30, y: top + 3), font: Self.body, color: Theme.text)
            if !guest.note.isEmpty {
                let note = PlannerText.ellipsized("  · " + guest.note, width: bounds.width - 22 - 30 - x - 30 - PlannerText.width(name, Self.body), font: Self.label)
                BlockText.draw(note, at: NSPoint(x: x + 30 + PlannerText.width(name, Self.body), y: top + 4.5), font: Self.label, color: Theme.text2)
            }
        }
        let right = bounds.width - 22
        let box = NSRect(x: x, y: rows.task, width: right - x, height: 43)
        let boxPath = NSBezierPath(continuousRect: box.insetBy(dx: 0.5, dy: 0.5), radius: 10)
        if let task = draft.task {
            Theme.cardBorder(Theme.surface).setStroke(); boxPath.stroke()
            if let logo = task.logo {
                let rect = NSRect(x: box.minX + 10, y: box.midY - 10, width: 20, height: 20)
                NSGraphicsContext.saveGraphicsState(); NSBezierPath(continuousRect: rect, radius: 5).addClip()
                logo.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                NSGraphicsContext.restoreGraphicsState()
            }
            let width = editor.changeTask.frame.minX - 12 - (box.minX + 41)
            BlockText.draw(PlannerText.ellipsized(task.title, width: width, font: NSFont.systemFont(ofSize: 13, weight: .medium)), at: NSPoint(x: box.minX + 41, y: box.minY + 5),
                           font: NSFont.systemFont(ofSize: 13, weight: .medium), color: Theme.text)
            BlockText.draw(PlannerText.ellipsized(task.subtitle, width: width, font: NSFont.systemFont(ofSize: 11)), at: NSPoint(x: box.minX + 41, y: box.minY + 23),
                           font: NSFont.systemFont(ofSize: 11), color: Theme.text2)
        } else {
            boxPath.setLineDash([4, 3], count: 2, phase: 0); Theme.line.setStroke(); boxPath.stroke()
        }
        let notesBox = NSBezierPath(continuousRect: NSRect(x: x + 0.5, y: rows.notes + 0.5, width: right - x - 1, height: 58), radius: 10)
        Theme.control.setFill(); notesBox.fill(); Theme.cardBorder(Theme.control).setStroke(); notesBox.stroke()
        Theme.line.setFill(); NSRect(x: 0, y: rows.footer, width: bounds.width, height: 1).fill()
        // The footer keeps the sheet's rounded bottom corners.
        NSGraphicsContext.saveGraphicsState(); path.addClip()
        Theme.sunken.withAlphaComponent(0.5).setFill(); NSRect(x: 0, y: rows.footer + 1, width: bounds.width, height: bounds.height - rows.footer - 1).fill()
        NSGraphicsContext.restoreGraphicsState()
        let source = draft.calendar.map { $0.source.contains($0.title) ? "Se guarda en \($0.source)" : "Se guarda en \($0.source) · \($0.title)" } ?? ""
        BlockText.draw(PlannerText.ellipsized(source, width: editor.cancel.frame.minX - 12 - 22, font: Self.label), at: NSPoint(x: 22, y: rows.footer + 19), font: Self.label, color: Theme.text2)
        _ = calendar
    }
}

/// The Repetición menu (BloqueEditor): «No se repite», the five presets for the block's day, «Personalizada…».
final class PlannerRepeatMenu: NSView, PointerCursor {
    let rows: [(title: String, on: Bool)]
    let pick: (Int) -> Void
    var hovered: Int?
    override var isFlipped: Bool { true }
    var height: CGFloat { 5 + CGFloat(rows.count - 1) * 24 + 10 + 24 + 5 }
    init(_ rows: [(String, Bool)], pick: @escaping (Int) -> Void) {
        self.rows = rows.map { (title: $0.0, on: $0.1) }; self.pick = pick
        super.init(frame: .zero)
        setAccessibilityElement(true); setAccessibilityRole(.menu); setAccessibilityLabel("Repetición")
    }
    required init?(coder: NSCoder) { fatalError() }
    func rowRect(_ index: Int) -> NSRect {
        let top = index == rows.count - 1 ? 5 + CGFloat(index) * 24 + 10 : 5 + CGFloat(index) * 24
        return NSRect(x: 5, y: top, width: bounds.width - 10, height: 24)
    }
    func index(at point: NSPoint) -> Int? { rows.indices.first { rowRect($0).contains(point) } }
    override func updateTrackingAreas() {
        super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        hovered = index(at: point); needsDisplay = true; (pointerCursor(at: point) ?? .arrow).set()
    }
    override func mouseExited(with event: NSEvent) { hovered = nil; needsDisplay = true; Pointer.update(event) }
    func pointerCursor(at point: NSPoint) -> NSCursor? { index(at: point) == nil ? nil : .pointingHand }
    override func mouseDown(with event: NSEvent) { if let index = index(at: convert(event.locationInWindow, from: nil)) { pick(index) } }
    override func draw(_ dirtyRect: NSRect) {
        Theme.drawPopover(NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: 10))
        Theme.line.setFill(); NSRect(x: 5, y: rowRect(rows.count - 1).minY - 5.5, width: bounds.width - 10, height: 1).fill()
        let font = NSFont.systemFont(ofSize: 13)
        for (index, row) in rows.enumerated() {
            let rect = rowRect(index), lit = row.on || hovered == index
            if lit { (row.on ? Theme.menuHighlight : Theme.hover).setFill(); NSBezierPath(continuousRect: rect, radius: 5).fill() }
            let color = row.on ? Theme.white : Theme.text
            if row.on { ThemeIcon.check.draw(in: NSRect(x: rect.minX + 8, y: rect.midY - 6, width: 12, height: 12), color: color) }
            PlannerText.draw(row.title, x: rect.minX + 28, top: rect.minY + 4, height: 16, font: font, color: color)
        }
    }
}

/// «Repetición personalizada»: every N days/weeks/months/years, the week days, and the end (never, a date, N times),
/// with the last occurrence worded under it.
final class PlannerRepeatPanel: NSView {
    var rule: PlannerRepeat
    let start: Date, calendar: Calendar
    var onDone: (PlannerRepeat) -> Void = { _ in }, onCancel: () -> Void = {}
    lazy var interval = BlockInput("\(rule.interval)", centered: true, label: "Cada cuántos")
    lazy var unit = BlockButton("", style: .field, label: "Unidad") { [weak self] in self?.chooseUnit() }
    var days: [BlockButton] = []
    lazy var never = BlockButton("Nunca", style: .radio(false)) { [weak self] in self?.rule.end = .never; self?.refresh() }
    lazy var onDate = BlockButton("El", style: .radio(false)) { [weak self] in self?.endOnDate() }
    lazy var afterCount = BlockButton("Después de", style: .radio(false)) { [weak self] in self?.endAfterCount() }
    lazy var until = BlockInput("", centered: true, label: "Fecha final")
    lazy var count = BlockInput("", centered: true, label: "Número de veces")
    lazy var cancel = BlockButton("Cancelar", style: .bordered) { [weak self] in self?.onCancel() }
    lazy var done = BlockButton("Hecho", style: .primary) { [weak self] in self?.finish() }
    override var isFlipped: Bool { true }

    init(_ rule: PlannerRepeat, start: Date, calendar: Calendar) {
        self.rule = rule; self.start = start; self.calendar = calendar
        super.init(frame: .zero)
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Repetición personalizada")
        unit.chevron = true
        for (index, letter) in PlannerRepeat.letters.enumerated() {
            let button = BlockButton(letter, style: .day(false), label: PlannerRepeat.names[index]) { [weak self] in self?.toggleDay(index + 1) }
            days.append(button); addSubview(button)
        }
        for view in [interval, unit, never, onDate, afterCount, until, count, cancel, done] as [NSView] { addSubview(view) }
        interval.onChange = { [weak self] text in if let value = Int(text), value > 0 { self?.rule.interval = min(value, 99); self?.refresh() } }
        until.onChange = { [weak self] text in
            guard let self, let date = PlannerBlockEditor.parseDate(text, self.calendar, near: self.start) else { return }
            self.rule.end = .until(self.calendar.date(bySettingHour: 23, minute: 59, second: 59, of: date)!); self.refresh(fields: false)
        }
        count.onChange = { [weak self] text in if let value = Int(text), value > 0 { self?.rule.end = .count(min(value, 999)); self?.refresh(fields: false) } }
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }
    func unitName(_ frequency: PlannerRepeat.Frequency) -> String {
        let plural = rule.interval > 1
        switch frequency { case .daily: return plural ? "días" : "día"; case .weekly: return plural ? "semanas" : "semana"
        case .monthly: return plural ? "meses" : "mes"; case .yearly: return plural ? "años" : "año" }
    }
    func chooseUnit() {
        let menu = NSMenu()
        for frequency in PlannerRepeat.Frequency.allCases {
            let item = PlannerMenuItem(unitName(frequency), key: "", modifiers: []) { [weak self] in
                guard let self else { return }
                self.rule.frequency = frequency
                if frequency == .weekly, self.rule.weekdays.isEmpty { self.rule.weekdays = [PlannerRepeat.weekday(self.start, self.calendar)] }
                if frequency != .weekly { self.rule.weekdays = [] }
                if frequency != .monthly { self.rule.nth = nil }
                self.refresh()
            }
            item.state = frequency == rule.frequency ? .on : .off; menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: unit.bounds.height + 4), in: unit)
    }
    func toggleDay(_ day: Int) {
        if rule.weekdays.contains(day) { if rule.weekdays.count > 1 { rule.weekdays.removeAll { $0 == day } } } else { rule.weekdays.append(day) }
        rule.weekdays.sort(); refresh()
    }
    func endOnDate() {
        let last = rule.occurrences(from: start, calendar, limit: 10).last ?? start
        rule.end = .until(calendar.date(bySettingHour: 23, minute: 59, second: 59, of: calendar.date(byAdding: .month, value: 2, to: last) ?? last)!); refresh()
    }
    func endAfterCount() { rule.end = .count(10); refresh() }
    func finish() { onDone(rule) }
    func refresh(fields: Bool = true) {
        unit.title = unitName(rule.frequency)
        for (index, button) in days.enumerated() { button.style = .day(rule.weekdays.contains(index + 1)); button.isHidden = rule.frequency != .weekly }
        switch rule.end { case .never: never.style = .radio(true); onDate.style = .radio(false); afterCount.style = .radio(false)
        case .until: never.style = .radio(false); onDate.style = .radio(true); afterCount.style = .radio(false)
        case .count: never.style = .radio(false); onDate.style = .radio(false); afterCount.style = .radio(true) }
        if fields {
            if case let .until(date) = rule.end { until.text = PlannerBlockEditor.dateText(date, calendar).components(separatedBy: ", ").last ?? "" }
            else { until.text = PlannerBlockEditor.dateText(calendar.date(byAdding: .month, value: 2, to: start)!, calendar).components(separatedBy: ", ").last ?? "" }
            if case let .count(value) = rule.end { count.text = "\(value)" } else { count.text = "10" }
        }
        needsLayout = true; needsDisplay = true
    }
    /// «Último: sábado, 24 de enero», or nothing when it never ends.
    var lastText: String? {
        if case .never = rule.end { return nil }
        guard let last = rule.occurrences(from: start, calendar).last else { return nil }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "es_ES"); formatter.calendar = calendar; formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEEE, d 'de' MMMM"
        return "Último: " + formatter.string(from: last)
    }
    override func layout() {
        super.layout()
        interval.frame = NSRect(x: 86, y: 47, width: 47.5, height: 28)
        unit.frame = NSRect(x: 142.5, y: 47, width: max(85, unit.fittingWidth + 6), height: 28)
        for (index, button) in days.enumerated() { button.frame = NSRect(x: 86.4 + CGFloat(index) * 33.8, y: 89, width: 26, height: 26) }
        never.frame = NSRect(x: 85.5, y: 131, width: never.fittingWidth, height: 20)
        onDate.frame = NSRect(x: 85.5, y: 156, width: onDate.fittingWidth, height: 20)
        until.frame = NSRect(x: 126.5, y: 152, width: 93.5, height: 28)
        afterCount.frame = NSRect(x: 85.5, y: 192, width: afterCount.fittingWidth, height: 20)
        count.frame = NSRect(x: 187, y: 188, width: 39, height: 28)
        done.frame = NSRect(x: bounds.width - 18 - 72, y: 258, width: 72, height: 29)
        cancel.frame = NSRect(x: done.frame.minX - 10 - 80.5, y: 258, width: 80.5, height: 29)
    }
    override func draw(_ dirtyRect: NSRect) {
        Theme.drawPopover(NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: 12))
        let label = NSFont.systemFont(ofSize: 12)
        BlockText.draw("Repetición personalizada", at: NSPoint(x: 18, y: 15), font: NSFont.systemFont(ofSize: 15, weight: .semibold), color: Theme.text)
        BlockText.draw("Cada", at: NSPoint(x: 18, y: 53), font: label, color: Theme.text2)
        if rule.frequency == .weekly { BlockText.draw("Los días", at: NSPoint(x: 18, y: 95), font: label, color: Theme.text2) }
        BlockText.draw("Termina", at: NSPoint(x: 18, y: 134), font: label, color: Theme.text2)
        BlockText.draw("veces", at: NSPoint(x: 235, y: 194), font: NSFont.systemFont(ofSize: 13), color: Theme.text)
        if let lastText { BlockText.draw(lastText, at: NSPoint(x: 18, y: 229), font: label, color: Theme.text2) }
    }
}
