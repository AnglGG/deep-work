import AppKit
import MotionSystem

/// A one-line field of the block editor: the system's, with its text in red when it cannot be used.
final class BlockInput: NSTextField, NSTextFieldDelegate {
    var field: NSTextField { self }
    var invalid = false { didSet { if invalid != oldValue { textColor = invalid ? .systemRed : .labelColor } } }
    var onChange: (String) -> Void = { _ in }
    var onEnter: (() -> Void)?
    init(_ text: String, placeholder: String = "", centered: Bool = false, label: String) {
        super.init(frame: .zero)
        stringValue = text; placeholderString = placeholder
        controlSize = .large; font = .systemFont(ofSize: NSFont.systemFontSize(for: .large)); bezelStyle = .roundedBezel; isBezeled = true
        alignment = centered ? .center : .natural; usesSingleLineMode = true; cell?.isScrollable = true; cell?.wraps = false
        delegate = self; setAccessibilityLabel(label)
    }
    required init?(coder: NSCoder) { fatalError() }
    var text: String { get { stringValue } set { stringValue = newValue } }
    func controlTextDidChange(_ notification: Notification) { invalid = false; onChange(stringValue) }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)), let onEnter, NSApp.currentEvent?.modifierFlags.contains(.command) != true {
            onEnter(); return true
        }
        return false
    }
}

/// A day or an hour in the system's date field: it can only hold a real one. A day opens the system's month under it.
final class BlockDate: NSDatePicker {
    var onChange: () -> Void = {}
    init(_ elements: NSDatePicker.ElementFlags, calendar: Calendar, label: String) {
        super.init(frame: .zero)
        datePickerStyle = .textField; datePickerElements = elements; presentsCalendarOverlay = elements == .yearMonthDay
        self.calendar = calendar; timeZone = calendar.timeZone; locale = Locale(identifier: "es_ES")
        controlSize = .regular; font = .systemFont(ofSize: NSFont.systemFontSize(for: .regular))
        target = self; action = #selector(changed); setAccessibilityLabel(label)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func changed() { onChange() }
    var fittingWidth: CGFloat { ceil(fittingSize.width) }
}

/// Minimalist BloqueEditor: shows only what the block has, never what it might have. Title + time/day + duration
/// menu, selected tasks + «＋ Añadir tarea» popover, optional detail lines only for non-default values, and one
/// «Más opciones ⌄» system menu alongside «Cancelar» and «Guardar» (the only filled button).
public final class PlannerBlockEditor: NSView, NSTextFieldDelegate, NSTextViewDelegate {
    public private(set) var draft: PlannerBlockDraft { didSet { if draft != oldValue { tell() } } }
    /// What there is written, at each change, once for all the changes of a turn.
    public var onWrite: (PlannerBlockDraft) -> Void = { _ in }
    private var telling = false
    private func tell() {
        guard !telling else { return }
        telling = true
        DispatchQueue.main.async { [weak self] in if let self { telling = false; onWrite(written) } }
    }
    /// The draft with the title and the description as they are now.
    public var written: PlannerBlockDraft { var now = draft; now.title = typedTitle?.title ?? title.stringValue; now.notes = notes.string; return now }
    public var onSave: (PlannerBlockDraft) -> Void = { _ in }
    public var onCancel: () -> Void = {}
    /// Tasks offered by the «Añadir tarea» popover (all open tasks in column order).
    public var taskChoices: [PlannerBlockDetail.Task] = [] {
        didSet { taskPicker?.configure(choices: taskChoices, selected: selectedTasks) }
    }
    /// Automatic title rule (injected by composition using `BlockName.automatic`).
    public var autoTitle: ([PlannerBlockDetail.Task]) -> String = { tasks in
        tasks.count == 1 ? tasks[0].title : "Bloque de trabajo"
    }
    /// Where a new block can be saved, as `PlannerBlockDraft.destination` values (`google`, `todoist`, `notion`).
    public var destinations: [String] = ["google"] { didSet { reconcileDestination(); relayout() } }
    /// The user's default calendar ID: when the block uses it, the calendar detail line stays hidden.
    public var usualCalendarID = "" { didSet { if usualCalendarID != oldValue { relayout() } } }
    public var sheetX: CGFloat = 228 { didSet { needsLayout = true } }
    /// «Today» for the words of the title («mañana», «lun»); the composition passes its clock.
    public var today = Date()
    let calendar: Calendar
    static let sheetWidth: CGFloat = 440, pad = EditorTokens.cardPadding, textX: CGFloat = 44, quietInset: CGFloat = 11
    let sheet = BlockSheet()
    /// In the system's sheet: the window brings the ground and the dimming, and grows with the fields shown.
    public var inSheet = false { didSet { needsLayout = true; needsDisplay = true; sheet.needsDisplay = true } }
    public var onResize: (NSSize) -> Void = { _ in }
    public var sheetSize: NSSize { NSSize(width: Self.sheetWidth, height: rows.height) }

    let title = NSTextField()
    lazy var date = BlockDate(.yearMonthDay, calendar: calendar, label: "Fecha")
    lazy var start = BlockDate(.hourMinute, calendar: calendar, label: "Empieza")
    lazy var end = BlockDate(.hourMinute, calendar: calendar, label: "Termina")
    /// The end's own date, for a timed event that ends on another day.
    lazy var endDate = BlockDate(.yearMonthDay, calendar: calendar, label: "Fecha de fin")
    var spansDays = false
    /// Exact fields replacing the time/day text in the same row.
    var whenOpen = false
    /// Whether the description row was explicitly revealed via «Añadir descripción».
    var notesShown = false

    static let durationChoices: [(String, Int)] = [("30 min", 30), ("1 h", 60), ("1 h 30", 90), ("2 h", 120), ("3 h", 180)]
    lazy var whenButton = BlockButton("", style: .link, label: "Cambiar fecha y hora") { [weak self] in self?.toggleWhen() }
    lazy var durationButton = BlockButton("1 h", style: .quiet(EditorTokens.ink), label: "Duración") { [weak self] in self?.chooseDuration() }

