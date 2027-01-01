import AppKit

/// What a row offers from its «⋯» menu, its right click and its keys: its date, back to «Sin fecha»,
/// to «Algún día» or «Esperando a alguien», change its priority, edit it or delete it. Each one becomes the origin changes the
/// composition writes as one unit (one undo).
enum TaskAction: Equatable {
    case plan, date, doing, next, inbox, someday, waiting, edit, delete
    /// 1 (most urgent) … 4 (none), keys 1–4.
    case priority(Int)

    /// Menu title and the key that runs it on a focused row.
    var title: String {
        switch self {
        case .plan: "Planificar…"
        case .date: "Fecha"
        case .doing: "En curso"
        case .next: "Siguiente"
        case .inbox: "Sin fecha"
        case .someday: "Algún día"
        case .waiting: "Esperando a alguien"
        case .edit: "Editar"
        case .delete: "Eliminar"
        case let .priority(value): value == 4 ? "Sin prioridad" : "Prioridad \(value)"
        }
    }
    var key: String {
        switch self {
        case .plan: "p"
        case .date: "f"
        case .doing: "c"
        case .next: "s"
        case .inbox: "b"
        case .someday: "a"
        case .waiting: "w"
        case .edit: "e"
        case .delete: "\u{8}"
        case let .priority(value): "\(value)"
        }
    }
}

enum TaskActions {
    /// The actions that change something for `item`, in menu order; a done task can only be edited or deleted.
    static func available(_ item: TaskItem) -> [TaskAction] {
        guard !item.completed else { return [.edit, .delete] }
        let day = item.due?.date
        let someday = item.labels.contains(TaskLabels.someday), waiting = item.labels.contains(TaskLabels.waiting)
        var actions: [TaskAction] = [.date]
        if day != nil || someday || waiting { actions.append(.inbox) }
        if !someday { actions.append(.someday) }
        if !waiting { actions.append(.waiting) }
        actions += (1...4).filter { $0 != item.priority }.map(TaskAction.priority)
        return actions + [.edit, .delete]
    }

    /// Removes Algún día / Esperando, before a day is set (in Notion both live in the one status).
    static func leavingBuckets(_ item: TaskItem) -> [TaskChange] {
        [TaskLabels.waiting, TaskLabels.someday].filter(item.labels.contains).map { .setLabel($0, add: false) }
    }

    /// The writes of `action`; nil for the ones that open the editor (`edit`). Labels leave before the
    /// new one arrives: in Notion both live in one status, and the last write must be the one that stays.
    static func changes(_ action: TaskAction, _ item: TaskItem) -> [TaskChange]? {
        func leaving(_ keep: String? = nil) -> [TaskChange] { leavingBuckets(item).filter { $0 != .setLabel(keep ?? "", add: false) } }
        func bucket(_ label: String) -> [TaskChange] {
            leaving(label) + (item.due == nil ? [] : [.setDue(nil)]) + [.setLabel(label, add: true)]
        }
        switch action {
        case .inbox: return leaving() + (item.due == nil ? [] : [.setDue(nil)])
        case .someday: return bucket(TaskLabels.someday)
        case .waiting: return bucket(TaskLabels.waiting)
        case .delete: return [.delete]
        case let .priority(value): return [.setPriority(value)]
        case .plan, .date, .edit, .doing, .next: return nil
        }
    }

    /// The row's key for an action (plain letters and ⌫/⌦ on a focused row, never while it is being edited).
    static func action(forKey characters: String, keyCode: UInt16) -> TaskAction? {
        if keyCode == 51 || keyCode == 117 { return .delete }
        switch characters.lowercased() {
        case "p": return .plan
        case "f": return .date
        case "c": return .doing
        case "s": return .next
        case "b": return .inbox
        case "a": return .someday
        case "w": return .waiting
        case "e": return .edit
        case "1", "2", "3", "4": return .priority(Int(characters)!)
        default: return nil
        }
    }

    /// The menu of a row: when, then its buckets, then «Prioridad» (a submenu, the current one ticked),
    /// then edit and delete.
    static func menu(_ actions: [TaskAction], run: @escaping (TaskAction) -> Void) -> NSMenu {
        let menu = NSMenu(title: "Tarea")
        menu.autoenablesItems = false
        var previousGroup: Int?
        let priorities = actions.compactMap { if case let .priority(value) = $0 { value } else { nil } }
        for action in actions {
            let group: Int = switch action {
            case .plan, .date: 0
            case .doing, .next, .inbox, .someday, .waiting: 1
            case .priority: 2
            case .edit, .delete: 3
            }
            if let previousGroup, previousGroup != group { menu.addItem(.separator()) }
            previousGroup = group
            if case .priority = action {
                guard action == .priority(priorities[0]) else { continue }
                menu.addItem(priorityMenu(offered: priorities, run: run))
                continue
            }
            let item = TaskMenuAction(title: action.title, keyEquivalent: action.key) { run(action) }
            item.keyEquivalentModifierMask = []
            menu.addItem(item)
        }
        return menu
    }
}

extension TaskActions {
    /// «Prioridad ▸ Prioridad 1 · 2 · 3 · Sin prioridad»: the one the task has is ticked and does nothing.
    static func priorityMenu(offered: [Int], run: @escaping (TaskAction) -> Void) -> NSMenuItem {
        let parent = NSMenuItem(title: "Prioridad", action: nil, keyEquivalent: "")
        parent.keyEquivalentModifierMask = []
        let submenu = NSMenu(title: "Prioridad")
        submenu.autoenablesItems = false
        for value in 1...4 {
            let action = TaskAction.priority(value)
            let item = TaskMenuAction(title: action.title, keyEquivalent: action.key) { run(action) }
            item.keyEquivalentModifierMask = []
            if !offered.contains(value) { item.state = .on; item.isEnabled = false }
            submenu.addItem(item)
        }
        parent.submenu = submenu
        return parent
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
    @objc func runAction() { run() }
}
