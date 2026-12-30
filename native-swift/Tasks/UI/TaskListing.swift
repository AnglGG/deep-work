import Foundation

struct TaskSection: Equatable {
    /// `offer`: nothing of his is left, and the first of nobody's follow; `backlog`: the folded rest of those.
    enum Kind: Equatable { case suggestion, running, pending, parked, done, offer, backlog }
    var kind: Kind
    var title: String?
    var items: [TaskItem]
    /// Under the title, for one that says something rather than names a group.
    var detail: String?
}

/// The list, top to bottom: the suggestion while filling a gap, «En curso» (the block in progress), every open task grouped
/// by priority («P1», «P2», «P3», «Sin prioridad»; on the same priority by day, undated last — and unheaded when only «Sin
/// prioridad» is there with nothing running), «Más adelante» (waiting or someday, folded) and today's done ones. Placing a
/// task in a planned block keeps it in the list until completed. A subtask whose parent is listed goes inside the parent's
/// row; yearly reminders are memos.
struct TaskListing {
    static let noneTitle = "Sin prioridad", parkedTitle = "Más adelante", runningTitle = "En curso"
    static let priorityTitles: [(level: Int, title: String)] = [(1, "P1"), (2, "P2"), (3, "P3"), (4, noneTitle)]
    var sections: [TaskSection] = []
    var children: [String: [TaskItem]] = [:]

    init() {}
    /// Whether it waits in its board for somebody to decide to do it.
    static func inBacklog(_ item: TaskItem) -> Bool { item.labels.contains(TaskLabels.someday) }
    /// How many of nobody's his list offers when it runs out.
    static let offered = 3
    /// «Sin asignar»: what is to be done, by priority, and the Backlog folded under it, as its board calls it.
    init(free items: [TaskItem], backlogOpen: Bool, first: (TaskItem) -> Bool) {
        func groups(_ items: [TaskItem]) -> [TaskSection] {
            let sorted = TaskOrder.byPriority(items, first: first)
            return Self.priorityTitles.map { level, title in TaskSection(kind: .pending, title: title, items: sorted.filter { TaskOrder.level($0) == level }) }.filter { !$0.items.isEmpty }
        }
        let backlog = items.filter(Self.inBacklog), ready = groups(items.filter { !Self.inBacklog($0) })
        sections = ready.isEmpty ? [TaskSection(kind: .offer, title: "Todo tiene responsable", items: [], detail: "No queda nada por hacer sin asignar.")] : ready
        if !backlog.isEmpty {
            let name = backlog.lazy.compactMap(\.status).first { !$0.isEmpty } ?? "Backlog"
            sections.append(TaskSection(kind: .backlog, title: "\(name) · \(backlog.count)" + (backlogOpen ? " ▾" : " ▸"), items: []))
            if backlogOpen { sections += groups(backlog) }
        }
    }
    /// With nothing of his left to do, the first ones of nobody's take its place.
    mutating func offer(_ free: [TaskItem], first: (TaskItem) -> Bool) {
        guard sections.allSatisfy({ [.parked, .done].contains($0.kind) }) else { return }
        let ready = TaskOrder.byPriority(free.filter { !Self.inBacklog($0) }, first: first)
        guard !ready.isEmpty else { return }
        sections.insert(TaskSection(kind: .offer, title: "No te queda nada", items: Array(ready.prefix(Self.offered)), detail: "Puedes coger una de estas."), at: 0)
    }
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
        let open = roots.filter { !$0.completed && !seen.contains($0.id) }
        func isParked(_ item: TaskItem) -> Bool {
            item.due == nil && !listed.contains(item.id) && (item.labels.contains(TaskLabels.someday) || item.labels.contains(TaskLabels.waiting))
        }
        func add(_ kind: TaskSection.Kind, _ title: String?, _ items: [TaskItem]) { if !items.isEmpty { sections.append(TaskSection(kind: kind, title: title, items: items)) } }
        add(.suggestion, nil, open.filter { $0.id == suggestion })
        if !filling { add(.running, Self.runningTitle + (context.runningLabel.map { " · " + $0 } ?? ""), running) }
        let pending = TaskOrder.byPriority((open.filter { !isParked($0) } + missing).filter { $0.id != suggestion }, first: first)
        let groups = Self.priorityTitles.map { level, title in (level, title, pending.filter { TaskOrder.level($0) == level }) }.filter { !$0.2.isEmpty }
        // The question of a gap has the top for itself, and plain unprioritized tasks alone need no heading.
        if filling || groups.count == 1 && running.isEmpty && groups[0].0 == 4 { add(.pending, nil, pending) }
        else { for (_, title, items) in groups { add(.pending, title, items) } }
        let parked = open.filter(isParked)
        if !parked.isEmpty {
            sections.append(TaskSection(kind: .parked, title: "\(Self.parkedTitle) · \(parked.count)" + (parkedOpen ? " ▾" : " ▸"), items: parkedOpen ? parked : []))
        }
        let done = roots.filter { $0.completed && $0.due?.date == key }
        if !filling { add(.done, "Hecho · \(done.count)", done) }
    }
}
