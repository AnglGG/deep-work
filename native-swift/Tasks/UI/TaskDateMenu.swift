import AppKit

/// Changing a task's day: Hoy, Mañana, Viernes, Lunes, another one or none. The same choices serve the click on a date, the
/// row's menu, its keys, VoiceOver and the editor.
enum TaskDateMenu {
    struct Choice: Equatable {
        var title: String
        /// «mar 10 nov», in grey.
        var detail: String?
        /// nil: no date.
        var date: String?
    }

    /// Why a task's date cannot change here; nil when it can.
    static func refusal(_ item: TaskItem, keepsDates: Bool) -> String? {
        let origin = TaskText.origin(item.origin)
        if !keepsDates { return origin + " no guarda fechas: elige su propiedad de fecha en Ajustes" }
        if item.repeats != nil, item.origin == .todoist { return "Se repite: cambia su fecha en Todoist" }
        return nil
    }

    static func choices(_ due: TaskDue?, repeats: Bool, today: Date, calendar: Calendar) -> [Choice] {
        let weekday = calendar.component(.weekday, from: today)
        func ahead(_ target: Int) -> Int { let days = (target - weekday + 7) % 7; return days == 0 ? 7 : days }
        var result: [Choice] = []
        for (title, days) in [("Hoy", 0), ("Mañana", 1), ("Viernes", ahead(6)), ("Lunes", ahead(2))] {
            let date = TaskText.dayKey(TaskText.shift(today, days, calendar), calendar)
            // On a Thursday «Viernes» is already «Mañana».
            if result.contains(where: { $0.date == date }) { continue }
            let name = String((TaskText.weekday(date, calendar) ?? "").prefix(3))
            let parts = date.split(separator: "-").compactMap { Int($0) }
            result.append(Choice(title: title, detail: "\(name) \(parts[2]) \(TaskText.months[parts[1] - 1])", date: date))
        }
        return result + (due == nil || repeats ? [] : [Choice(title: "Quitar fecha", date: nil)])
    }

    /// The writes for a new day: it leaves «Algún día» or «Esperando» first (in Notion both live in one status), and keeps its
    /// hour unless that hour has already passed today.
    static func changes(_ item: TaskItem, to date: String?, now: Date, calendar: Calendar) -> [TaskChange] {
        var due = date.map { TaskDue(date: $0, time: item.due?.time) }
        if let time = due?.time, date == TaskText.dayKey(now, calendar) {
            let clock = calendar.dateComponents([.hour, .minute], from: now)
            if time <= String(format: "%02d:%02d", clock.hour!, clock.minute!) { due?.time = nil }
        }
        guard due != item.due else { return [] }
        return (date == nil ? [] : TaskActions.leavingBuckets(item)) + [.setDue(due)]
    }

    /// `other` opens the calendar.
    static func items(_ item: TaskItem, due: TaskDue?, refusal: String?, today: Date, calendar: Calendar, choose: @escaping (String?) -> Void,
                      other: @escaping () -> Void) -> [NSMenuItem] {
        if let refusal {
            let line = NSMenuItem(title: refusal, action: nil, keyEquivalent: ""); line.isEnabled = false
            return [line]
        }
        var rows = choices(due, repeats: item.repeats != nil, today: today, calendar: calendar).map { choice -> NSMenuItem in
            let row = TaskMenuAction(title: choice.title, keyEquivalent: "") { choose(choice.date) }
            if let detail = choice.detail { row.badge = NSMenuItemBadge(string: detail) }
            if choice.date == due?.date, choice.date != nil { row.state = .on }
            return row
        }
        rows.insert(TaskMenuAction(title: "Elegir día…", keyEquivalent: "", run: other), at: rows.count - (rows.last?.title == "Quitar fecha" ? 1 : 0))
        return rows
    }
    static func menu(_ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title: "Fecha"); menu.autoenablesItems = false
        items.forEach(menu.addItem)
        return menu
    }
}

/// «Elegir día…»: a month to click on; with the keyboard, the arrows and ↵.
final class TaskDayPicker: NSViewController {
    let picker = NSDatePicker()
    private let choose: (Date) -> Void
    init(date: Date, calendar: Calendar, choose: @escaping (Date) -> Void) {
        self.choose = choose
        super.init(nibName: nil, bundle: nil)
        picker.datePickerStyle = .clockAndCalendar; picker.datePickerElements = .yearMonthDay; picker.calendar = calendar; picker.timeZone = calendar.timeZone
        picker.locale = Locale(identifier: "es_ES"); picker.dateValue = date; picker.isBordered = false; picker.drawsBackground = false
        picker.target = self; picker.action = #selector(clicked); picker.setAccessibilityLabel("Día")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func loadView() {
        let save = SystemButton("Guardar") { [weak self] in self?.commit() }.prominent()
        picker.sizeToFit()
        let width = picker.frame.width + 24, size = save.intrinsicContentSize
        view = NSView(frame: NSRect(x: 0, y: 0, width: width, height: picker.frame.height + size.height + 34))
        save.frame = NSRect(x: width - size.width - 12, y: 12, width: size.width, height: size.height)
        picker.frame.origin = NSPoint(x: 12, y: save.frame.maxY + 10)
        view.addSubview(picker); view.addSubview(save); picker.nextKeyView = save
    }
    func commit() { choose(picker.dateValue) }
    /// A click on a day chooses it; the arrows only move.
    @objc private func clicked() { if [.leftMouseUp, .leftMouseDown].contains(NSApp.currentEvent?.type) { commit() } }
    override func keyDown(with event: NSEvent) { [36, 76].contains(event.keyCode) ? commit() : super.keyDown(with: event) }

    static func show(from view: NSView, rect: NSRect, date: String?, today: Date, calendar: Calendar, choose: @escaping (String) -> Void) {
        let popover = NSPopover(); popover.behavior = .transient
        let parts = (date ?? TaskText.dayKey(today, calendar)).split(separator: "-").compactMap { Int($0) }
        let start = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) ?? today
        popover.contentViewController = TaskDayPicker(date: start, calendar: calendar) { [weak popover] in popover?.close(); choose(TaskText.dayKey($0, calendar)) }
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
    }
}
