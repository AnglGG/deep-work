import Foundation

struct TaskSection: Equatable {
    enum Kind: Equatable { case suggestion, running, pending, parked, done }
    var kind: Kind
    var title: String?
    var items: [TaskItem]
}

/// The list, top to bottom: the suggestion while filling a gap, «En curso» (the block in progress), every open task with a
/// day (overdue, today, coming), «Sin fecha», «Más adelante» (waiting or someday, folded) and today's done ones. A task
/// waiting in a block that has not ended (`context.planned`) is in the calendar, not here: it comes back by itself if its
/// block ends undone. A subtask whose parent is listed goes inside the parent's row; yearly reminders are memos.
struct TaskListing {
    static let parkedTitle = "Más adelante", runningTitle = "En curso", undatedTitle = "Sin fecha"
    var sections: [TaskSection] = []
    var children: [String: [TaskItem]] = [:]

    init() {}
    /// `filling`: only what can be done now, with `suggestion` first and not repeated.
    init(items: [TaskItem], today: Date, calendar: Calendar, context: TaskColumnContext, parkedOpen: Bool, filling: Bool = false,
         suggestion: String? = nil, first: (TaskItem) -> Bool) {
        let ids = Set(items.map(\.id)), key = TaskText.dayKey(today, calendar)
        var roots: [TaskItem] = [], seen = Set<String>()
        for item in items where item.repeats != TaskRepeat.yearly {
            if let parent = item.parentID, ids.contains(parent) { children[parent, default: []].append(item) } else { roots.append(item) }
        }
        let byID = Dictionary(roots.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let running = (context.running + (context.activeID.map { [$0] } ?? [])).compactMap { id -> TaskItem? in
            guard let item = byID[id], !item.completed, seen.insert(id).inserted else { return nil }
            return item
        }
        // Gestor's day list brings its parked tasks back to the list; one of it not loaded yet shows dimmed.
        let listed = Set(context.today?.order ?? []), missing = (context.today?.missing ?? []).filter { byID[$0.id] == nil }
        let open = roots.filter { !$0.completed && !seen.contains($0.id) && !context.planned.contains($0.id) }
        func isParked(_ item: TaskItem) -> Bool {
            item.due == nil && !listed.contains(item.id) && (item.labels.contains(TaskLabels.someday) || item.labels.contains(TaskLabels.waiting))
        }
        func add(_ kind: TaskSection.Kind, _ title: String?, _ items: [TaskItem]) { if !items.isEmpty { sections.append(TaskSection(kind: kind, title: title, items: items)) } }
        add(.suggestion, nil, open.filter { $0.id == suggestion })
        if !filling { add(.running, Self.runningTitle + (context.runningLabel.map { " · " + $0 } ?? ""), running) }
        let pending = TaskOrder.byDay((open.filter { !isParked($0) } + missing).filter { $0.id != suggestion }, first: first)
        add(.pending, running.isEmpty || filling ? nil : "Después", pending.filter { $0.due != nil })
        add(.pending, Self.undatedTitle, pending.filter { $0.due == nil })
        let parked = open.filter(isParked)
        if !parked.isEmpty {
            sections.append(TaskSection(kind: .parked, title: "\(Self.parkedTitle) · \(parked.count)" + (parkedOpen ? " ▾" : " ▸"), items: parkedOpen ? parked : []))
        }
        let done = roots.filter { $0.completed && $0.due?.date == key }
        if !filling { add(.done, "Hecho · \(done.count)", done) }
    }
}