    let taskList = EditorBlockTasks()
    lazy var addTask = BlockButton("Añadir tarea", style: .quiet(EditorTokens.muted), label: "Añadir tarea") { [weak self] in self?.toggleTaskPicker() }

    // Detail rows (shown ONLY when non-default).
    lazy var destinationDetail = BlockButton("", style: .quiet(EditorTokens.ink), label: "Destino") { [weak self] in self?.chooseDestinationMenu() }
    lazy var repeatDetail = BlockButton("", style: .quiet(EditorTokens.ink), label: "Repetición") { [weak self] in self?.chooseRepeat() }
    lazy var reminderDetail = BlockButton("", style: .quiet(EditorTokens.ink), label: "Aviso") { [weak self] in self?.chooseReminder() }
    lazy var calendarDetail = BlockButton("", style: .quiet(EditorTokens.ink), label: "Calendario") { [weak self] in self?.chooseCalendar() }
    lazy var deepDetail = BlockButton("Sin Deep work", style: .quiet(EditorTokens.ink), label: "Deep work") { [weak self] in self?.chooseDeep() }
    lazy var meetDetail = BlockButton("", style: .quiet(EditorTokens.ink), label: "Google Meet") { [weak self] in self?.chooseMeet() }

    let notesScroll = NSScrollView(), notes = NSTextView()

    lazy var moreButton = BlockButton("Más opciones", style: .quiet(EditorTokens.muted), label: "Más opciones") { [weak self] in self?.openMoreMenu() }
    lazy var cancel = BlockButton("Cancelar", style: .quiet(EditorTokens.muted)) { [weak self] in self?.onCancel() }
    lazy var save = BlockButton("Guardar", style: .accent) { [weak self] in self?.commit() }

    var panel: PlannerRepeatPanel?
    private var panelPopover: SystemPopover?
    var taskPicker: PlannerEditorTasks?
    private var taskPopover: SystemPopover?

    /// The title as typed in this session: its trailing time words are read («mañana 17-18») and left out on saving.
    var typedTitle: PlannerWhen.Parsed?
    public override var isFlipped: Bool { true }

