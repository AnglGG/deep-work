import AppKit
import Synchronization

/// The column's words (es-ES).
enum TaskText {
    static let months = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sept", "oct", "nov", "dic"]

    static func isPersonal(_ workspace: String) -> Bool { workspace.isEmpty || workspace.lowercased() == "personal" }

    /// «Todoist», «Notion» (personal workspace) or «Notion Bazar».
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
    /// Words of `text` in lines no wider than `width` (a word longer than a line is cut with «…»); `rest`: the width after the first.
    @MainActor static func wrap(_ text: String, width: CGFloat, rest: CGFloat? = nil, font: NSFont) -> [String] {
        let rest = rest ?? width
        // Every render lays every row out again; measuring a title word by word is most of that.
        let key = WrapKey(text: text, width: width, rest: rest, font: font.fontName, size: font.pointSize)
        if let known = wrapped[key] { return known }
        let lines = wrapLines(text, width: width, rest: rest, font: font)
        if wrapped.count >= 2048 { wrapped.removeAll(keepingCapacity: true) }
        wrapped[key] = lines
        return lines
    }
    private struct WrapKey: Hashable { let text: String, width: CGFloat, rest: CGFloat, font: String, size: CGFloat }
    @MainActor private static var wrapped: [WrapKey: [String]] = [:]
    private static func wrapLines(_ text: String, width: CGFloat, rest: CGFloat, font: NSFont) -> [String] {
        func measure(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: font]).width }
        var lines: [String] = [], current = ""
        for word in text.split(separator: " ").map(String.init) {
            let candidate = current.isEmpty ? word : current + " " + word
            if measure(candidate) <= (lines.isEmpty ? width : rest) || current.isEmpty { current = candidate } else { lines.append(current); current = word }
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }

    static func dayKey(_ date: Date, _ calendar: Calendar) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: date)
        func padded(_ value: Int, _ size: Int) -> String { let text = String(value); return String(repeating: "0", count: max(0, size - text.count)) + text }
        return padded(p.year!, 4) + "-" + padded(p.month!, 2) + "-" + padded(p.day!, 2)
    }
    /// The days around `today`, which every row of a list asks for: worked out once for the same instant and calendar.
    private struct Near { let at: Date, calendar: Calendar, yesterday: String, today: String, tomorrow: String, week: String, year: Int }
    private static let known = Mutex<Near?>(nil)
    private static func near(_ today: Date, _ calendar: Calendar) -> Near {
        if let known = known.withLock({ $0 }), known.at == today, known.calendar == calendar { return known }
        func key(_ days: Int) -> String { dayKey(shift(today, days, calendar), calendar) }
        let near = Near(at: today, calendar: calendar, yesterday: key(-1), today: dayKey(today, calendar), tomorrow: key(1), week: key(7), year: calendar.component(.year, from: today))
        known.withLock { $0 = near }
        return near
    }
    static func shift(_ date: Date, _ days: Int, _ calendar: Calendar) -> Date { calendar.date(byAdding: .day, value: days, to: date)! }

    /// «hoy», «mañana», «ayer» or «6 nov» (year added when it is not this year's).
    static func day(_ key: String, today: Date, calendar: Calendar) -> String {
        let near = near(today, calendar)
        if key == near.today { return "hoy" }
        if key == near.tomorrow { return "mañana" }
        if key == near.yesterday { return "ayer" }
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]) else { return key }
        return "\(parts[2]) \(months[parts[1] - 1])" + (parts[0] == near.year ? "" : " \(parts[0])")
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

    static func postponed(_ count: Int) -> String? { count > 1 ? "aplazada \(count) veces" : count == 1 ? "aplazada 1 vez" : nil }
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

    /// The date at the right of a row: «del viernes», «hoy», «mañana», «jueves», «25 dic», with its hour unless the day has passed.
    static func when(_ due: TaskDue, today: Date, calendar: Calendar) -> String {
        let short = day(due.date, today: today, calendar: calendar), near = near(today, calendar)
        let text: String
        if due.date < near.today { return overdue(due.date, today: today, calendar: calendar) }
        if due.date < near.week, !["hoy", "mañana"].contains(short) { text = weekday(due.date, calendar) ?? short }
        else { text = short }
        return due.time.map { text + " " + clock($0) } ?? text
    }
    /// One that can be done now and has a day ahead: «vence el lunes», «vence 18 ene».
    static func deadline(_ due: TaskDue, today: Date, calendar: Calendar) -> String {
        let text = when(due, today: today, calendar: calendar)
        return "vence " + (weekdays.contains { text.hasPrefix($0) } ? "el " : "") + text
    }
    static func weekday(_ key: String, _ calendar: Calendar) -> String? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
        return weekdays[calendar.component(.weekday, from: date) - 1]
    }
    /// How far a memo is: «hoy», «mañana», «en 3 días», «el 4 ene», «venció ayer».
    static func memo(_ memo: TaskMemo, today: Date, calendar: Calendar) -> String {
        switch memo.daysLeft {
        case ..<0: memo.daysLeft == -1 ? "venció ayer" : "venció el " + day(memo.day, today: today, calendar: calendar)
        case 0, 1: day(memo.day, today: today, calendar: calendar)
        case 2...7: "en \(memo.daysLeft) días"
        default: "el " + day(memo.day, today: today, calendar: calendar)
        }
    }

    /// The editor's title: only a change is written, and it cannot be left empty.
    static func titleChange(_ item: TaskItem, _ title: String) -> [TaskChange]? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title == item.title ? [] : [.setTitle(title)]
    }
}
