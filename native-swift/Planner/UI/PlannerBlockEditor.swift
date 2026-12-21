import AppKit

/// A one-line field of the block editor (Editores relajados): a quiet fill without border, the focus ring when typing in
/// it, a red line when its value is wrong.
final class BlockInput: NSView, NSTextFieldDelegate {
    let field = NSTextField()
    var invalid = false { didSet { needsDisplay = true } }
    var onChange: (String) -> Void = { _ in }
    var onEnter: (() -> Void)?
    override var isFlipped: Bool { true }
    init(_ text: String, placeholder: String = "", centered: Bool = false, label: String) {
        super.init(frame: .zero)
        field.stringValue = text
        field.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: EditorTokens.faint])
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.font = NSFont.systemFont(ofSize: 13); field.textColor = EditorTokens.ink
        field.alignment = centered ? .center : .natural; field.cell?.isScrollable = true; field.cell?.wraps = false
        field.delegate = self; field.setAccessibilityLabel(label)
        addSubview(field)
    }
    required init?(coder: NSCoder) { fatalError() }
    var text: String { get { field.stringValue } set { field.stringValue = newValue } }
    override func layout() { super.layout(); field.frame = NSRect(x: 10, y: (bounds.height - 17) / 2, width: bounds.width - 20, height: 17) }
    var typing: Bool { field.currentEditor() != nil && window?.firstResponder === field.currentEditor() }
    override func draw(_ dirtyRect: NSRect) {
        EditorTokens.drawField(bounds.insetBy(dx: 1, dy: 1), focused: typing, radius: 10)
        if invalid {
            let line = NSBezierPath(continuousRect: bounds.insetBy(dx: 1, dy: 1), radius: 10); line.lineWidth = 1.5
            Theme.error.setStroke(); line.stroke()
        }
    }
    func controlTextDidBeginEditing(_ notification: Notification) { needsDisplay = true }
    func controlTextDidEndEditing(_ notification: Notification) { needsDisplay = true }
    func controlTextDidChange(_ notification: Notification) { invalid = false; onChange(field.stringValue) }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)), let onEnter, NSApp.currentEvent?.modifierFlags.contains(.command) != true {
            onEnter(); return true
        }
        return false
    }
}

/// BloqueEditor, variant A of «Editores relajados» (Ángel, 21/12/2026): one card of radius 28 over a scrim. Where it is
/// saved goes first, as pills; the title carries the time in plain words («mañana 17-18»), shown big under it; the
/// frequent fields are chips (Deep work, calendar, colour, aviso, todo el día, tarea enlazada) and the description a
/// quiet field; what is rarely used (ubicación, repetición, invitados, Google Meet) waits behind «+ Más». A destination
/// that cannot keep a filled field says so before saving. It edits a `PlannerBlockDraft` and hands it back on
/// «Guardar» (⌘↵); «Cancelar» and esc leave nothing written.
public final class PlannerBlockEditor: NSView, NSTextFieldDelegate, NSTextViewDelegate {
    public private(set) var draft: PlannerBlockDraft
    public var onSave: (PlannerBlockDraft) -> Void = { _ in }
    public var onCancel: () -> Void = {}
    /// Tasks offered by «Tarea enlazada» (today's open tasks), already worded.
    public var taskChoices: [PlannerBlockDetail.Task] = []
    /// Recent guests from cached Google Calendar events, used to autocomplete partial names/emails in `guestInput`.
    public var recentGuests: [PlannerBlockDraft.Guest] = []
    /// Where a new block can be saved, as `PlannerBlockDraft.destination` values (`google`, `todoist`, `notion`).
    /// An existing block shows only where it is.
    public var destinations: [String] = ["google"] { didSet { rebuildDestinations() } }
    public var sheetX: CGFloat = 228 { didSet { needsLayout = true } }
    /// «Today» for the words of the title («mañana», «lun»); the composition passes its clock.
    public var today = Date()
    let calendar: Calendar
    static let sheetWidth: CGFloat = 560, pad = EditorTokens.cardPadding
    let sheet = BlockSheet()
    let title = NSTextField()
    let date = BlockInput("", label: "Fecha"), start = BlockInput("", centered: true, label: "Empieza"), end = BlockInput("", centered: true, label: "Termina")
    /// The end's own date, for a timed event that ends on another day.
    let endDate = BlockInput("", label: "Fecha de fin")
    var spansDays = false
    /// The exact fields under the big time: shown by a click on it, for a block over two days or a wrong value.
    var whenOpen = false
    /// «+ Más» opened (or something rare already filled).
    var moreOpen = false
    var destinationPills: [BlockButton] = []
    lazy var whenButton = BlockButton("", style: .link, label: "Cambiar fecha y hora") { [weak self] in self?.toggleWhen() }
    lazy var deepWork = BlockButton("Deep work", style: .chip(true)) { [weak self] in self?.draft.deep.toggle(); self?.relayout() }
    lazy var calendarButton = BlockButton("", style: .chip(false), label: "Calendario") { [weak self] in self?.chooseCalendar() }
    lazy var colorButton = BlockButton("Color", style: .chip(false), label: "Color") { [weak self] in self?.chooseColor() }
    lazy var reminderButton = BlockButton("Aviso", style: .chip(false), label: "Aviso") { [weak self] in self?.chooseReminder() }
    lazy var allDay = BlockButton("Todo el día", style: .chip(false)) { [weak self] in self?.toggleAllDay() }
    lazy var changeTask = BlockButton("Tarea enlazada", style: .chip(false), label: "Tarea enlazada") { [weak self] in self?.chooseTask() }
    lazy var removeTask = BlockButton("Quitar", style: .link, label: "Quitar la tarea enlazada") { [weak self] in self?.draft.task = nil; self?.relayout() }
    lazy var moreButton = BlockButton("", style: .link, label: "Más campos") { [weak self] in self?.toggleMore() }
    let location = BlockInput("", placeholder: "Ubicación", label: "Ubicación")
    lazy var repeats = BlockButton("", style: .chip(false), label: "Repetición") { [weak self] in self?.toggleRepeatMenu() }
    lazy var meet = BlockButton("Google Meet", style: .chip(false)) { [weak self] in self?.toggleMeet() }
    let guestInput = BlockInput("", placeholder: "Invitados: nombre o correo", label: "Añadir invitado")
    var guestRemovers: [BlockButton] = []
    /// The colour menu's rows also exist as swatch buttons (VoiceOver and tests can press them); hidden in the card.
    var swatches: [BlockButton] = []
    let notesScroll = NSScrollView(), notes = NSTextView()
    lazy var cancel = BlockButton("Cancelar", style: .link) { [weak self] in self?.onCancel() }
    lazy var save = BlockButton("Guardar", style: .accent) { [weak self] in self?.commit() }
    var repeatMenu: PlannerRepeatMenu?
    var panel: PlannerRepeatPanel?
    /// The title as typed in this session: its trailing time words are read («mañana 17-18») and left out on saving.
    var typedTitle: PlannerWhen.Parsed?
    public override var isFlipped: Bool { true }