    public init(_ draft: PlannerBlockDraft, calendar: Calendar, destinations: [String] = ["google"]) {
        self.draft = draft; self.calendar = calendar; self.destinations = destinations
        super.init(frame: NSRect(x: 0, y: 0, width: 1200, height: 800))
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Editar bloque")
        addSubview(sheet)
        title.stringValue = draft.title; title.placeholderString = "Título · «mañana 17-18»"
        title.isBordered = false; title.drawsBackground = false; title.focusRingType = .none
        title.font = NSFont.systemFont(ofSize: 20, weight: .semibold); title.textColor = EditorTokens.ink
        title.cell?.isScrollable = true; title.cell?.wraps = false; title.setAccessibilityLabel("Título")
        title.delegate = self

        for view in [title, whenButton, durationButton, date, start, end, endDate, taskList, addTask,
                     destinationDetail, repeatDetail, reminderDetail, calendarDetail, deepDetail, meetDetail,
                     notesScroll, moreButton, cancel, save] as [NSView] {
            sheet.addSubview(view)
        }

        durationButton.chevron = true
        moreButton.chevron = true
        taskList.onRemove = { [weak self] id in self?.removeTask(id: id) }
        taskList.onExitTab = { [weak self] back in
            guard let self, let first = taskList.firstFocus else { return }
            let loop = keyLoop
            guard let idx = loop.firstIndex(where: { $0 === first }) else { return }
            let next = loop[(idx + (back ? loop.count - 1 : 1)) % loop.count]
            window?.makeFirstResponder(next)
        }

        spansDays = !draft.allDay && calendar.startOfDay(for: draft.end.addingTimeInterval(-1)) != calendar.startOfDay(for: draft.start)
        showWhen()
        for field in [date, start, end, endDate] { field.onChange = { [weak self] in self?.readWhen(); self?.relayout() } }
        title.target = self; title.action = #selector(confirmTitle)

        notesScroll.drawsBackground = false; notesScroll.hasVerticalScroller = true; notesScroll.autohidesScrollers = true; notesScroll.borderType = .noBorder
        notes.string = draft.notes; notes.font = NSFont.systemFont(ofSize: 13); notes.textColor = EditorTokens.ink; notes.drawsBackground = false
        notes.isRichText = false; notes.textContainer?.lineFragmentPadding = 0; notes.textContainerInset = NSSize(width: 0, height: 5)
        notes.setAccessibilityLabel("Descripción")
        notes.isVerticallyResizable = true; notes.autoresizingMask = [.width]; notes.delegate = self
        notesScroll.documentView = notes

        sheet.editor = self
        reconcileDestination()
        relayout()
    }
    required init?(coder: NSCoder) { fatalError() }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        layoutSubtreeIfNeeded()
        if !inSheet { Motion.openEditor(sheet) }
        guard window?.makeFirstResponder(title) == true else { return }
        title.currentEditor()?.selectedRange = NSRange(location: (title.stringValue as NSString).length, length: 0)
    }
    public override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) ?? self }
    public override func mouseDown(with event: NSEvent) {
        if inSheet {
            if taskPicker != nil || panel != nil { closeMenus() } else { window?.makeFirstResponder(nil) }
        } else if taskPicker != nil || panel != nil {
            closeMenus()
        } else {
            onCancel()
        }
    }

    // MARK: Destination & tasks

    var isNew: Bool { draft.id.isEmpty }
    static func destination(_ id: String) -> EditorDestination { EditorDestination(rawValue: id == "google" ? "google" : id) ?? .google }
    var shownDestinations: [String] { isNew && selectedTasks.isEmpty ? (destinations.isEmpty ? ["google"] : destinations) : ["google"] }
    var canChooseDestination: Bool { isNew && selectedTasks.isEmpty && shownDestinations.count > 1 }

    private func reconcileDestination() {
        if !shownDestinations.contains(draft.destination) { draft.destination = shownDestinations[0] }
    }

    func chooseDestination(_ id: String) {
        guard id != draft.destination, isNew, shownDestinations.contains(id) else { return }
        draft.destination = id
        relayout()
        Motion.showEditorField(sheet)
    }

    var selectedTasks: [PlannerBlockDetail.Task] {
        draft.tasks.isEmpty ? (draft.task.map { [$0] } ?? []) : draft.tasks
    }

    func setDuration(minutes: Int) {
        if draft.allDay { draft.allDay = false }
        readWhen()
        draft.end = draft.start.addingTimeInterval(TimeInterval(max(15, minutes) * 60))
        spansDays = calendar.startOfDay(for: draft.end.addingTimeInterval(-1)) != calendar.startOfDay(for: draft.start)
        showWhen()
        relayout()
    }

    func stepDuration(by delta: Int) {
        guard !draft.allDay else { return }
        readWhen()
        let current = Int(round(draft.end.timeIntervalSince(draft.start) / 60))
        let next = max(15, min(1440, current + delta))
        setDuration(minutes: next)
    }

    func toggleTask(_ task: PlannerBlockDetail.Task) {
        var list = selectedTasks
        if let index = list.firstIndex(where: { $0.id == task.id }) { list.remove(at: index) } else { list.append(task) }
        draft.tasks = list; draft.task = list.first
        reconcileDestination()
        taskPicker?.updateSelected(list)
        relayout()
    }

    func removeTask(id: String) {
        var list = selectedTasks
        guard let oldIndex = list.firstIndex(where: { $0.id == id }) else { return }
        let wasFocused = taskList.rows.indices.contains(oldIndex) && window?.firstResponder === taskList.rows[oldIndex]
        list.remove(at: oldIndex)
        draft.tasks = list; draft.task = list.first
        reconcileDestination()
        taskPicker?.updateSelected(list)
        relayout()
        if wasFocused {
            if !list.isEmpty {
                _ = taskList.focusRow(at: min(oldIndex, list.count - 1))
            } else {
                window?.makeFirstResponder(addTask)
            }
        }
    }

    /// The fields this block fills, for the loss notice.
    var filledFields: Set<EditorDestination.Field> {
        var fields: Set<EditorDestination.Field> = [.title, .start, .end]
        if draft.allDay { fields.insert(.allDay) }
        if draft.reminderMinutes != nil { fields.insert(.reminder) }
        if !selectedTasks.isEmpty { fields.insert(.task) }
        if !notes.string.isEmpty { fields.insert(.notes) }
        if !draft.recurrence.isEmpty { fields.insert(.repetition) }
        if draft.addMeet || !draft.meetURL.isEmpty { fields.insert(.meet) }
        return fields
    }

    /// «Notion no guarda repetición y Google Meet. Se perderá al guardar aquí.» plus the lossy notes; nil: nothing lost.
    var lossText: String? {
        let target = Self.destination(draft.destination), filled = filledFields
        var parts: [String] = []
        if let lost = target.lossNotice(filled) { parts.append(lost) }
        let notes = EditorDestination.Field.allCases.compactMap { field -> String? in
            guard filled.contains(field), case let .lossy(note) = target.support(field) else { return nil }
            return note
        }
        if !notes.isEmpty { parts.append(Array(Set(notes)).sorted().joined(separator: " · ") + ".") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    // MARK: Dates

    /// The date and times of the fields into the draft; an end at or before the start is the next day's.
    func readWhen() {
        let day = calendar.startOfDay(for: date.dateValue)
        if draft.allDay {
            let length = max(1, calendar.dateComponents([.day], from: calendar.startOfDay(for: draft.start), to: calendar.startOfDay(for: draft.end)).day ?? 1)
            draft.start = day; draft.end = calendar.date(byAdding: .day, value: length, to: day)!; return
        }
        func at(_ field: BlockDate, _ day: Date) -> Date {
            let clock = calendar.dateComponents([.hour, .minute], from: field.dateValue)
            return calendar.date(bySettingHour: clock.hour!, minute: clock.minute!, second: 0, of: day)!
        }
        draft.start = at(start, day)
        draft.end = at(end, spansDays ? calendar.startOfDay(for: endDate.dateValue) : day)
        while draft.end <= draft.start { draft.end = calendar.date(byAdding: .day, value: 1, to: draft.end)! }
    }

    private func showWhen() {
        date.dateValue = draft.start; start.dateValue = draft.start; end.dateValue = draft.end; endDate.dateValue = draft.end
    }

    /// The words at the end of the title move the block as they are typed («mañana 17-18»): the exact fields follow.
    public func controlTextDidChange(_ notification: Notification) {
        guard (notification.object as? NSTextField) === title else { return }
        typedTitle = PlannerWhen.parse(title.stringValue, today: today, calendar: calendar); tell()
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
        showWhen()
        relayout()
    }

    func toggleWhen() {
        whenOpen.toggle(); relayout()
        if whenOpen { window?.makeFirstResponder(draft.allDay ? date : start) }
    }

    func openCustomDuration() {
        if draft.allDay { draft.allDay = false }
        whenOpen = true; relayout()
        window?.makeFirstResponder(end)
    }

    func toggleAllDay() {
        readWhen(); draft.allDay.toggle(); spansDays = false
        if draft.allDay {
            let day = calendar.startOfDay(for: draft.start); draft.start = day; draft.end = calendar.date(byAdding: .day, value: 1, to: day)!
        } else {
            let day = calendar.startOfDay(for: draft.start), hour = max(8, min(22, calendar.component(.hour, from: Date())))
            draft.start = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)!; draft.end = draft.start.addingTimeInterval(3600)
            showWhen()
        }
        relayout()
    }

    func toggleMeet() {
        if draft.meetURL.isEmpty { draft.addMeet.toggle() } else { draft.meetURL = ""; draft.addMeet = false }
        relayout()
    }

    func revealNotes() {
        notesShown = true
        relayout()
        window?.makeFirstResponder(notes)
    }

    // MARK: Menus & popovers

    func popUp(_ menu: NSMenu, under button: NSView) {
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    var currentDurationMinutes: Int {
        draft.allDay ? 0 : max(15, Int(round(draft.end.timeIntervalSince(draft.start) / 60)))
    }

    func durationMenu() -> NSMenu {
        let menu = NSMenu(title: "Duración")
        let current = currentDurationMinutes
        let presetMinutes = Set(Self.durationChoices.map(\.1))
        if !draft.allDay, !presetMinutes.contains(current) {
            let custom = PlannerMenuItem(PlannerText.duration(current), key: "", modifiers: []) { [weak self] in self?.setDuration(minutes: current) }
            custom.state = .on
            menu.addItem(custom)
            menu.addItem(.separator())
        }
        for (label, minutes) in Self.durationChoices {
            let item = PlannerMenuItem(label, key: "", modifiers: []) { [weak self] in self?.setDuration(minutes: minutes) }
            item.state = !draft.allDay && current == minutes ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(PlannerMenuItem("Otra duración…", key: "", modifiers: []) { [weak self] in self?.openCustomDuration() })
        return menu
    }
    func chooseDuration() { popUp(durationMenu(), under: durationButton) }

    func calendarMenu() -> NSMenu {
        let menu = NSMenu(title: "Calendario")
        for choice in draft.calendars {
            let item = PlannerMenuItem(choice.title, key: "", modifiers: []) { [weak self] in self?.draft.calendarID = choice.id; self?.relayout() }
            item.image = PlannerMenuItem.swatch(choice.color, dashed: false); item.state = choice.id == draft.calendarID ? .on : .off
            menu.addItem(item)
        }
        return menu
    }
    func chooseCalendar() { popUp(calendarMenu(), under: calendarDetail) }

    static let reminderChoices: [(String, Int?)] = [("Sin aviso", nil), ("10 min antes", 10), ("30 min antes", 30), ("1 h antes", 60), ("1 día antes", 1440)]
    func reminderMenu() -> NSMenu {
        let menu = NSMenu(title: "Aviso")
        for (title, minutes) in Self.reminderChoices {
            let item = PlannerMenuItem(title, key: "", modifiers: []) { [weak self] in self?.draft.reminderMinutes = minutes; self?.relayout() }
            item.state = draft.reminderMinutes == minutes ? .on : .off; menu.addItem(item)
        }
        return menu
    }
    func chooseReminder() { popUp(reminderMenu(), under: reminderDetail) }
    static func reminderTitle(_ minutes: Int?) -> String {
        guard let minutes else { return "Aviso" }
        return reminderChoices.first { $0.1 == minutes }?.0 ?? (minutes % 60 == 0 ? "\(minutes / 60) h antes" : "\(minutes) min antes")
    }

    func destinationMenu() -> NSMenu {
        let menu = NSMenu(title: "Guardar en")
        for id in shownDestinations {
            let target = Self.destination(id)
            let item = PlannerMenuItem(target.name, key: "", modifiers: []) { [weak self] in self?.chooseDestination(id) }
            item.image = PlannerMenuItem.swatch(target.color, dashed: false)
            item.state = id == draft.destination ? .on : .off
            menu.addItem(item)
        }
        return menu
    }
    func chooseDestinationMenu() {
        guard canChooseDestination else { return }
        popUp(destinationMenu(), under: destinationDetail)
    }

    func chooseDeep() {
        let menu = NSMenu(title: "Deep work")
        let on = PlannerMenuItem("Deep work", key: "", modifiers: []) { [weak self] in self?.draft.deep = true; self?.relayout() }
        on.state = draft.deep ? .on : .off
        let off = PlannerMenuItem("Sin Deep work", key: "", modifiers: []) { [weak self] in self?.draft.deep = false; self?.relayout() }
        off.state = !draft.deep ? .on : .off
        menu.addItem(on); menu.addItem(off)
        popUp(menu, under: deepDetail)
    }

    func chooseMeet() {
        let menu = NSMenu(title: "Google Meet")
        let remove = PlannerMenuItem("Quitar Google Meet", key: "", modifiers: []) { [weak self] in
            self?.draft.addMeet = false; self?.draft.meetURL = ""; self?.relayout()
        }
        menu.addItem(remove)
        popUp(menu, under: meetDetail)
    }

    /// The single «Más opciones ⌄» menu holding every secondary option of the block.
    func moreMenu() -> NSMenu {
        let menu = NSMenu(title: "Más opciones")
        let deepItem = PlannerMenuItem("Deep work", key: "", modifiers: []) { [weak self] in self?.draft.deep.toggle(); self?.relayout() }
        deepItem.state = draft.deep ? .on : .off
        menu.addItem(deepItem)

        let allDayItem = PlannerMenuItem("Todo el día", key: "", modifiers: []) { [weak self] in self?.toggleAllDay() }
        allDayItem.state = draft.allDay ? .on : .off
        menu.addItem(allDayItem)

        menu.addItem(.separator())

        let repeatItem = NSMenuItem(title: "Repetir", action: nil, keyEquivalent: "")
        repeatItem.submenu = repeatMenu()
        menu.addItem(repeatItem)

        let reminderItem = NSMenuItem(title: "Aviso", action: nil, keyEquivalent: "")
        reminderItem.submenu = reminderMenu()
        menu.addItem(reminderItem)

        if draft.calendars.count > 1 {
            let calItem = NSMenuItem(title: "Calendario", action: nil, keyEquivalent: "")
            calItem.submenu = calendarMenu()
            menu.addItem(calItem)
        }

        let hasMeet = draft.addMeet || !draft.meetURL.isEmpty
        let meetItem = PlannerMenuItem(hasMeet ? "Quitar Google Meet" : "Añadir Google Meet", key: "", modifiers: []) { [weak self] in self?.toggleMeet() }
        menu.addItem(meetItem)

        if !notesShown && notes.string.isEmpty {
            let notesItem = PlannerMenuItem("Añadir descripción", key: "", modifiers: []) { [weak self] in self?.revealNotes() }
            menu.addItem(notesItem)
        }

        if canChooseDestination {
            menu.addItem(.separator())
            let destItem = NSMenuItem(title: "Guardar en", action: nil, keyEquivalent: "")
            destItem.submenu = destinationMenu()
            menu.addItem(destItem)
        }
        return menu
    }
    func openMoreMenu() { popUp(moreMenu(), under: moreButton) }

    func toggleTaskPicker() {
        if taskPicker != nil { closeTaskPicker(); return }
        showTaskPicker()
    }

    public func showTaskPicker() {
        closeMenus()
        let picker = PlannerEditorTasks()
        picker.configure(choices: taskChoices, selected: selectedTasks)
        picker.onToggle = { [weak self] task in self?.toggleTask(task) }
        picker.onClose = { [weak self] in self?.closeTaskPicker(); self?.window?.makeFirstResponder(self?.addTask) }
        let size = picker.preferredSize()
        picker.frame.size = size
        taskPicker = picker
        layoutSubtreeIfNeeded()
        // Anchor to the right of the first task row (or «Añadir tarea» when empty) so the popover never jumps.
        let anchorRect: NSRect
        if let firstRow = taskList.rows.first {
            anchorRect = sheet.convert(firstRow.bounds, from: firstRow)
        } else {
            anchorRect = NSRect(x: Self.pad, y: rows.addTask, width: Self.sheetWidth - 2 * Self.pad, height: 28)
        }
        let popover = SystemPopover(picker, behavior: .transient) { [weak self] in
            self?.taskPicker = nil; self?.taskPopover = nil
        }
        if popover.show(beside: anchorRect, of: sheet, edge: .maxX) {
            picker.floats = false
            taskPopover = popover
        } else {
            picker.floats = true
            addSubview(picker)
            needsLayout = true
        }
        window?.makeFirstResponder(picker.search.field)
    }

    func closeTaskPicker() {
        taskPopover?.close(); taskPopover = nil
        taskPicker?.removeFromSuperview(); taskPicker = nil
    }

    // MARK: Saving & keyboard

    @objc private func confirmTitle() { commit() }
    func commit() {
        readWhen()
        draft.title = (typedTitle?.title ?? title.stringValue).trimmingCharacters(in: .whitespacesAndNewlines)
        draft.notes = notes.string
        onSave(draft)
    }

    /// Keyboard shortcuts:
    /// - `esc`: clears task search -> closes task popover / repeat panel -> cancels editor.
    /// - `⌘↵`: saves.
    /// - `⌘E`: opens «Más opciones ⌄».
    /// - `⌥↓` / `⌥↑`: +15 / −15 min (except when typing in the description).
    public func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.keyCode == 53 {
            if let picker = taskPicker {
                if picker.clearSearchIfNeeded() { return true }
                closeTaskPicker()
                window?.makeFirstResponder(addTask)
                return true
            }
            if panel != nil { closeMenus(); return true }
            onCancel()
            return true
        }
        if (event.keyCode == 36 || event.keyCode == 76), flags == .command { commit(); return true }
        if flags == .command, (event.charactersIgnoringModifiers ?? "").lowercased() == "e" { openMoreMenu(); return true }
        if flags == .option, (event.keyCode == 125 || event.keyCode == 126), window?.firstResponder !== notes {
            stepDuration(by: event.keyCode == 125 ? 15 : -15)
            return true
        }
        return false
    }
    public override func performKeyEquivalent(with event: NSEvent) -> Bool { handleKey(event) || super.performKeyEquivalent(with: event) }
    public override func cancelOperation(_ sender: Any?) {
        if let picker = taskPicker {
            if !picker.clearSearchIfNeeded() { closeTaskPicker() }
        } else if panel != nil {
            closeMenus()
        } else {
            onCancel()
        }
    }

    // MARK: Repetition

    func repeatTitle() -> String {
        if draft.recurrence.isEmpty { return "No se repite" }
        return PlannerRepeat(rules: draft.recurrence)?.describe(draft.start, calendar) ?? "Personalizada"
    }

    func repeatMenu() -> NSMenu {
        readWhen()
        let current = PlannerRepeat(rules: draft.recurrence), presets = PlannerRepeat.presets(draft.start, calendar), menu = NSMenu(title: "Repetición")
        func add(_ title: String, on: Bool, _ run: @escaping (PlannerBlockEditor) -> Void) {
            let item = PlannerMenuItem(title, key: "", modifiers: []) { [weak self] in if let self { run(self); relayout() } }
            item.state = on ? .on : .off; menu.addItem(item)
        }
        add("No se repite", on: draft.recurrence.isEmpty) { $0.draft.recurrence = [] }
        for preset in presets { add(preset.describe(draft.start, calendar), on: preset == current) { $0.draft.recurrence = preset.rules } }
        menu.addItem(.separator())
        add("Personalizada…", on: !draft.recurrence.isEmpty && !presets.contains { $0 == current }) { $0.showCustomRepeat() }
        return menu
    }
    func chooseRepeat() { popUp(repeatMenu(), under: repeatDetail) }

    public func showCustomRepeat() {
        closeMenus()
        let rule = PlannerRepeat(rules: draft.recurrence) ?? PlannerRepeat(.weekly, weekdays: [PlannerRepeat.weekday(draft.start, calendar)])
        let panel = PlannerRepeatPanel(rule, start: draft.start, calendar: calendar)
        panel.frame.size = PlannerRepeatPanel.size
        panel.onDone = { [weak self] rule in self?.draft.recurrence = rule.rules; self?.closeMenus(); self?.relayout() }
        panel.onCancel = { [weak self] in self?.closeMenus() }
        self.panel = panel
        layoutSubtreeIfNeeded()
        let anchorView: NSView = repeatDetail.isHidden ? moreButton : repeatDetail
        let popover = SystemPopover(panel) { [weak self] in self?.panel = nil; self?.panelPopover = nil }
        if popover.show(beside: anchorView.bounds, of: anchorView, edge: .maxX) { panel.floats = false; panelPopover = popover } else { addSubview(panel); needsLayout = true }
    }

    func closeMenus() {
        closeTaskPicker()
        panelPopover?.close(); panelPopover = nil; panel?.removeFromSuperview(); panel = nil
    }

    // MARK: Detail visibility & layout

    enum DetailKind { case destination, repeats, reminder, calendar, deep, meet }
    struct DetailEntry {
        let kind: DetailKind
        let button: BlockButton
        let y: CGFloat
    }

    var showsDestinationDetail: Bool { draft.destination != "google" }
    var showsRepeatDetail: Bool { !draft.recurrence.isEmpty }
    var showsReminderDetail: Bool { draft.reminderMinutes != nil }
    var showsCalendarDetail: Bool { draft.calendars.count > 1 && !usualCalendarID.isEmpty && draft.calendarID != usualCalendarID }
    var showsDeepDetail: Bool { !draft.deep }
    var showsMeetDetail: Bool { draft.addMeet || !draft.meetURL.isEmpty }
    var showsNotes: Bool { notesShown || !notes.string.isEmpty }

    private var activeDetailPairs: [(DetailKind, BlockButton)] {
        var list: [(DetailKind, BlockButton)] = []
        if showsDestinationDetail { list.append((.destination, destinationDetail)) }
        if showsRepeatDetail { list.append((.repeats, repeatDetail)) }
        if showsReminderDetail { list.append((.reminder, reminderDetail)) }
        if showsCalendarDetail { list.append((.calendar, calendarDetail)) }
        if showsDeepDetail { list.append((.deep, deepDetail)) }
        if showsMeetDetail { list.append((.meet, meetDetail)) }
        return list
    }

    struct Rows {
        var title: CGFloat = 0, when: CGFloat = 0, whenHeight: CGFloat = 28
        var taskList: CGFloat = 0, taskListHeight: CGFloat = 0, addTask: CGFloat = 0
        var details: [DetailEntry] = []
        var notes: CGFloat = 0, notesHeight: CGFloat = 0
        var loss: CGFloat = 0, lossHeight: CGFloat = 0
        var footer: CGFloat = 0, height: CGFloat = 0
    }

    static let lossFont = NSFont.systemFont(ofSize: 12.5)
    static let notesFont = NSFont.systemFont(ofSize: 13)

    private var notesHeight: CGFloat {
        guard showsNotes else { return 0 }
        let width = Self.sheetWidth - Self.pad - Self.textX
        let count = notes.string.isEmpty ? 1 : max(1, min(5, BlockText.lines(notes.string, width: width, font: Self.notesFont).count))
        return CGFloat(count) * 18 + 12
    }

    var rows: Rows {
        let pad = Self.pad, width = Self.sheetWidth - 2 * pad, gap = EditorTokens.gap
        var r = Rows(), y = pad
        r.title = y; y += 28 + 4
        r.when = y
        r.whenHeight = (spansDays && !draft.allDay) ? 62 : 28
        y += r.whenHeight + gap

        r.taskList = y
        r.taskListHeight = taskList.preferredHeight
        y += r.taskListHeight
        r.addTask = y; y += 28

        let pairs = activeDetailPairs
        let hasDetailsBlock = !pairs.isEmpty || showsNotes
        if hasDetailsBlock { y += gap }
        for (kind, button) in pairs {
            r.details.append(DetailEntry(kind: kind, button: button, y: y))
            y += 28
        }
        r.notes = y
        r.notesHeight = notesHeight
        if showsNotes { y += r.notesHeight }

        if let loss = lossText {
            y += gap
            let lines = BlockText.lines(loss, width: width - 34, font: Self.lossFont).count
            r.loss = y; r.lossHeight = CGFloat(max(1, lines)) * 17 + 20; y += r.lossHeight
        }
        r.footer = y + EditorTokens.footerGap
        r.height = r.footer + 30 + pad
        return r
    }

    func relayout() {
        let target = Self.destination(draft.destination)
        save.title = draft.destination != "google" ? "Guardar en \(target.name)" : "Guardar"
        save.setAccessibilityLabel(draft.destination != "google" ? "Guardar en \(target.name)" : "Guardar")

        let chosen = selectedTasks
        title.placeholderString = chosen.isEmpty ? "Título · «mañana 17-18»" : autoTitle(chosen)

        durationButton.isHidden = draft.allDay
        durationButton.title = PlannerText.duration(currentDurationMinutes)
        let exact = whenOpen || spansDays
        whenButton.isHidden = exact
        for field in [date, start, end, endDate] { field.isHidden = !exact }
        for field in [start, end] where draft.allDay { field.isHidden = true }
        endDate.isHidden = endDate.isHidden || draft.allDay || !spansDays

        taskList.update(chosen)
        taskList.isHidden = chosen.isEmpty

        destinationDetail.isHidden = !showsDestinationDetail
        destinationDetail.title = "Se guarda en \(target.name)"

        repeatDetail.isHidden = !showsRepeatDetail
        repeatDetail.title = repeatTitle()

        reminderDetail.isHidden = !showsReminderDetail
        reminderDetail.title = Self.reminderTitle(draft.reminderMinutes)

        calendarDetail.isHidden = !showsCalendarDetail
        calendarDetail.title = draft.calendar?.title ?? "Calendario"

        deepDetail.isHidden = !showsDeepDetail

        meetDetail.isHidden = !showsMeetDetail
        if !draft.meetURL.isEmpty { meetDetail.title = "Google Meet · \(draft.meetURL.replacingOccurrences(of: "https://", with: ""))" }
        else { meetDetail.title = "Google Meet · se crea al guardar" }

        notesScroll.isHidden = !showsNotes

        let height = rows.height
        if sheet.frame.height != height { sheet.frame.size.height = height; onResize(sheetSize) }
        linkKeyLoop()
        needsLayout = true; sheet.needsLayout = true; sheet.needsDisplay = true
    }

    /// ⇥ runs through the card only, top to bottom and back to the title. The task list is a single Tab stop.
    var keyLoop: [NSView] {
        var loop: [NSView] = [title]
        if whenOpen || spansDays {
            loop.append(date)
            if !draft.allDay { loop.append(start) }
            if spansDays && !draft.allDay { loop.append(endDate) }
            if !draft.allDay { loop.append(end) }
        } else {
            loop.append(whenButton)
        }
        if !durationButton.isHidden { loop.append(durationButton) }
        if let firstTask = taskList.firstFocus { loop.append(firstTask) }
        loop.append(addTask)
        for (_, button) in activeDetailPairs { loop.append(button) }
        if !notesScroll.isHidden { loop.append(notes) }
        loop.append(contentsOf: [moreButton, cancel, save])
        return loop
    }

    func linkKeyLoop() {
        let loop = keyLoop
        for (index, view) in loop.enumerated() { view.nextKeyView = loop[(index + 1) % loop.count] }
    }

    public func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard textView === notes else { return false }
        if selector == #selector(NSResponder.insertTab(_:)) { window?.makeFirstResponder(notes.nextKeyView); return true }
        if selector == #selector(NSResponder.insertBacktab(_:)) {
            let loop = keyLoop
            if let idx = loop.firstIndex(of: notes) { window?.makeFirstResponder(loop[(idx + loop.count - 1) % loop.count]) }
            return true
        }
        return false
    }
    public func textDidChange(_ notification: Notification) { tell(); relayout() }
    public func textDidBeginEditing(_ notification: Notification) { sheet.needsDisplay = true }
    public func textDidEndEditing(_ notification: Notification) { sheet.needsDisplay = true }

    public override func layout() {
        super.layout()
        let r = rows, pad = Self.pad, right = Self.sheetWidth - pad
        sheet.frame = NSRect(x: inSheet ? 0 : sheetX, y: inSheet ? 0 : 12, width: Self.sheetWidth, height: r.height)

        title.frame = NSRect(x: pad - 2, y: r.title, width: right - pad + 4, height: 28)

        let durW = durationButton.isHidden ? 0 : durationButton.fittingWidth
        if !durationButton.isHidden {
            durationButton.frame = NSRect(x: right - durW + Self.quietInset, y: r.when, width: durW, height: 28)
        }
        if whenOpen || spansDays {
            let dateWidth = date.fittingWidth, hour = start.fittingWidth
            date.frame = NSRect(x: pad, y: r.when + 2, width: dateWidth, height: 24)
            start.frame = NSRect(x: date.frame.maxX + 8, y: r.when + 2, width: hour, height: 24)
            end.frame = NSRect(x: start.frame.maxX + 20, y: r.when + 2, width: hour, height: 24)
            if spansDays {
                endDate.frame = NSRect(x: pad, y: r.when + 34, width: dateWidth, height: 24)
                end.frame = NSRect(x: endDate.frame.maxX + 8, y: r.when + 34, width: hour, height: 24)
            }
        } else {
            let whenMaxX = durationButton.isHidden ? right : durationButton.frame.minX - 6
            whenButton.frame = NSRect(x: pad, y: r.when, width: max(80, whenMaxX - pad), height: 28)
        }

        if !taskList.isHidden {
            taskList.frame = NSRect(x: pad, y: r.taskList, width: right - pad, height: r.taskListHeight)
        }

        let quietX = Self.textX - Self.quietInset
        let maxQuietW = right - quietX + Self.quietInset
        addTask.frame = NSRect(x: quietX, y: r.addTask, width: min(addTask.fittingWidth, maxQuietW), height: 28)

        for entry in r.details {
            entry.button.frame = NSRect(x: quietX, y: entry.y, width: min(entry.button.fittingWidth, maxQuietW), height: 28)
        }

        if !notesScroll.isHidden {
            notesScroll.frame = NSRect(x: Self.textX, y: r.notes, width: right - Self.textX, height: r.notesHeight)
            notes.frame.size.width = notesScroll.contentSize.width
        }

        moreButton.frame = NSRect(x: pad - Self.quietInset, y: r.footer + 1, width: moreButton.fittingWidth, height: 28)
        save.frame = NSRect(x: right - save.fittingWidth, y: r.footer, width: save.fittingWidth, height: 30)
        cancel.frame = NSRect(x: save.frame.minX - 6 - cancel.fittingWidth, y: r.footer + 1, width: cancel.fittingWidth, height: 28)

        if let panel, panel.superview === self { panel.frame.origin = NSPoint(x: sheet.frame.maxX + 16, y: sheet.frame.minY + 40) }
        if let picker = taskPicker, picker.superview === self {
            picker.frame.origin = NSPoint(x: sheet.frame.maxX + 16, y: sheet.frame.minY + r.taskList)
        }
    }

    public override func draw(_ dirtyRect: NSRect) { if !inSheet { Theme.scrim.setFill(); bounds.fill() } }
}

