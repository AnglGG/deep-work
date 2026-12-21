import AppKit

struct TaskSection: Equatable {
    /// Where a section stands in the list: «Agrupar por proyecto» regroups only the `.pending` ones and keeps the rest
    /// («En curso» first, «Más adelante» and «Hecho» last) as they are.
    enum Kind: Equatable { case running, pending, later, done }
    var title: String?
    var items: [TaskItem]
    /// «Agrupar por proyecto»: the group's project, drawn as a logo before the title.
    var project: TaskProject? = nil
    /// «P1 · 2»: the title is drawn in the priority colour.
    var urgent = false
    var kind: Kind = .pending
}

/// Sections of each tab, built on `TaskGroups`. A subtask whose parent is also
/// listed goes inside the parent's row.
struct TaskListing {
    static let todayTitle = "Hoy"
    var sections: [TaskSection]
    var children: [String: [TaskItem]]
    let today: Date, calendar: Calendar

    init(tab: TaskTab, items: [TaskItem], today: Date, calendar: Calendar, context: TaskColumnContext = TaskColumnContext(),
         first: (TaskItem) -> Bool = { _ in false }) {
        self.today = today; self.calendar = calendar
        let ids = Set(items.map(\.id))
        // «Hoy» (Ahora only): the list's tasks stand on their own, in its order, and leave the other sections.
        let listed = tab == .now ? context.today : nil
        let inToday = Set(listed?.order ?? [])
        var children: [String: [TaskItem]] = [:]
        var roots: [TaskItem] = [], todayItems: [String: TaskItem] = [:]
        for item in items {
            if inToday.contains(item.id) { todayItems[item.id] = item; continue }
            if tab == .now, item.id == context.activeID, !item.completed { roots.append(item); continue }
            if let parent = item.parentID, ids.contains(parent) { children[parent, default: []].append(item) } else { roots.append(item) }
        }
        self.children = children
        func section(_ title: String?, _ items: [TaskItem], ordered: Bool = true, kind: TaskSection.Kind = .pending) -> TaskSection? {
            items.isEmpty ? nil : TaskSection(title: title, items: ordered ? Self.ordered(items, first: first) : items, kind: kind)
        }
        let groups = TaskGroups.groups(for: today, items: roots, calendar: calendar)
        switch tab {
        case .now:
            let open = groups.today.filter { !$0.completed }
            var done = groups.today.filter(\.completed)
            var today: [TaskItem] = []
            if let listed {
                let missing = Dictionary(listed.missing.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                for id in listed.order {
                    if var item = todayItems[id] {
                        if item.completed { done.append(item); continue }
                        if let minutes = listed.estimates[id] { item.estimateMinutes = minutes }
                        today.append(item)
                    } else if let placeholder = missing[id] { today.append(placeholder) }
                }
            }
            let now = roots.filter { $0.id == context.activeID && !$0.completed }
            let overdue = groups.overdue.filter { $0.id != context.activeID }
            sections = Self.todayByPriority(today) + [
                        section("Atrasadas · \(overdue.count)", overdue),
                        section("En curso", now, kind: .running), section("Después", open.filter { $0.id != context.activeID }),
                        section("Hecho · \(done.count)", done, kind: .done)].compactMap { $0 }
        case .inbox:
            sections = [section(nil, groups.inbox)].compactMap { $0 }
        case .later:
            sections = [section("Mañana", groups.tomorrow), section("Más adelante", groups.later),
                        section("Esperando a alguien", groups.waiting), section("Algún día", groups.someday)].compactMap { $0 }
        case .all:
            let now = groups.overdue + groups.today.filter { !$0.completed }
            let later = Self.ordered(groups.tomorrow + groups.later, first: first) + groups.waiting + groups.someday
            sections = [section("Ahora · \(now.count)", now), section("Bandeja · \(groups.inbox.count)", groups.inbox),
                        section("Todavía no · \(later.count)", later, ordered: false)].compactMap { $0 }
        }
    }

    /// Bandeja única: what there is to do, by priority. «En curso» (the tasks of the block in progress) on top; then the
    /// open tasks of today, overdue and undated, grouped «P1» «P2» «P3» «Sin prioridad» (dated before undated, overdue
    /// first); then «Más adelante · N» (later days, waiting, someday), folded while `laterOpen` is false; then today's
    /// done ones. A task waiting in a block that has not ended (`context.planned`) is in the calendar, not here: it comes
    /// back by itself when its block ends undone. No tabs.
    static let laterTitle = "Más adelante", runningTitle = "En curso"
    static func unified(items: [TaskItem], today: Date, calendar: Calendar, context: TaskColumnContext, laterOpen: Bool,
                        first: @escaping (TaskItem) -> Bool) -> TaskListing {
        var listing = TaskListing(tab: .all, items: items, today: today, calendar: calendar, first: first)
        let ids = Set(items.map(\.id))
        let roots = items.filter { !($0.parentID.map(ids.contains) ?? false) }
        let groups = TaskGroups.groups(for: today, items: roots, calendar: calendar)
        let running = context.running + (context.activeID.map { [$0] } ?? [])
        let byID = Dictionary(roots.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>()
        let current = running.compactMap { id -> TaskItem? in
            guard seen.insert(id).inserted, let item = byID[id], !item.completed else { return nil }
            return item
        }
        let away = Set(current.map(\.id)).union(context.planned)
        // Gestor's day list counts as today whatever date a task carries; a task of it not loaded yet shows dimmed.
        let listedToday = Set(context.today?.order ?? [])
        let proposed = (groups.tomorrow + groups.later + groups.waiting + groups.someday).filter { listedToday.contains($0.id) }
        let missing = (context.today?.missing ?? []).filter { !byID.keys.contains($0.id) }
        let open = (groups.overdue + groups.today.filter { !$0.completed } + groups.inbox + proposed + missing).filter { !away.contains($0.id) }
        var sections: [TaskSection] = []
        if !current.isEmpty {
            sections.append(TaskSection(title: runningTitle + (context.runningLabel.map { " · " + $0 } ?? ""), items: current, kind: .running))
        }
        sections += byPriority(open, first: first)
        let coming = (groups.tomorrow + groups.later + groups.waiting + groups.someday).filter { !away.contains($0.id) && !listedToday.contains($0.id) }
        if !coming.isEmpty {
            sections.append(TaskSection(title: "\(laterTitle) · \(coming.count)" + (laterOpen ? " ▾" : " ▸"),
                                        items: laterOpen ? ordered(coming, first: first) : [], kind: .later))
        }
        let done = groups.today.filter(\.completed)
        if !done.isEmpty { sections.append(TaskSection(title: "Hecho · \(done.count)", items: done, kind: .done)) }
        listing.sections = sections
        return listing
    }

    /// «P1 · 2» (in the priority colour), «P2 · 4», «P3 · 1», «Sin prioridad · 9»; a list where every task is without
    /// priority is one «Por hacer · N». In each: dated before undated (overdue first, then by time), the projects listed
    /// first, then the origin's order.
    static func byPriority(_ items: [TaskItem], first: (TaskItem) -> Bool) -> [TaskSection] {
        let level = priorityLevel
        let sorted = items.enumerated().sorted { a, b in
            let (x, y) = (a.element, b.element)
            if (x.due == nil) != (y.due == nil) { return x.due != nil }
            let (dx, dy) = (x.due?.date ?? "", y.due?.date ?? ""), (tx, ty) = (x.due?.time ?? "99", y.due?.time ?? "99")
            if dx != dy { return dx < dy }
            if tx != ty { return tx < ty }
            let (fx, fy) = (first(x), first(y))
            if fx != fy { return fx }
            return a.offset < b.offset
        }.map(\.element)
        let levels = Set(sorted.map(level)).sorted()
        if levels == [4] { return [TaskSection(title: "Por hacer · \(sorted.count)", items: sorted)] }
        return levels.map { value in
            let part = sorted.filter { level($0) == value }
            return TaskSection(title: (value == 4 ? "Sin prioridad" : "P\(value)") + " · \(part.count)", items: part, urgent: value == 1)
        }
    }
    /// 1–3 for P1–P3, 4 for a task without priority.
    static func priorityLevel(_ item: TaskItem) -> Int { (1...3).contains(item.priority) ? item.priority : 4 }
    static func isLater(_ section: TaskSection) -> Bool { section.title?.hasPrefix(laterTitle + " · ") == true }

    /// The window and the notch put the same single running row at the top (the bandeja única already has «En curso»).
    mutating func pinActive(_ id: String?) {
        guard let id, sections.first?.title?.hasPrefix(Self.runningTitle) != true else { return }
        for index in sections.indices {
            guard let at = sections[index].items.firstIndex(where: { $0.id == id && !$0.completed }) else { continue }
            let active = sections[index].items.remove(at: at)
            if sections[index].items.isEmpty { sections.remove(at: index) }
            sections.insert(TaskSection(title: "En marcha", items: [active]), at: 0)
            return
        }
    }

    /// «Hoy» split by priority, each part in the list's order: «Hoy · P1» (in colour), «Hoy · P2», «Hoy · P3» and
    /// «Hoy · Sin prioridad». A list whose tasks all share one priority stays a single «Hoy».
    static func todayByPriority(_ items: [TaskItem]) -> [TaskSection] {
        let level = priorityLevel
        let levels = Set(items.map(level))
        guard levels.count > 1 else { return items.isEmpty ? [] : [TaskSection(title: todayTitle, items: items, urgent: levels == [1])] }
        return levels.sorted().map { value in
            TaskSection(title: todayTitle + " · " + (value == 4 ? "Sin prioridad" : "P\(value)"),
                        items: items.filter { level($0) == value }, urgent: value == 1)
        }
    }

    /// Whether a section is one of «Hoy»'s.
    static func isToday(_ section: TaskSection) -> Bool {
        section.title == todayTitle || section.title?.hasPrefix(todayTitle + " · ") == true
    }

    /// The day a dated task is listed under on `tab`: today on Ahora, tomorrow under «Mañana»; nil where rows
    /// carry their own day (the rest of Todavía no, Todo, Bandeja).
    func listedDay(_ item: TaskItem, tab: TaskTab) -> String? {
        switch tab {
        case .now: TaskText.dayKey(today, calendar)
        case .later: item.due?.date == TaskText.dayKey(TaskText.shift(today, 1, calendar), calendar) ? item.due?.date : nil
        case .inbox, .all: nil
        }
    }

    /// «Agrupar por proyecto»: only the pending tasks (the priority sections) are regrouped, one section per project in
    /// the list's order and then «Sin proyecto», each by priority and then the order they had. «En curso» stays first,
    /// «Más adelante» (folded or not, so its control stays) and «Hecho» stay last, exactly as without grouping.
    func grouped(by projects: TaskProjects) -> [TaskSection] {
        let listed = sections.filter { $0.kind == .pending }.flatMap(\.items).enumerated().sorted {
            (Self.priorityLevel($0.element), $0.offset) < (Self.priorityLevel($1.element), $1.offset)
        }.map(\.element)
        var groups = sections.filter { $0.kind == .running }
        groups += projects.list.compactMap { project in
            let items = listed.filter { projects.of[$0.id] == project.name }
            return items.isEmpty ? nil : TaskSection(title: "\(project.name) · \(items.count)", items: items, project: project)
        }
        let known = Set(projects.list.map(\.name))
        let loose = listed.filter { projects.of[$0.id].map { !known.contains($0) } ?? true }
        if !loose.isEmpty { groups.append(TaskSection(title: "Sin proyecto · \(loose.count)", items: loose)) }
        return groups + sections.filter { $0.kind == .later || $0.kind == .done }
    }

    /// Open before done; timed tasks by time, then untimed; then the projects listed first (CutMax, Budky); then
    /// priority. Otherwise the origin's order.
    static func ordered(_ items: [TaskItem], first: (TaskItem) -> Bool = { _ in false }) -> [TaskItem] {
        items.enumerated().sorted { a, b in
            let (x, y) = (a.element, b.element)
            if x.completed != y.completed { return !x.completed }
            let (dx, dy) = (x.due?.date ?? "", y.due?.date ?? "")
            if dx != dy { return dx < dy }
            let (tx, ty) = (x.due?.time ?? "99", y.due?.time ?? "99")
            if tx != ty { return tx < ty }
            let (fx, fy) = (first(x), first(y))
            if fx != fy { return fx }
            if x.priority != y.priority { return x.priority < y.priority }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// One partition for the four badges. Counting never needs to sort or construct the rows.
    static func openCounts(items: [TaskItem], today: Date, calendar: Calendar) -> [TaskTab: Int] {
        let ids = Set(items.map(\.id))
        let roots = items.filter { !$0.completed && !($0.parentID.map { ids.contains($0) } ?? false) }
        let groups = TaskGroups.groups(for: today, items: roots, calendar: calendar)
        let now = groups.overdue.count + groups.today.count
        return [.now: now, .inbox: groups.inbox.count, .later: roots.count - now - groups.inbox.count, .all: roots.count]
    }

    static func openCount(_ tab: TaskTab, items: [TaskItem], today: Date, calendar: Calendar) -> Int {
        openCounts(items: items, today: today, calendar: calendar)[tab] ?? 0
    }

    /// «project · origin · time · note» («origin · list · …» without a project): the time when due on the listed day, «del jueves» when overdue, «sin hora»
    /// for an open task of today without one, the day it comes back elsewhere («vuelve el 20 nov»); the composition's note replaces the last part.
    /// `underHeader`: the row sits under its own project's header («Budgy · 2»), so the name is not repeated («Notion Budgy · …»).
    func meta(_ item: TaskItem, context: TaskColumnContext, tab: TaskTab, project: TaskProject? = nil, underHeader: Bool = false) -> [String] {
        // A task of the day's list that is not loaded: where it lives and that it is not here yet.
        if context.today?.missing.contains(where: { $0.id == item.id }) == true { return [TaskText.origin(item.origin), "sin cargar"] }
        // With a project: «Budgy · Notion Budgy · …»; without one, the origin and its list.
        // The origin drops a Notion workspace named like the project («Budgy · Notion», never «Budgy · Notion Budgy»).
        let origin = project.map { TaskText.origin(item.origin, besides: $0.name) } ?? TaskText.origin(item.origin)
        var parts = project.map { underHeader ? [origin] : [$0.name, origin] }
            ?? [TaskText.origin(item.origin), item.project].filter { !$0.isEmpty }
        guard !item.completed else { return parts }
        let todayKey = TaskText.dayKey(today, calendar)
        var note: String?
        if let due = item.due {
            if due.date < todayKey { note = TaskText.overdue(due.date, today: today, calendar: calendar) }
            else if due.date == listedDay(item, tab: tab) {
                if let time = due.time { parts.append(TaskText.clock(time)) } else if due.date == todayKey { note = "sin hora" }
            } else if due.date == todayKey {
                parts.append(due.time.map { "hoy " + TaskText.clock($0) } ?? "hoy")
            } else {
                note = "vuelve " + TaskText.returning(due.date, today: today, calendar: calendar) + (due.time.map { " a las " + TaskText.clock($0) } ?? "")
            }
        }
        if let given = context.notes[item.id] { note = given }
        if let note { parts.append(note) }
        if let postponed = TaskText.postponed(item.postponedCount) { parts.append(postponed) }
        return parts
    }
}

/// User-facing strings (es-ES, as in docs/ORGANIZER-DESIGN.md) and parsing of the inline editor.
enum TaskText {
    static let months = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sept", "oct", "nov", "dic"]

    static func isPersonal(_ workspace: String) -> Bool { workspace.isEmpty || workspace.lowercased() == "personal" }

    /// «Todoist», «Notion» (personal workspace) or «Notion Budgy».
    static func origin(_ origin: TaskOrigin) -> String {
        switch origin {
        case .todoist: "Todoist"
        case .reminders: "Recordatorios"
        case let .notion(workspace, _): isPersonal(workspace) ? "Notion" : "Notion " + workspace.prefix(1).uppercased() + workspace.dropFirst()
        }
    }

    /// The origin next to a project name: «Notion» when the Notion workspace has that same name, else `origin(_:)`.
    static func origin(_ origin: TaskOrigin, besides project: String) -> String {
        if case let .notion(workspace, _) = origin,
           workspace.trimmingCharacters(in: .whitespaces).lowercased() == project.trimmingCharacters(in: .whitespaces).lowercased() {
            return "Notion"
        }
        return self.origin(origin)
    }

    /// «15 min», «1 h», «1 h 30», «1 h 05».
    static func duration(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let (h, m) = (minutes / 60, minutes % 60)
        return m == 0 ? "\(h) h" : "\(h) h " + String(format: "%02d", m)
    }
    /// «09:30» → «9:30».
    static func clock(_ time: String) -> String { time.hasPrefix("0") && time.count == 5 ? String(time.dropFirst()) : time }
    static let weekdays = ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"]
    /// «de ayer», «del jueves» (this past week), «del 4 nov».
    static func overdue(_ key: String, today: Date, calendar: Calendar) -> String {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return "atrasada" }
        let days = calendar.dateComponents([.day], from: date, to: calendar.startOfDay(for: today)).day ?? 0
        if days == 1 { return "de ayer" }
        if days < 7 { return "del " + weekdays[calendar.component(.weekday, from: date) - 1] }
        return "del " + day(key, today: today, calendar: calendar)
    }
    /// When a later task comes back: «mañana», «el jueves» (within the coming week), «el 20 nov».
    static func returning(_ key: String, today: Date, calendar: Calendar) -> String {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return "el " + key }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: today), to: date).day ?? 0
        if days == 1 { return "mañana" }
        if (2..<7).contains(days) { return "el " + weekdays[calendar.component(.weekday, from: date) - 1] }
        return "el " + day(key, today: today, calendar: calendar)
    }
    /// Words of `text` in lines no wider than `width` (a word longer than a line is cut with «…»).
    @MainActor static func wrap(_ text: String, width: CGFloat, font: NSFont) -> [String] {
        // Every render lays every row out again; measuring a title word by word is most of that.
        let key = WrapKey(text: text, width: width, font: font.fontName, size: font.pointSize)
        if let known = wrapped[key] { return known }
        let lines = wrapLines(text, width: width, font: font)
        if wrapped.count >= 2048 { wrapped.removeAll(keepingCapacity: true) }
        wrapped[key] = lines
        return lines
    }
    private struct WrapKey: Hashable { let text: String, width: CGFloat, font: String, size: CGFloat }
    @MainActor private static var wrapped: [WrapKey: [String]] = [:]
    private static func wrapLines(_ text: String, width: CGFloat, font: NSFont) -> [String] {
        func measure(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: font]).width }
        var lines: [String] = [], current = ""
        for word in text.split(separator: " ").map(String.init) {
            let candidate = current.isEmpty ? word : current + " " + word
            if measure(candidate) <= width || current.isEmpty { current = candidate } else { lines.append(current); current = word }
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }

    static func dayKey(_ date: Date, _ calendar: Calendar) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!)
    }
    static func shift(_ date: Date, _ days: Int, _ calendar: Calendar) -> Date { calendar.date(byAdding: .day, value: days, to: date)! }

    /// «hoy», «mañana», «ayer» or «6 nov» (year added when it is not this year's).
    static func day(_ key: String, today: Date, calendar: Calendar) -> String {
        if key == dayKey(today, calendar) { return "hoy" }
        if key == dayKey(shift(today, 1, calendar), calendar) { return "mañana" }
        if key == dayKey(shift(today, -1, calendar), calendar) { return "ayer" }
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]) else { return key }
        let year = calendar.component(.year, from: today)
        return "\(parts[2]) \(months[parts[1] - 1])" + (parts[0] == year ? "" : " \(parts[0])")
    }

    /// Due text for a row; the day is left out when it is the day the row is listed under (`omitDay`).
    static func due(_ due: TaskDue?, today: Date, calendar: Calendar, omitDay: String? = nil) -> String? {
        guard let due else { return nil }
        let day = due.date == omitDay ? nil : self.day(due.date, today: today, calendar: calendar)
        let text = [day, due.time].compactMap { $0 }.joined(separator: " ")
        return text.isEmpty ? nil : text
    }

    /// The card's day: «Hoy», «Mañana», «Ayer», «Viernes 21 nov» or «Sin fecha».
    static func longDay(_ due: TaskDue?, today: Date, calendar: Calendar) -> String {
        guard let due else { return "Sin fecha" }
        let short = day(due.date, today: today, calendar: calendar)
        let parts = due.date.split(separator: "-").compactMap { Int($0) }
        guard !["hoy", "mañana", "ayer"].contains(short), parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else {
            return short.prefix(1).uppercased() + short.dropFirst()
        }
        let weekday = weekdays[calendar.component(.weekday, from: date) - 1]
        return weekday.prefix(1).uppercased() + weekday.dropFirst() + " " + short
    }

    static func priority(_ value: Int) -> String? { (1...3).contains(value) ? "P\(value)" : nil }
    static func postponed(_ count: Int) -> String? { count > 1 ? "aplazada \(count) veces" : count == 1 ? "aplazada 1 vez" : nil }
    static func subtasks(_ children: [TaskItem]) -> String {
        "\(children.filter(\.completed).count)/\(children.count) " + (children.count == 1 ? "subtarea" : "subtareas")
    }

    /// Metadata line after the origin: project, priority, postponements.
    static func details(_ item: TaskItem) -> [String] {
        [item.project.isEmpty ? nil : item.project, priority(item.priority), postponed(item.postponedCount)]
            .compactMap { $0 }
    }

    static func state(_ state: TaskRowState, origin: TaskOrigin) -> String {
        let name = self.origin(origin)
        switch state {
        case .pending: return "Pendiente de guardar en \(name)"
        case let .failed(message):
            if message.hasPrefix("No se guardó en ") || message.hasPrefix("Ya no existe en ") { return message }
            return message.isEmpty ? "No se guardó en \(name)" : "No se guardó en \(name): \(message)"
        case .conflict: return "Cambió en \(name)"
        case .undoRefused: return "No se puede deshacer: cambió en \(name)"
        }
    }

    static func accessibility(_ item: TaskItem, children: [TaskItem], state: TaskRowState?, today: Date, calendar: Calendar,
                              meta: [String] = [], active: Bool = false) -> String {
        var parts = [item.title, (meta.isEmpty ? [origin(item.origin)] + (item.project.isEmpty ? [] : [item.project]) : meta).joined(separator: ", ")]
        if active { parts.append("en curso") }
        if let due = due(item.due, today: today, calendar: calendar) { parts.append("vence " + due) }
        if (1...3).contains(item.priority) { parts.append("prioridad \(item.priority)") }
        if let postponed = postponed(item.postponedCount) { parts.append(postponed) }
        if !children.isEmpty {
            let done = children.filter(\.completed).count
            parts.append("\(children.count) " + (children.count == 1 ? "subtarea" : "subtareas") + ", \(done) " + (done == 1 ? "hecha" : "hechas"))
        }
        if item.completed { parts.append("hecha") }
        if let state { parts.append(self.state(state, origin: item.origin)) }
        return parts.joined(separator: ". ")
    }

    // MARK: Inline editor

    /// Text shown in the date field: «hoy 09:30», «mañana», «12/11», «12/11/2027».
    static func editableDue(_ due: TaskDue?, today: Date, calendar: Calendar) -> String {
        guard let due else { return "" }
        let parts = due.date.split(separator: "-").compactMap { Int($0) }
        var day: String
        switch self.day(due.date, today: today, calendar: calendar) {
        case "hoy": day = "hoy"
        case "mañana": day = "mañana"
        default:
            guard parts.count == 3 else { day = due.date; break }
            day = "\(parts[2])/\(parts[1])" + (parts[0] == calendar.component(.year, from: today) ? "" : "/\(parts[0])")
        }
        return [day, due.time].compactMap { $0 }.joined(separator: " ")
    }

    enum EditError: Error, Equatable { case title, due }
    static func message(_ error: EditError) -> String {
        switch error {
        case .title: "El título no puede quedar vacío"
        case .due: "Fecha no válida. Ejemplos: hoy 9:30, mañana, viernes 10:00, 12/11"
        }
    }

    /// Empty clears the date. A time alone keeps the current day (today when there is none).
    static func parseDue(_ text: String, current: TaskDue?, today: Date, calendar: Calendar) throws -> TaskDue? {
        let tokens = text.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        if tokens.isEmpty { return nil }
        guard tokens.count <= 2 else { throw EditError.due }
        var day: String?, time: String?
        for token in tokens {
            if let t = parseTime(token), time == nil { time = t; continue }
            guard day == nil, let d = parseDay(token, today: today, calendar: calendar) else { throw EditError.due }
            day = d
        }
        return TaskDue(date: day ?? current?.date ?? dayKey(today, calendar), time: time)
    }

    /// «9:30», «09:30», «10h», «10:30h».
    static func parseTime(_ token: String) -> String? {
        var token = token
        if token.hasSuffix("h") {
            token.removeLast()
            if let h = Int(token), (0...23).contains(h) { return String(format: "%02d:00", h) }
        }
        let parts = token.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[1].count == 2, let h = Int(parts[0]), let m = Int(parts[1]), (0...23).contains(h), (0...59).contains(m) else { return nil }
        return String(format: "%02d:%02d", h, m)
    }

    static func parseDay(_ token: String, today: Date, calendar: Calendar) -> String? {
        switch token {
        case "hoy": return dayKey(today, calendar)
        case "mañana", "manana": return dayKey(shift(today, 1, calendar), calendar)
        default: break
        }
        // A weekday is its next date, today included («viernes» on a Friday is today).
        let plain = token.folding(options: .diacriticInsensitive, locale: nil)
        if let index = weekdays.firstIndex(where: { $0.folding(options: .diacriticInsensitive, locale: nil) == plain }) {
            let ahead = (index + 1 - calendar.component(.weekday, from: today) + 7) % 7
            return dayKey(shift(today, ahead, calendar), calendar)
        }
        var y = calendar.component(.year, from: today), m = 0, d = 0
        let iso = token.split(separator: "-").compactMap { Int($0) }, slash = token.split(separator: "/").compactMap { Int($0) }
        if iso.count == 3, token.split(separator: "-").count == 3 { (y, m, d) = (iso[0], iso[1], iso[2]) }
        else if (2...3).contains(slash.count), token.split(separator: "/").count == slash.count {
            (d, m) = (slash[0], slash[1]); if slash.count == 3 { y = slash[2] < 100 ? 2000 + slash[2] : slash[2] }
        } else { return nil }
        guard let date = calendar.date(from: DateComponents(year: y, month: m, day: d)),
              calendar.component(.month, from: date) == m, calendar.component(.day, from: date) == d else { return nil }
        return dayKey(date, calendar)
    }

    /// «+ Añadir tarea»: a day and/or a time written at the end of the title become its date
    /// («Llamar al gestor viernes 10:00», «Pagar el alquiler el 1/12», «Gimnasio mañana a las 18»). A time alone
    /// keeps `base`'s day (today when there is none). Nothing is taken when it would leave the title empty.
    static func quickAdd(_ text: String, base: TaskDue?, today: Date, calendar: Calendar) -> (title: String, due: TaskDue?) {
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var day: String?, time: String?
        func lower(_ index: Int) -> String { words[index].lowercased() }
        func take(_ count: Int) { words.removeLast(count) }
        while words.count > 1 {
            let last = lower(words.count - 1)
            if time == nil, let t = parseTime(last) {
                time = t; take(1)
                // «a las 18», «a la 1»
                if words.count > 2, ["las", "la"].contains(lower(words.count - 1)), lower(words.count - 2) == "a" { take(2) }
                continue
            }
            if time == nil, let h = Int(last), (0...23).contains(h), words.count > 3,
               ["las", "la"].contains(lower(words.count - 2)), lower(words.count - 3) == "a" {
                time = String(format: "%02d:00", h); take(3); continue
            }
            if day == nil, ["mañana", "manana"].contains(last), words.count > 2, lower(words.count - 2) == "pasado" {
                day = dayKey(shift(today, 2, calendar), calendar); take(2); continue
            }
            if day == nil, let d = parseDay(last, today: today, calendar: calendar) {
                day = d; take(1)
                if words.count > 1, ["el", "este", "para"].contains(lower(words.count - 1)) { take(1) }
                continue
            }
            break
        }
        let title = words.joined(separator: " ")
        // «viernes 10:00» alone is a date, not a task called «viernes».
        let onlyDate = words.count == 1 && (parseDay(title.lowercased(), today: today, calendar: calendar) != nil || parseTime(title.lowercased()) != nil)
        guard day != nil || time != nil, !title.isEmpty, !onlyDate else {
            return (text.trimmingCharacters(in: .whitespacesAndNewlines), base)
        }
        return (title, TaskDue(date: day ?? base?.date ?? dayKey(today, calendar), time: time))
    }

    /// Only the fields that changed, in a fixed order.
    static func changes(_ item: TaskItem, title: String, due: String, today: Date, calendar: Calendar) throws -> [TaskChange] {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw EditError.title }
        let newDue = try parseDue(due, current: item.due, today: today, calendar: calendar)
        var changes: [TaskChange] = []
        if title != item.title { changes.append(.setTitle(title)) }
        if newDue != item.due { changes.append(.setDue(newDue)) }
        return changes
    }

    /// «5 h 30 planificadas», «1 h libre» and the bar's share. When what is
    /// still unplaced needs more than the free gaps, the right side says by how much («1 h de más») and the bar is full.
    static func load(_ value: TaskCapacity) -> (left: String, right: String, ratio: CGFloat, excess: Int) {
        let free = max(0, value.freeMinutes)
        if let today = value.todayMinutes.map({ max(0, $0) }) {
            // «X h en Hoy · Y h libres»: the day's list against the free gaps.
            let excess = max(0, today - free)
            return (duration(today, zero: true) + " en Hoy", freeText(free, excess: excess),
                    excess > 0 ? 1 : today + free == 0 ? 0 : CGFloat(today) / CGFloat(today + free), excess)
        }
        let planned = max(0, value.committedMinutes)
        let excess = max(0, (value.unplacedMinutes ?? 0) - free)
        let total = planned + free
        return (duration(planned, zero: true) + (value.scope.map { " de " + $0 } ?? " planificadas"), freeText(free, excess: excess),
                excess > 0 ? 1 : total == 0 ? 0 : CGFloat(planned) / CGFloat(total), excess)
    }
    static func freeText(_ free: Int, excess: Int) -> String {
        excess > 0 ? duration(excess) + " de más" : free == 0 ? "0 libre" : free == 60 ? "1 h libre" : duration(free) + " libres"
    }
    static func duration(_ minutes: Int, zero: Bool) -> String { minutes == 0 ? "0 h" : duration(minutes) }
}