    public init(_ draft: PlannerBlockDraft, calendar: Calendar) {
        self.draft = draft; self.calendar = calendar
        super.init(frame: NSRect(x: 0, y: 0, width: 1200, height: 800))
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Editar bloque")
        addSubview(sheet)
        title.stringValue = draft.title; title.placeholderString = "Título · «mañana 17-18»"
        title.isBordered = false; title.drawsBackground = false; title.focusRingType = .none
        title.font = NSFont.systemFont(ofSize: 19, weight: .semibold); title.textColor = EditorTokens.ink
        title.cell?.isScrollable = true; title.cell?.wraps = false; title.setAccessibilityLabel("Título")
        title.delegate = self
        for view in [title, whenButton, date, start, end, endDate, deepWork, calendarButton, colorButton, reminderButton, allDay, changeTask, removeTask,
                     notesScroll, moreButton, location, repeats, meet, guestInput, cancel, save] as [NSView] {
            sheet.addSubview(view)
        }
        date.text = Self.dateText(draft.start, calendar)
        start.text = PlannerText.clock(draft.start, calendar); end.text = PlannerText.clock(draft.end, calendar)
        spansDays = !draft.allDay && calendar.startOfDay(for: draft.end.addingTimeInterval(-1)) != calendar.startOfDay(for: draft.start)
        endDate.text = Self.dateText(draft.end, calendar)
        location.text = draft.location
        for field in [date, start, end, endDate] { field.onChange = { [weak self] _ in self?.readWhen(); self?.sheet.needsDisplay = true } }
        for input in [date, start, end, endDate, location] { input.onEnter = { [weak self] in self?.commit() } }
        location.onChange = { [weak self] text in self?.draft.location = text; self?.refreshLoss() }
        title.target = self; title.action = #selector(confirmTitle)
        guestInput.onEnter = { [weak self] in self?.addGuest() }
        calendarButton.chevron = true; colorButton.chevron = true; reminderButton.chevron = true; changeTask.chevron = true; repeats.chevron = true
        meet.leading = (.video, Theme.meet); save.trailing = "⌘↵"
        let swatchColors: [(String, NSColor?)] = [("", nil)] + Theme.googleColors.map { ($0.id, $0.color) }
        for (id, color) in swatchColors {
            let name = Theme.googleColors.first { $0.id == id }?.name ?? "Color del calendario"
            let button = BlockButton("", style: .swatch(color, false), label: name) { [weak self] in self?.draft.colorID = id; self?.relayout() }
            button.toolTip = name; button.isHidden = true; swatches.append(button); sheet.addSubview(button)
        }
        notesScroll.drawsBackground = false; notesScroll.hasVerticalScroller = false; notesScroll.borderType = .noBorder
        notes.string = draft.notes; notes.font = NSFont.systemFont(ofSize: 13); notes.textColor = EditorTokens.ink; notes.drawsBackground = false
        notes.isRichText = false; notes.textContainerInset = NSSize(width: 8, height: 9); notes.setAccessibilityLabel("Descripción")
        notes.isVerticallyResizable = true; notes.autoresizingMask = [.width]; notes.delegate = self
        notesScroll.documentView = notes
        // Something rare already filled opens «Más», so nothing the block has is hidden.
        moreOpen = !draft.location.isEmpty || !draft.recurrence.isEmpty || !draft.guests.isEmpty || draft.addMeet || !draft.meetURL.isEmpty
        sheet.editor = self
        rebuildDestinations()
        relayout()
    }
    required init?(coder: NSCoder) { fatalError() }

