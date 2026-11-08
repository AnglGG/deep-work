import Foundation

struct TaskSection: Equatable {
    var title: String?
    var items: [TaskItem]
}

/// Sections of each tab, built on `TaskGroups`. A subtask whose parent is also listed goes inside the parent's row.
struct TaskListing {
    var sections: [TaskSection]
    var children: [String: [TaskItem]]

    init(tab: TaskTab, items: [TaskItem], today: Date, calendar: Calendar) {
        let ids = Set(items.map(\.id))
        var children: [String: [TaskItem]] = [:]
        var roots: [TaskItem] = []
        for item in items {
            if let parent = item.parentID, ids.contains(parent) { children[parent, default: []].append(item) } else { roots.append(item) }
        }
        self.children = children
        let groups = TaskGroups.groups(for: today, items: roots, calendar: calendar)
        func section(_ title: String?, _ items: [TaskItem]) -> TaskSection? { items.isEmpty ? nil : TaskSection(title: title, items: Self.ordered(items)) }
        switch tab {
        case .today:
            sections = [section("Atrasadas", groups.overdue), section(groups.overdue.isEmpty ? nil : "Hoy", groups.today)].compactMap { $0 }
        case .tomorrow:
            sections = [section(nil, groups.tomorrow)].compactMap { $0 }
        case .inbox:
            sections = [section(nil, groups.inbox), section("Esperando", groups.waiting), section("Algún día", groups.someday)].compactMap { $0 }
        }
    }

    /// Open before done; timed tasks by time, then untimed; then priority. Otherwise the origin's order.
    static func ordered(_ items: [TaskItem]) -> [TaskItem] {
        items.enumerated().sorted { a, b in
            let (x, y) = (a.element, b.element)
            if x.completed != y.completed { return !x.completed }
            let (dx, dy) = (x.due?.date ?? "", y.due?.date ?? "")
            if dx != dy { return dx < dy }
            let (tx, ty) = (x.due?.time ?? "99", y.due?.time ?? "99")
            if tx != ty { return tx < ty }
            if x.priority != y.priority { return x.priority < y.priority }
            return a.offset < b.offset
        }.map(\.element)
    }

    static func openCount(_ tab: TaskTab, items: [TaskItem], today: Date, calendar: Calendar) -> Int {
        TaskListing(tab: tab, items: items, today: today, calendar: calendar).sections.flatMap(\.items).filter { !$0.completed }.count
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
        case let .notion(workspace, _): isPersonal(workspace) ? "Notion" : "Notion " + workspace.prefix(1).uppercased() + workspace.dropFirst()
        }
    }

    static func duration(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let (h, m) = (minutes / 60, minutes % 60)
        return m == 0 ? "\(h) h" : "\(h) h \(m)"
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

    static func priority(_ value: Int) -> String? { (1...3).contains(value) ? "P\(value)" : nil }
    static func postponed(_ count: Int) -> String? { count > 1 ? "aplazada \(count) veces" : count == 1 ? "aplazada 1 vez" : nil }
    static func subtasks(_ children: [TaskItem]) -> String {
        "\(children.filter(\.completed).count)/\(children.count) " + (children.count == 1 ? "subtarea" : "subtareas")
    }

    /// Metadata line after the origin: project, duration, priority, postponements.
    static func details(_ item: TaskItem) -> [String] {
        [item.project.isEmpty ? nil : item.project, item.estimateMinutes.map(duration), priority(item.priority), postponed(item.postponedCount)]
            .compactMap { $0 }
    }

    static func state(_ state: TaskRowState, origin: TaskOrigin) -> String {
        let name = self.origin(origin)
        switch state {
        case .pending: return "Pendiente de guardar en \(name)"
        case let .failed(message): return message.isEmpty ? "No se guardó en \(name)" : "No se guardó en \(name): \(message)"
        case .conflict: return "Cambió en \(name)"
        case .undoRefused: return "No se puede deshacer: cambió en \(name)"
        }
    }

    static func accessibility(_ item: TaskItem, children: [TaskItem], state: TaskRowState?, today: Date, calendar: Calendar) -> String {
        var parts = [item.title, ([origin(item.origin)] + (item.project.isEmpty ? [] : [item.project])).joined(separator: ", ")]
        if let minutes = item.estimateMinutes { parts.append(duration(minutes)) }
        if let due = due(item.due, today: today, calendar: calendar) { parts.append(due) }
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

    enum EditError: Error, Equatable { case title, due, duration }
    static func message(_ error: EditError) -> String {
        switch error {
        case .title: "El título no puede quedar vacío"
        case .due: "Fecha no válida. Ejemplos: hoy 9:30, mañana, 12/11"
        case .duration: "Duración no válida. Ejemplos: 45, 1 h 30"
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

    static func parseTime(_ token: String) -> String? {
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

    /// «45», «45 min», «1 h», «1h30», «1 h 30», «1:30»; empty clears the estimate. 1–1440 minutes.
    static func parseDuration(_ text: String) throws -> Int? {
        let compact = text.lowercased().replacingOccurrences(of: " ", with: "")
        if compact.isEmpty { return nil }
        var minutes: Int?
        if let n = Int(compact.replacingOccurrences(of: "min", with: "").replacingOccurrences(of: "m", with: "")),
           !compact.contains("h"), !compact.contains(":") { minutes = n }
        else if compact.contains(":") {
            let p = compact.split(separator: ":").compactMap { Int($0) }
            if p.count == 2, (0...59).contains(p[1]) { minutes = p[0] * 60 + p[1] }
        } else if let range = compact.range(of: "h") {
            let hours = Int(compact[..<range.lowerBound])
            let rest = String(compact[range.upperBound...]).replacingOccurrences(of: "min", with: "").replacingOccurrences(of: "m", with: "")
            if let hours, rest.isEmpty || Int(rest) != nil, (Int(rest) ?? 0) < 60 { minutes = hours * 60 + (Int(rest) ?? 0) }
        }
        guard let minutes, (1...1440).contains(minutes) else { throw EditError.duration }
        return minutes
    }

    /// Only the fields that changed, in a fixed order.
    static func changes(_ item: TaskItem, title: String, due: String, duration: String, today: Date, calendar: Calendar) throws -> [TaskChange] {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw EditError.title }
        let newDue = try parseDue(due, current: item.due, today: today, calendar: calendar)
        let newEstimate = try parseDuration(duration)
        var changes: [TaskChange] = []
        if title != item.title { changes.append(.setTitle(title)) }
        if newDue != item.due { changes.append(.setDue(newDue)) }
        if newEstimate != item.estimateMinutes { changes.append(.setEstimate(newEstimate)) }
        return changes
    }

    static func capacity(_ value: TaskCapacity) -> String {
        let parts = capacityParts(value)
        return [parts.full, parts.over].compactMap { $0 }.joined(separator: " · ")
    }
    /// Header pieces: the long and short comparison, and the excess shown apart when there is one.
    static func capacityParts(_ value: TaskCapacity) -> (full: String, short: String, over: String?) {
        let (committed, free) = (duration(value.committedMinutes, zero: true), duration(value.freeMinutes, zero: true))
        let over = value.committedMinutes - value.freeMinutes
        return ("\(committed) comprometidas de \(free) libres", "\(committed) de \(free) libres", over > 0 ? "\(duration(over)) de más" : nil)
    }
    static func duration(_ minutes: Int, zero: Bool) -> String { minutes == 0 ? "0 h" : duration(minutes) }
}
