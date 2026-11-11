import AppKit

/// What a row offers from its «⋯» menu, its right click and its keys: send it to a day, back to the Bandeja,
/// to «Algún día» or «Esperando a alguien», edit it or delete it. Each one becomes the origin changes the
/// composition writes as one unit (one undo).
enum TaskAction: Equatable {
    case today, tomorrow, pickDay, inbox, someday, waiting, edit, delete

    /// Menu title and the key that runs it on a focused row.
    var title: String {
        switch self {
        case .today: "Para hoy"
        case .tomorrow: "Para mañana"
        case .pickDay: "Elegir día…"
        case .inbox: "A la bandeja (sin fecha)"
        case .someday: "Algún día"
        case .waiting: "Esperando a alguien"
        case .edit: "Editar"
        case .delete: "Eliminar"
        }
    }
    var key: String {
        switch self {
        case .today: "t"
        case .tomorrow: "m"
        case .pickDay: "d"
        case .inbox: "b"
        case .someday: "a"
        case .waiting: "w"
        case .edit: "e"
        case .delete: "\u{8}"
        }
    }
}

enum TaskActions {
    /// The actions that change something for `item`, in menu order; a done task can only be edited or deleted.
    static func available(_ item: TaskItem, today: Date, calendar: Calendar) -> [TaskAction] {
        guard !item.completed else { return [.edit, .delete] }
        let day = item.due?.date, todayKey = TaskText.dayKey(today, calendar)
        let tomorrowKey = TaskText.dayKey(TaskText.shift(today, 1, calendar), calendar)
        let someday = item.labels.contains(TaskLabels.someday), waiting = item.labels.contains(TaskLabels.waiting)
        var actions: [TaskAction] = []
        if day != todayKey || someday || waiting { actions.append(.today) }
        if day != tomorrowKey || someday || waiting { actions.append(.tomorrow) }
        actions.append(.pickDay)
        if day != nil || someday || waiting { actions.append(.inbox) }
        if !someday { actions.append(.someday) }
        if !waiting { actions.append(.waiting) }
        return actions + [.edit, .delete]
    }

    /// Removes Algún día / Esperando, before a day is set (in Notion both live in the one status).
    static func leavingBuckets(_ item: TaskItem) -> [TaskChange] {
        [TaskLabels.waiting, TaskLabels.someday].filter(item.labels.contains).map { .setLabel($0, add: false) }
    }

    /// The writes of `action`; nil for the ones that open the editor (`edit`, `pickDay`). Labels leave before the
    /// new one arrives: in Notion both live in one status, and the last write must be the one that stays.
    static func changes(_ action: TaskAction, _ item: TaskItem, today: Date, calendar: Calendar) -> [TaskChange]? {
        func leaving(_ keep: String? = nil) -> [TaskChange] { leavingBuckets(item).filter { $0 != .setLabel(keep ?? "", add: false) } }
        func day(_ offset: Int) -> [TaskChange] {
            let key = TaskText.dayKey(TaskText.shift(today, offset, calendar), calendar)
            // The time stays when only the day moves («jueves 10:00» → «hoy 10:00»).
            return leaving() + [.setDue(TaskDue(date: key, time: item.due?.time))]
        }
        func bucket(_ label: String) -> [TaskChange] {
            leaving(label) + (item.due == nil ? [] : [.setDue(nil)]) + [.setLabel(label, add: true)]
        }
        switch action {
        case .today: return day(0)
        case .tomorrow: return day(1)
        case .inbox: return leaving() + (item.due == nil ? [] : [.setDue(nil)])
        case .someday: return bucket(TaskLabels.someday)
        case .waiting: return bucket(TaskLabels.waiting)
        case .delete: return [.delete]
        case .edit, .pickDay: return nil
        }
    }

    /// The row's key for an action (plain letters and ⌫/⌦ on a focused row, never while it is being edited).
    static func action(forKey characters: String, keyCode: UInt16) -> TaskAction? {
        if keyCode == 51 || keyCode == 117 { return .delete }
        switch characters.lowercased() {
        case "t": return .today
        case "m": return .tomorrow
        case "d": return .pickDay
        case "b": return .inbox
        case "a": return .someday
        case "w": return .waiting
        case "e": return .edit
        default: return nil
        }
    }

    /// The menu of a row: days, then the Bandeja's buckets, then edit and delete.
    static func menu(_ actions: [TaskAction], run: @escaping (TaskAction) -> Void) -> NSMenu {
        let menu = NSMenu(title: "Tarea")
        menu.autoenablesItems = false
        var previousGroup: Int?
        for action in actions {
            let group: Int = switch action {
            case .today, .tomorrow, .pickDay: 0
            case .inbox, .someday, .waiting: 1
            case .edit, .delete: 2
            }
            if let previousGroup, previousGroup != group { menu.addItem(.separator()) }
            previousGroup = group
            let item = TaskMenuAction(title: action.title, keyEquivalent: action.key) { run(action) }
            item.keyEquivalentModifierMask = []
            menu.addItem(item)
        }
        return menu
    }
}

/// A menu item that runs a closure.
final class TaskMenuAction: NSMenuItem {
    private let run: () -> Void
    init(title: String, keyEquivalent: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(runAction), keyEquivalent: keyEquivalent)
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func runAction() { run() }
}