/// The card's own drawing: soft card, quiet time/day line, aligned 16 pt icons at x = 20, borderless description
/// placeholder and loss notice.
final class BlockSheet: NSView {
    weak var editor: PlannerBlockEditor?
    override var isFlipped: Bool { true }
    static let body = NSFont.systemFont(ofSize: 13)
    static let timeFont = NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .regular)

    override func mouseDown(with event: NSEvent) {
        guard let editor else { return }
        let point = convert(event.locationInWindow, from: nil)
        let r = editor.rows
        // Clicking the 16 pt icon column (x = 20..44) activates the row beside it.
        if point.x >= PlannerBlockEditor.pad - 4, point.x < PlannerBlockEditor.textX {
            if point.y >= r.addTask, point.y < r.addTask + 28 { editor.toggleTaskPicker(); return }
            for entry in r.details where point.y >= entry.y && point.y < entry.y + 28 {
                entry.button.performClick(nil); return
            }
            if editor.showsNotes, point.y >= r.notes, point.y < r.notes + r.notesHeight {
                editor.window?.makeFirstResponder(editor.notes); return
            }
        }
        super.mouseDown(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let editor else { return }
        let draft = editor.draft, rows = editor.rows, calendar = editor.calendar, pad = PlannerBlockEditor.pad
        if !editor.inSheet { EditorTokens.drawCard(bounds.insetBy(dx: 0.5, dy: 0.5)) }

        // Time & day row (replaced in-place when exact fields are open).
        if editor.whenOpen || editor.spansDays {
            if !draft.allDay, !editor.spansDays {
                BlockText.draw("–", at: NSPoint(x: editor.start.frame.maxX + 6, y: editor.end.frame.minY + 4), font: Self.body, color: EditorTokens.muted)
            }
        } else {
            let time = draft.allDay ? "Todo el día" : "\(PlannerText.clock(draft.start, calendar))–\(PlannerText.clock(draft.end, calendar))"
            BlockText.draw(time, at: NSPoint(x: pad, y: rows.when + 5), font: Self.timeFont, color: EditorTokens.ink)
            let dayX = pad + PlannerText.width(time, Self.timeFont) + 10
            let day = BlockSheet.dayText(draft.start, calendar)
            BlockText.draw(day, at: NSPoint(x: dayX, y: rows.when + 6), font: Self.body, color: EditorTokens.muted)
        }

        // «＋» icon for «Añadir tarea» at x = 20 (16 pt).
        ThemeIcon.plus.draw(in: NSRect(x: pad, y: rows.addTask + 6, width: 16, height: 16), color: EditorTokens.muted)

        // Detail row icons at x = 20 (16 pt).
        for entry in rows.details {
            let iconRect = NSRect(x: pad, y: entry.y + 6, width: 16, height: 16)
            switch entry.kind {
            case .destination:
                let color = PlannerBlockEditor.destination(draft.destination).color
                color.setFill(); NSBezierPath(ovalIn: NSRect(x: iconRect.midX - 4, y: iconRect.midY - 4, width: 8, height: 8)).fill()
            case .repeats:
                ThemeIcon.repeats.draw(in: iconRect, color: EditorTokens.muted)
            case .reminder:
                ThemeIcon.bell.draw(in: iconRect, color: EditorTokens.muted)
            case .calendar:
                let color = draft.calendar?.color ?? Theme.accent
                color.setFill(); NSBezierPath(ovalIn: NSRect(x: iconRect.midX - 4, y: iconRect.midY - 4, width: 8, height: 8)).fill()
            case .deep:
                ThemeIcon.layers.draw(in: iconRect, color: EditorTokens.muted)
            case .meet:
                ThemeIcon.video.draw(in: iconRect, color: Theme.meet)
            }
        }

        // Description icon and quiet placeholder (no box).
        if editor.showsNotes {
            ThemeIcon.alignLeft.draw(in: NSRect(x: pad, y: rows.notes + 6, width: 16, height: 16), color: EditorTokens.muted)
            let typing = editor.window?.firstResponder === editor.notes
            if editor.notes.string.isEmpty && !typing {
                BlockText.draw("Descripción", at: NSPoint(x: PlannerBlockEditor.textX, y: rows.notes + 5), font: Self.body, color: EditorTokens.faint)
            }
        }

        let right = bounds.width - pad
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

/// «Repetición personalizada»: every N days/weeks/months/years, the week days, and the end (never, a date, N times),
/// with the last occurrence worded under it.
final class PlannerRepeatPanel: NSView {
    static let size = NSSize(width: 340, height: 302)
    /// Not in a popover: it draws its own ground.
    var floats = true { didSet { needsDisplay = true } }
    var rule: PlannerRepeat
    let start: Date, calendar: Calendar
    var onDone: (PlannerRepeat) -> Void = { _ in }, onCancel: () -> Void = {}
    lazy var interval = BlockInput("\(rule.interval)", centered: true, label: "Cada cuántos")
    lazy var unit = BlockButton("", style: .chip(false), label: "Unidad") { [weak self] in self?.chooseUnit() }
    var days: [BlockButton] = []
    lazy var never = BlockButton("Nunca", style: .radio(false)) { [weak self] in self?.rule.end = .never; self?.refresh() }
    lazy var onDate = BlockButton("El", style: .radio(false)) { [weak self] in self?.endOnDate() }
    lazy var afterCount = BlockButton("Después de", style: .radio(false)) { [weak self] in self?.endAfterCount() }
    lazy var until = BlockDate(.yearMonthDay, calendar: calendar, label: "Fecha final")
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
        until.minDate = start
        until.onChange = { [weak self] in
            guard let self else { return }
            self.rule.end = .until(self.calendar.date(bySettingHour: 23, minute: 59, second: 59, of: self.until.dateValue)!); self.refresh(fields: false)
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
            if case let .until(date) = rule.end { until.dateValue = date } else { until.dateValue = calendar.date(byAdding: .month, value: 2, to: start)! }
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
        for (index, button) in days.enumerated() { button.frame = NSRect(x: 86 + CGFloat(index) * 33, y: 88, width: 28, height: 28) }
        never.frame = NSRect(x: 85.5, y: 131, width: never.fittingWidth, height: 20)
        onDate.frame = NSRect(x: 85.5, y: 156, width: onDate.fittingWidth, height: 20)
        until.frame = NSRect(x: onDate.frame.maxX + 6, y: 152, width: until.fittingWidth, height: 28)
        afterCount.frame = NSRect(x: 85.5, y: 192, width: afterCount.fittingWidth, height: 20)
        count.frame = NSRect(x: afterCount.frame.maxX + 6, y: 188, width: 44, height: 28)
        done.frame = NSRect(x: bounds.width - 18 - done.fittingWidth, y: 258, width: done.fittingWidth, height: 28)
        cancel.frame = NSRect(x: done.frame.minX - 8 - cancel.fittingWidth, y: 258, width: cancel.fittingWidth, height: 28)
    }
    override func draw(_ dirtyRect: NSRect) {
        if floats { Theme.drawPopover(NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: 16)) }
        let label = NSFont.systemFont(ofSize: 12)
        BlockText.draw("Repetición personalizada", at: NSPoint(x: 18, y: 15), font: NSFont.systemFont(ofSize: 15, weight: .semibold), color: Theme.text)
        BlockText.draw("Cada", at: NSPoint(x: 18, y: 53), font: label, color: Theme.text2)
        if rule.frequency == .weekly { BlockText.draw("Los días", at: NSPoint(x: 18, y: 95), font: label, color: Theme.text2) }
        BlockText.draw("Termina", at: NSPoint(x: 18, y: 134), font: label, color: Theme.text2)
        BlockText.draw("veces", at: NSPoint(x: count.frame.maxX + 8, y: 194), font: NSFont.systemFont(ofSize: 13), color: Theme.text2)
        if let lastText { BlockText.draw(lastText, at: NSPoint(x: 18, y: 226), font: label, color: Theme.text2) }
    }
}