    /// The title takes the keys with the caret after its text; the card opens like the focused card of the widget panel.
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        layoutSubtreeIfNeeded()
        Motion.openEditor(sheet)
        guard window?.makeFirstResponder(title) == true else { return }
        title.currentEditor()?.selectedRange = NSRange(location: (title.stringValue as NSString).length, length: 0)
    }
    public override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) ?? self }
    public override func mouseDown(with event: NSEvent) {
        // A click on the scrim closes the open menu first, then the editor.
        if repeatMenu != nil || panel != nil { closeMenus() } else { onCancel() }
    }

    // MARK: Destination

    var isNew: Bool { draft.id.isEmpty }
    static func destination(_ id: String) -> EditorDestination { EditorDestination(rawValue: id == "google" ? "google" : id) ?? .google }
    var shownDestinations: [String] { isNew ? (destinations.isEmpty ? ["google"] : destinations) : ["google"] }
    func rebuildDestinations() {
        destinationPills.forEach { $0.removeFromSuperview() }
        if !shownDestinations.contains(draft.destination) { draft.destination = shownDestinations[0] }
        destinationPills = shownDestinations.map { id in
            let target = Self.destination(id)
            let pill = BlockButton(target.name, style: .destination(target.color, id == draft.destination), label: "Guardar en \(target.name)") { [weak self] in
                self?.chooseDestination(id)
            }
            pill.setAccessibilityRole(.radioButton); pill.isEnabled = isNew
            sheet.addSubview(pill); return pill
        }
        relayout()
    }
    func chooseDestination(_ id: String) {
        guard id != draft.destination, isNew else { return }
        draft.destination = id
        for (pill, shown) in zip(destinationPills, shownDestinations) { pill.style = .destination(Self.destination(shown).color, shown == id) }
        relayout()
        // The card's content changes: it settles again with a soft blur.
        Motion.showEditorField(sheet)
    }
    /// The fields this block fills, for the loss notice.
    var filledFields: Set<EditorDestination.Field> {
        var fields: Set<EditorDestination.Field> = [.title, .start, .end]
        if draft.allDay { fields.insert(.allDay) }
        if !draft.colorID.isEmpty { fields.insert(.color) }
        if draft.reminderMinutes != nil { fields.insert(.reminder) }
        if draft.task != nil { fields.insert(.task) }
        if !notes.string.isEmpty { fields.insert(.notes) }
        if !draft.location.isEmpty { fields.insert(.location) }
        if !draft.recurrence.isEmpty { fields.insert(.repetition) }
        if !draft.guests.isEmpty { fields.insert(.guests) }
        if draft.addMeet || !draft.meetURL.isEmpty { fields.insert(.meet) }
        return fields
    }
    /// «Notion no guarda ubicación y Google Meet. Se perderá al guardar aquí.» plus the lossy notes; nil: nothing lost.
    var lossText: String? {
        let target = Self.destination(draft.destination), filled = filledFields
        var parts: [String] = []
        if let lost = target.lossNotice(filled) { parts.append(lost) }
        let notes = EditorDestination.Field.allCases.compactMap { field -> String? in
            guard filled.contains(field), case let .lossy(note) = target.support(field) else { return nil }
            return note
        }
        if Set(notes).count > 0 { parts.append(Array(Set(notes)).sorted().joined(separator: " · ") + ".") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
    func refreshLoss() { relayout() }

    // MARK: Dates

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
    /// Reads the date and times into the draft; false (the field marked and shown) when one does not parse or end ≤ start.
    @discardableResult func readWhen() -> Bool {
        func wrong(_ input: BlockInput) -> Bool { input.invalid = true; if !whenOpen { whenOpen = true; relayout() }; return false }
        guard let day = Self.parseDate(date.text, calendar, near: draft.start) else { return wrong(date) }
        if draft.allDay {
            let length = max(1, calendar.dateComponents([.day], from: calendar.startOfDay(for: draft.start), to: calendar.startOfDay(for: draft.end)).day ?? 1)
            draft.start = day; draft.end = calendar.date(byAdding: .day, value: length, to: day)!; return true
        }
        guard let from = Self.parseClock(start.text) else { return wrong(start) }
        guard let to = Self.parseClock(end.text) else { return wrong(end) }
        let begin = calendar.date(bySettingHour: from.0, minute: from.1, second: 0, of: day)!
        if spansDays {
            guard let last = Self.parseDate(endDate.text, calendar, near: draft.end) else { return wrong(endDate) }
            let finish = to.0 == 24 ? calendar.date(byAdding: .day, value: 1, to: last)! : calendar.date(bySettingHour: to.0, minute: to.1, second: 0, of: last)!
            guard finish > begin else { return wrong(end) }
            draft.start = begin; draft.end = finish; return true
        }
        var finish = to.0 == 24 ? calendar.date(byAdding: .day, value: 1, to: day)! : calendar.date(bySettingHour: to.0, minute: to.1, second: 0, of: day)!
        if finish <= begin { finish = calendar.date(byAdding: .day, value: 1, to: finish)! }
        draft.start = begin; draft.end = finish
        return true
    }
    /// The words at the end of the title move the block as they are typed («mañana 17-18»): the exact fields follow.
    public func controlTextDidChange(_ notification: Notification) {
        guard (notification.object as? NSTextField) === title else { return }
        typedTitle = PlannerWhen.parse(title.stringValue, today: today, calendar: calendar)
        guard let parsed = typedTitle else { return }
        let length = draft.end.timeIntervalSince(draft.start)
        let day = parsed.day ?? calendar.startOfDay(for: draft.start)
        if let startMinutes = parsed.start {
            if draft.allDay { draft.allDay = false }
            draft.start = day.addingTimeInterval(TimeInterval(startMinutes * 60))
            draft.end = parsed.end.map { day.addingTimeInterval(TimeInterval($0 * 60)) } ?? draft.start.addingTimeInterval(draft.allDay ? 3600 : max(900, length))
        } else {
            let offset = draft.start.timeIntervalSince(calendar.startOfDay(for: draft.start))
            draft.start = day.addingTimeInterval(offset); draft.end = draft.start.addingTimeInterval(length)
        }
        spansDays = !draft.allDay && calendar.startOfDay(for: draft.end.addingTimeInterval(-1)) != calendar.startOfDay(for: draft.start)
        date.text = Self.dateText(draft.start, calendar); endDate.text = Self.dateText(draft.end, calendar)
        start.text = PlannerText.clock(draft.start, calendar); end.text = PlannerText.clock(draft.end, calendar)
        for input in [date, start, end, endDate] { input.invalid = false }
        relayout()
    }
    func toggleWhen() { whenOpen.toggle(); relayout(); if whenOpen { window?.makeFirstResponder(draft.allDay ? date.field : start.field) } }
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
    func toggleMore() {
        moreOpen.toggle(); relayout()
        if moreOpen { for (index, view) in [location, repeats, meet, guestInput].enumerated() { Motion.showEditorField(view, delay: Double(index) * 0.03) } }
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

    // MARK: Chip menus

    func popUp(_ menu: NSMenu, under button: NSView) { menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button) }
    func chooseCalendar() {
        let menu = NSMenu()
        for choice in draft.calendars {
            let item = PlannerMenuItem(choice.title, key: "", modifiers: []) { [weak self] in self?.draft.calendarID = choice.id; self?.relayout() }
            item.image = PlannerMenuItem.swatch(choice.color, dashed: false); item.state = choice.id == draft.calendarID ? .on : .off
            menu.addItem(item)
        }
        popUp(menu, under: calendarButton)
    }
    func chooseColor() { popUp(colorMenu(), under: colorButton) }
    /// «Color del calendario» and the 11 Google colours.
    func colorMenu() -> NSMenu {
        let menu = NSMenu()
        let own = PlannerMenuItem("Color del calendario", key: "", modifiers: []) { [weak self] in self?.draft.colorID = ""; self?.relayout() }
        own.image = PlannerMenuItem.swatch(draft.calendar?.color ?? Theme.accent, dashed: true); own.state = draft.colorID.isEmpty ? .on : .off
        menu.addItem(own)
        for color in Theme.googleColors {
            let item = PlannerMenuItem(color.name, key: "", modifiers: []) { [weak self] in self?.draft.colorID = color.id; self?.relayout() }
            item.image = PlannerMenuItem.swatch(color.color, dashed: false); item.state = draft.colorID == color.id ? .on : .off
            menu.addItem(item)
        }
        return menu
    }
    static let reminderChoices: [(String, Int?)] = [("Sin aviso", nil), ("10 min antes", 10), ("30 min antes", 30), ("1 h antes", 60), ("1 día antes", 1440)]
    func chooseReminder() { popUp(reminderMenu(), under: reminderButton) }
    func reminderMenu() -> NSMenu {
        let menu = NSMenu()
        for (title, minutes) in Self.reminderChoices {
            let item = PlannerMenuItem(title, key: "", modifiers: []) { [weak self] in self?.draft.reminderMinutes = minutes; self?.relayout() }
            item.state = draft.reminderMinutes == minutes ? .on : .off; menu.addItem(item)
        }
        return menu
    }
    static func reminderTitle(_ minutes: Int?) -> String {
        guard let minutes else { return "Aviso" }
        return reminderChoices.first { $0.1 == minutes }?.0 ?? (minutes % 60 == 0 ? "\(minutes / 60) h antes" : "\(minutes) min antes")
    }
    func chooseTask() {
        let menu = NSMenu()
        for task in taskChoices {
            let item = PlannerMenuItem(task.title, key: "", modifiers: []) { [weak self] in self?.draft.task = task; self?.relayout() }
            item.state = task.id == draft.task?.id ? .on : .off; menu.addItem(item)
        }
        if menu.items.isEmpty { menu.addItem(NSMenuItem(title: "No hay tareas abiertas", action: nil, keyEquivalent: "")) }
        if draft.task != nil {
            menu.addItem(.separator())
            menu.addItem(PlannerMenuItem("Quitar la tarea enlazada", key: "", modifiers: []) { [weak self] in self?.draft.task = nil; self?.relayout() })
        }
        popUp(menu, under: changeTask)
    }

    // MARK: Saving

    /// Guardar: the draft with the typed title (without its time words), times and description, or nothing when a field is wrong.
    @objc private func confirmTitle() { commit() }
    func commit() {
        guard readWhen() else { return }
        draft.title = (typedTitle?.title ?? title.stringValue).trimmingCharacters(in: .whitespacesAndNewlines)
        draft.notes = notes.string
        draft.location = location.text.trimmingCharacters(in: .whitespaces)
        if !guestInput.text.isEmpty { addGuest() }
        onSave(draft)
    }
    /// esc closes the open menu, then the editor; ⌘↵ saves; ⌘. opens or closes «Más».
    public func handleKey(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 { if repeatMenu != nil || panel != nil { closeMenus() } else { onCancel() }; return true }
        if event.keyCode == 36 || event.keyCode == 76, event.modifierFlags.contains(.command) { commit(); return true }
        if event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command, event.charactersIgnoringModifiers == "." { toggleMore(); return true }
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
    /// Opens the Repetición menu beside the card (renders call it too); «Más» opens with it.
    public func showRepeatMenu() {
        readWhen()
        if !moreOpen { moreOpen = true; relayout() }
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

    /// Where each part of the card sits (computed top to bottom; the card grows with what is shown).
    struct Rows {
        var pills: CGFloat = 0, title: CGFloat = 0, when: CGFloat = 0, fields: CGFloat = 0, chips: [CGRect] = [], notes: CGFloat = 0
        var more: CGFloat = 0, location: CGFloat = 0, repeats: CGFloat = 0, guests: CGFloat = 0, guestList: CGFloat = 0
        var loss: CGFloat = 0, lossHeight: CGFloat = 0, footer: CGFloat = 0, height: CGFloat = 0
    }
    var chipViews: [BlockButton] { [deepWork, calendarButton, colorButton, reminderButton, allDay, changeTask] }
    static let lossFont = NSFont.systemFont(ofSize: 12.5)
    var rows: Rows {
        let pad = Self.pad, width = Self.sheetWidth - 2 * pad, gap = EditorTokens.gap
        var r = Rows(), y = pad
        r.pills = y; y += 30 + gap
        r.title = y; y += 30 + 4
        r.when = y; y += 44
        if whenOpen || spansDays {
            r.fields = y; y += 30 + (spansDays && !draft.allDay ? 38 : 0) + gap
        }
        y += 4
        var x: CGFloat = 0, lineTop = y
        for chip in chipViews {
            let w = chip.fittingWidth
            if x > 0, x + w > width { x = 0; lineTop += 30 + EditorTokens.chipGap }
            r.chips.append(CGRect(x: pad + x, y: lineTop, width: w, height: 30)); x += w + EditorTokens.chipGap
        }
        y = lineTop + 30 + gap
        r.notes = y; y += 60 + gap
        if moreOpen {
            r.location = y; y += 30 + gap
            r.repeats = y; y += 30 + gap
            r.guests = y; y += 30
            r.guestList = y + 6; y += 6 + CGFloat(draft.guests.count) * 30 + gap
        } else {
            r.more = y; y += 24 + gap
        }
        if let loss = lossText {
            let lines = BlockText.lines(loss, width: width - 34, font: Self.lossFont).count
            r.loss = y; r.lossHeight = CGFloat(max(1, lines)) * 17 + 20; y += r.lossHeight + gap
        }
        r.footer = y + EditorTokens.footerGap - gap
        r.height = r.footer + 30 + pad
        return r
    }
    func relayout() {
        let target = Self.destination(draft.destination)
        save.title = isNew && shownDestinations.count > 1 ? "Guardar en \(target.name)" : "Guardar"
        save.setAccessibilityLabel(isNew ? "Guardar en \(target.name)" : "Guardar")
        repeats.title = repeatTitle(); repeats.needsDisplay = true
        let choice = draft.calendar
        calendarButton.title = choice?.title ?? "Calendario"; calendarButton.dot = choice?.color
        let colorName = Theme.googleColors.first { $0.id == draft.colorID }?.name
        colorButton.title = colorName ?? "Color"; colorButton.dot = Theme.googleColor(draft.colorID) ?? choice?.color
        reminderButton.title = Self.reminderTitle(draft.reminderMinutes)
        for (index, button) in swatches.enumerated() {
            let id = index == 0 ? "" : Theme.googleColors[index - 1].id
            button.style = .swatch(index == 0 ? nil : Theme.googleColors[index - 1].color, draft.colorID == id)
            button.dot = choice?.color
        }
        allDay.style = .chip(draft.allDay)
        deepWork.style = .chip(draft.deep)
        deepWork.toolTip = draft.deep ? "Bloque de foco: cuenta las distracciones" : "Bloque normal: sin foco ni distracciones"
        changeTask.title = draft.task?.title ?? "Tarea enlazada"
        removeTask.isHidden = true
        meet.style = .chip(draft.addMeet || !draft.meetURL.isEmpty)
        if !draft.meetURL.isEmpty { meet.title = "Google Meet · \(draft.meetURL.replacingOccurrences(of: "https://", with: ""))" }
        else { meet.title = draft.addMeet ? "Google Meet · se crea al guardar" : "Añadir Google Meet" }
        // What the destination keeps: a field without equivalent and empty is hidden; one with a value stays and is named.
        let keeps = { (field: EditorDestination.Field) in target.support(field) != .none || self.filledFields.contains(field) }
        calendarButton.isHidden = !keeps(.calendar); colorButton.isHidden = !keeps(.color); reminderButton.isHidden = !keeps(.reminder)
        deepWork.isHidden = !keeps(.deep); changeTask.isHidden = !keeps(.task)
        moreButton.title = "+ Más · ubicación, repetición, invitados, Google Meet   ⌘."
        moreButton.setAccessibilityLabel("Más campos: ubicación, repetición, invitados y Google Meet")
        for field in [date, start, end, endDate] { field.isHidden = !(whenOpen || spansDays) }
        for field in [start, end] where draft.allDay { field.isHidden = true }
        endDate.isHidden = endDate.isHidden || draft.allDay || !spansDays
        for view in [location, repeats, meet, guestInput] as [NSView] { view.isHidden = !moreOpen }
        moreButton.isHidden = moreOpen
        guestRemovers.forEach { $0.removeFromSuperview() }
        guestRemovers = draft.guests.enumerated().map { index, guest in
            let button = BlockButton("", style: .icon(.x), label: "Quitar a \(guest.email)") { [weak self] in self?.draft.guests.remove(at: index); self?.relayout() }
            button.isHidden = !moreOpen; sheet.addSubview(button); return button
        }
        sheet.frame.size.height = rows.height
        linkKeyLoop()
        needsLayout = true; sheet.needsLayout = true; sheet.needsDisplay = true
    }
    /// ⇥ runs through the card only, top to bottom and back to the first control (⇧⇥ the other way): a modal never lets
    /// the focus wander into the column or the grid behind it.
    var keyLoop: [NSView] {
        let fields: [NSView] = (whenOpen || spansDays) ? [date.field] + (draft.allDay ? [] : [start.field]) + (spansDays && !draft.allDay ? [endDate.field] : []) + (draft.allDay ? [] : [end.field]) : []
        let rare: [NSView] = moreOpen ? [location.field, repeats, meet, guestInput.field] + guestRemovers : [moreButton]
        return destinationPills.filter(\.isEnabled) + [title, whenButton] + fields + chipViews.filter { !$0.isHidden } + [notes] + rare + [cancel, save]
    }
    func linkKeyLoop() {
        let loop = keyLoop
        for (index, view) in loop.enumerated() { view.nextKeyView = loop[(index + 1) % loop.count] }
    }
    /// ⇥ in the description moves on (the description is one paragraph or two, not a place for tabs).
    public func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard textView === notes else { return false }
        if selector == #selector(NSResponder.insertTab(_:)) { window?.makeFirstResponder(notes.nextKeyView); return true }
        if selector == #selector(NSResponder.insertBacktab(_:)) { window?.makeFirstResponder(keyLoop.last { $0 !== notes && keyLoop.firstIndex(of: $0)! < keyLoop.firstIndex(of: notes)! }); return true }
        return false
    }
    public func textDidBeginEditing(_ notification: Notification) { sheet.needsDisplay = true }
    public func textDidEndEditing(_ notification: Notification) { sheet.needsDisplay = true }
    public override func layout() {
        super.layout()
        let r = rows, pad = Self.pad, right = Self.sheetWidth - pad
        sheet.frame = NSRect(x: sheetX, y: 12, width: Self.sheetWidth, height: r.height)
        var x = pad
        for pill in destinationPills {
            pill.frame = NSRect(x: x, y: r.pills, width: pill.fittingWidth, height: 30); x += pill.fittingWidth + EditorTokens.chipGap
        }
        title.frame = NSRect(x: pad + 2, y: r.title + 2, width: right - pad - 4, height: 26)
        whenButton.frame = NSRect(x: pad, y: r.when, width: right - pad, height: 42)
        if whenOpen || spansDays {
            let dateWidth = max(150, PlannerText.width(date.text, NSFont.systemFont(ofSize: 13)) + 28)
            date.frame = NSRect(x: pad, y: r.fields, width: dateWidth, height: 30)
            start.frame = NSRect(x: date.frame.maxX + 10, y: r.fields, width: 66, height: 30)
            end.frame = NSRect(x: start.frame.maxX + 24, y: r.fields, width: 66, height: 30)
            if spansDays {
                endDate.frame = NSRect(x: pad, y: r.fields + 38, width: dateWidth, height: 30)
                end.frame = NSRect(x: endDate.frame.maxX + 10, y: r.fields + 38, width: 66, height: 30)
            }
        }
        for (chip, frame) in zip(chipViews, r.chips) { chip.frame = frame }
        notesScroll.frame = NSRect(x: pad + 1, y: r.notes + 1, width: right - pad - 2, height: 58)
        notes.frame.size.width = notesScroll.contentSize.width
        moreButton.frame = NSRect(x: pad + 2, y: r.more + 4, width: moreButton.fittingWidth, height: 18)
        if moreOpen {
            location.frame = NSRect(x: pad, y: r.location, width: right - pad, height: 30)
            repeats.frame = NSRect(x: pad, y: r.repeats, width: repeats.fittingWidth, height: 30)
            meet.frame = NSRect(x: repeats.frame.maxX + EditorTokens.chipGap, y: r.repeats, width: meet.fittingWidth, height: 30)
            guestInput.frame = NSRect(x: pad, y: r.guests, width: right - pad, height: 30)
            for (index, button) in guestRemovers.enumerated() {
                button.frame = NSRect(x: right - 24, y: r.guestList + CGFloat(index) * 30, width: 22, height: 22)
            }
        }
        save.frame = NSRect(x: right - save.fittingWidth, y: r.footer, width: save.fittingWidth, height: 30)
        cancel.frame = NSRect(x: save.frame.minX - 18 - cancel.fittingWidth, y: r.footer + 7, width: cancel.fittingWidth, height: 17)
        let side = sheet.frame.maxX + 23
        repeatMenu?.frame = NSRect(x: side, y: 77, width: 340, height: repeatMenu?.height ?? 0)
        panel?.frame = NSRect(x: side, y: (repeatMenu?.frame.maxY ?? 77) + 16, width: 340, height: 302)
    }
    public override func draw(_ dirtyRect: NSRect) { Theme.scrim.setFill(); bounds.fill() }
}

/// The card's own drawing: the soft card, the big time, the description's field, guest rows, the loss notice.
final class BlockSheet: NSView {
    weak var editor: PlannerBlockEditor?
    override var isFlipped: Bool { true }
    static let label = NSFont.systemFont(ofSize: 12), body = NSFont.systemFont(ofSize: 13)
    static let big = NSFont.monospacedDigitSystemFont(ofSize: 34, weight: .light)
    override func draw(_ dirtyRect: NSRect) {
        guard let editor else { return }
        let draft = editor.draft, rows = editor.rows, calendar = editor.calendar, pad = PlannerBlockEditor.pad
        EditorTokens.drawCard(bounds.insetBy(dx: 0.5, dy: 0.5))
        // The time, big and light, with the day in serif and the length (Editores relajados).
        let day = BlockSheet.dayText(draft.start, calendar)
        let time = draft.allDay ? "Todo el día" : "\(PlannerText.clock(draft.start, calendar))–\(PlannerText.clock(draft.end, calendar))"
        BlockText.draw(time, at: NSPoint(x: pad, y: rows.when), font: Self.big, color: EditorTokens.ink)
        var x = pad + PlannerText.width(time, Self.big) + 12
        let serif = NSFont(name: "NewYorkSmall-RegularItalic", size: 13) ?? NSFontManager.shared.convert(NSFont(name: "Georgia", size: 13) ?? NSFont.systemFont(ofSize: 13), toHaveTrait: .italicFontMask)
        BlockText.draw(day, at: NSPoint(x: x, y: rows.when + 19), font: serif, color: EditorTokens.muted)
        x += PlannerText.width(day, serif)
        let minutes = Int(draft.end.timeIntervalSince(draft.start) / 60)
        if !draft.allDay, minutes > 0 {
            BlockText.draw(" · " + PlannerText.duration(minutes), at: NSPoint(x: x, y: rows.when + 19), font: Self.label, color: EditorTokens.muted)
        }
        if editor.whenOpen || editor.spansDays, !draft.allDay {
            BlockText.draw("–", at: NSPoint(x: editor.start.frame.maxX + 8, y: editor.end.frame.minY + 7), font: Self.body, color: EditorTokens.muted)
        }
        let right = bounds.width - pad
        // Description: the same quiet fill, the ring when typing in it.
        let typing = editor.window?.firstResponder === editor.notes
        EditorTokens.drawField(NSRect(x: pad, y: rows.notes, width: right - pad, height: 60), focused: typing)
        if editor.notes.string.isEmpty && !typing {
            BlockText.draw("Descripción", at: NSPoint(x: pad + 13, y: rows.notes + 10), font: Self.body, color: EditorTokens.faint)
        }
        if editor.moreOpen {
            for (index, guest) in draft.guests.enumerated() {
                let top = rows.guestList + CGFloat(index) * 30, name = guest.name.isEmpty ? guest.email : guest.name
                BlockText.avatar(BlockText.initials(name), center: NSPoint(x: pad + 11, y: top + 11), color: PlannerPalette.avatar(guest.email))
                BlockText.draw(name, at: NSPoint(x: pad + 30, y: top + 3), font: Self.body, color: EditorTokens.ink)
                if !guest.note.isEmpty {
                    let note = PlannerText.ellipsized("  · " + guest.note, width: right - 30 - pad - 30 - PlannerText.width(name, Self.body), font: Self.label)
                    BlockText.draw(note, at: NSPoint(x: pad + 30 + PlannerText.width(name, Self.body), y: top + 4.5), font: Self.label, color: EditorTokens.muted)
                }
            }
        }
        if let loss = editor.lossText {
            let box = NSRect(x: pad, y: rows.loss, width: right - pad, height: rows.lossHeight)
            EditorTokens.draftFill.setFill(); NSBezierPath(continuousRect: box, radius: 14).fill()
            BlockText.draw("⚠︎", at: NSPoint(x: box.minX + 12, y: box.minY + 10), font: PlannerBlockEditor.lossFont, color: EditorTokens.draftText)
            for (index, line) in BlockText.lines(loss, width: box.width - 46, font: PlannerBlockEditor.lossFont).enumerated() {
                BlockText.draw(line, at: NSPoint(x: box.minX + 32, y: box.minY + 10 + CGFloat(index) * 17), font: PlannerBlockEditor.lossFont, color: EditorTokens.draftText)
            }
        }
    }
    /// «lunes 22/12»; «hoy» and «mañana» by name.
    static func dayText(_ date: Date, _ calendar: Calendar) -> String {
        let today = calendar.startOfDay(for: Date()), day = calendar.startOfDay(for: date)
        let offset = calendar.dateComponents([.day], from: today, to: day).day ?? 99
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "es_ES"); formatter.calendar = calendar; formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEEE d/M"
        let text = formatter.string(from: date)
        switch offset {
        case 0: return "hoy " + text.split(separator: " ").last.map(String.init)!
        case 1: return "mañana " + text.split(separator: " ").last.map(String.init)!
        default: return text
        }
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
