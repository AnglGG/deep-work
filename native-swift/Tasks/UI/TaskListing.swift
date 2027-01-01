import Foundation

struct TaskSection: Equatable {
    /// `offer`: nothing of his is left, and the first of nobody's follow; `backlog`: the folded rest of those. `later`: one of the three
    /// under «Más tarde» (`parked`, its heading).
    enum Kind: Equatable { case suggestion, running, pending, parked, later, done, offer, backlog }
    var kind: Kind
    var title: String?
    var items: [TaskItem]
    /// Under the title, for one that says something rather than names a group.
    var detail: String?
    var bucket: TaskBucket?
}

/// The list, top to bottom: the suggestion while filling a gap, «En curso» (the block in progress and what was started), «Siguiente»
/// (what can be done now), «Más tarde» (folded: waiting, with a day, someday) and today's done ones. In each, by priority and on the same
/// one by day. On the board the same groups stand side by side, without the done ones, and empty ones stay: they are places to drop on.
/// Placing a task in a planned block keeps it where it is until completed. A subtask whose parent is listed goes inside the parent's
/// row; yearly reminders are memos.
struct TaskListing {
    static let noneTitle = "Sin prioridad", parkedTitle = "Más tarde"
    static let titles: [TaskBucket: String] = [.doing: "En curso", .next: "Siguiente", .waiting: "Esperando", .dated: "Con fecha", .someday: "Algún día"]
    static let priorityTitles: [(level: Int, title: String)] = [(1, "P1"), (2, "P2"), (3, "P3"), (4, noneTitle)]
    var sections: [TaskSection] = []
    var children: [String: [TaskItem]] = [:]
    /// Where each open task of his stands.
    var buckets: [String: TaskBucket] = [:]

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
        guard sections.allSatisfy({ [.parked, .later, .done].contains($0.kind) || $0.items.isEmpty }) else { return }
        let ready = TaskOrder.byPriority(free.filter { !Self.inBacklog($0) }, first: first)
        guard !ready.isEmpty else { return }
        let offer = TaskSection(kind: .offer, title: "No te queda nada", items: Array(ready.prefix(Self.offered)), detail: "Puedes coger una de estas.")
        // On the board, in the column of the next ones.
        sections.insert(offer, at: sections.firstIndex { $0.bucket == .next }.map { $0 + 1 } ?? 0)
    }
    /// `filling`: only what can be done now, with `suggestion` first and not repeated.
    init(items: [TaskItem], today: Date, calendar: Calendar, context: TaskColumnContext, parkedOpen: Bool, filling: Bool = false, board: Bool = false,
         suggestion: String? = nil, first: (TaskItem) -> Bool) {
        let ids = Set(items.map(\.id)), key = TaskText.dayKey(today, calendar)
        var roots: [TaskItem] = [], seen = Set<String>()
        for item in items where item.repeats != TaskRepeat.yearly {
            if let parent = item.parentID, ids.contains(parent) { children[parent, default: []].append(item) } else { roots.append(item) }
        }
        let byID = Dictionary(roots.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let running = ((context.activeID.map { [$0] } ?? []) + context.running).compactMap { id -> TaskItem? in
            guard let item = byID[id], !item.completed, seen.insert(id).inserted else { return nil }
            return item
        }
        // Gestor's day list brings its parked tasks back to the list; one of it not loaded yet shows dimmed.
        let listed = Set(context.today?.order ?? []), missing = (context.today?.missing ?? []).filter { byID[$0.id] == nil }
        var groups: [TaskBucket: [TaskItem]] = [:]
        for item in roots where !item.completed && !seen.contains(item.id) {
            var bucket = TaskBucket.of(item, placed: context.placed[item.id], started: context.started.contains(item.id), today: key)
            if listed.contains(item.id), [.waiting, .someday].contains(bucket) { bucket = .next }
            buckets[item.id] = bucket
            if item.id != suggestion { groups[bucket, default: []].append(item) }
        }
        for item in running { buckets[item.id] = .doing }
        groups[.next, default: []] += missing
        func group(_ bucket: TaskBucket) -> [TaskItem] { TaskOrder.byPriority(groups[bucket] ?? [], first: first) }
        func add(_ kind: TaskSection.Kind, _ title: String?, _ items: [TaskItem], _ bucket: TaskBucket? = nil) {
            if !items.isEmpty || board { sections.append(TaskSection(kind: kind, title: title, items: items, bucket: bucket)) }
        }
        let later = TaskBucket.later.map { ($0, group($0)) }
        if board {
            add(.pending, Self.titles[.next], group(.next), .next)
            add(.running, Self.titles[.doing], running + group(.doing), .doing)
            add(.parked, Self.parkedTitle, [])
            for (bucket, items) in later { add(.later, Self.titles[bucket], items, bucket) }
            return
        }
        if let suggestion { add(.suggestion, nil, roots.filter { $0.id == suggestion && !$0.completed && !seen.contains($0.id) }) }
        if filling { add(.pending, nil, TaskOrder.byPriority((groups[.doing] ?? []) + (groups[.next] ?? []), first: first)) }
        else {
            add(.running, Self.titles[.doing], running + group(.doing), .doing)
            add(.pending, Self.titles[.next], group(.next), .next)
        }
        let count = later.reduce(0) { $0 + $1.1.count }
        if count > 0 {
            sections.append(TaskSection(kind: .parked, title: "\(Self.parkedTitle) · \(count)" + (parkedOpen ? " ▾" : " ▸"), items: []))
            if parkedOpen { for (bucket, items) in later { add(.later, Self.titles[bucket], items, bucket) } }
        }
        let done = roots.filter { $0.completed && $0.due?.date == key }
        if !filling { add(.done, "Hecho · \(done.count)", done) }
    }
}
