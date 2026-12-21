import Foundation

/// What a row does when confirmed.
enum CaptureAction: Equatable {
    case createTask(CaptureTask)
    case createRoutine(RoutineDraft)
    case createBlock(CaptureBlock)
    case open(CaptureRow)
    /// Completes the «#» being typed with this project; the panel stays open.
    case pickProject(CaptureProject)
    /// Explains why nothing can be created yet; not selectable.
    case problem
}

struct CaptureLine: Equatable {
    var action: CaptureAction
    var title: String
    var detail: String
    /// Starts the "Tareas" group of search results.
    var firstResult = false
    var selectable: Bool { action != .problem }
}

/// Turns the parse and the search results into rows and chip texts. Pure, so tests read it directly.
enum CapturePresentation {
    static let resultLimit = 6
    static let projectLimit = 8

    static func lines(text: String, parse: CaptureParse, index: CaptureIndex, projects: [CaptureProject] = []) -> [CaptureLine] {
        var lines: [CaptureLine] = []
        let query = text.trimmingCharacters(in: .whitespaces)
        if query.isEmpty { return lines }
        // «#…» at the end: the projects come first, so ⏎ or ⇥ picks one before creating the task. With no match the
        // task row stays, and its chip says «#… no es un proyecto».
        if let suggestions = CaptureParser.projectSuggestions(text, projects: projects), !suggestions.isEmpty {
            return suggestions.prefix(projectLimit).map {
                CaptureLine(action: .pickProject($0), title: $0.name, detail: $0.destination.label)
            }
        }
        var resultQuery: String?
        switch parse.intent {
        case let .createTask(task):
            lines.append(CaptureLine(action: .createTask(task), title: "Crear tarea «\(task.title)»",
                                     detail: [task.destination.label, task.project?.name].compactMap { $0 }.joined(separator: " · ")))
            resultQuery = task.title
        case let .createRoutine(draft):
            lines.append(CaptureLine(action: .createRoutine(draft), title: "Crear rutina «\(draft.title)»", detail: "Rutina local · no va a Google"))
        case let .createBlock(block):
            let detail = block.allDay ? "Google Calendar · Todo el día" : "Google Calendar · \(duration(block.durationMinutes))"
            lines.append(CaptureLine(action: .createBlock(block), title: "Crear bloque «\(block.title)»", detail: detail))
        case let .search(search):
            resultQuery = search
        case .none:
            if let problem = parse.problem { lines.append(CaptureLine(action: .problem, title: problem, detail: "")) }
            resultQuery = parse.title
        }
        let results = resultQuery.map { index.search($0, limit: resultLimit) } ?? []
        for (offset, row) in results.enumerated() {
            lines.append(CaptureLine(action: .open(row), title: row.title, detail: row.detail, firstResult: offset == 0))
        }
        if case .search = parse.intent, results.isEmpty {
            lines.append(CaptureLine(action: .problem, title: "Sin resultados", detail: ""))
        }
        return lines
    }

    static func chips(_ details: [CaptureDetail], context: CaptureContext) -> [String] {
        details.map { detail in
            switch detail {
            case let .day(key): return day(key, context: context)
            case let .time(time): return time
            case let .duration(minutes, assumed): return duration(minutes) + (assumed ? " por defecto" : "")
            case let .project(project): return "#\(project.name) · \(project.destination.label)"
            case let .unknownProject(name): return "#\(name) no es un proyecto"
            case let .recurrence(recurrence): return Self.recurrence(recurrence)
            case .block: return "Bloque"
            case .allDay: return "Todo el día"
            case .search: return "Buscar"
            }
        }
    }

    static func day(_ key: String, context: CaptureContext) -> String {
        let calendar = context.calendar, today = calendar.startOfDay(for: context.now)
        guard let date = RoutineDays.date(key, calendar) else { return key }
        switch calendar.dateComponents([.day], from: today, to: date).day! {
        case 0: return "Hoy"
        case 1: return "Mañana"
        default:
            let weekdays = ["", "lun", "mar", "mié", "jue", "vie", "sáb", "dom"]
            let months = ["", "ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            let year = c.year == calendar.component(.year, from: today) ? "" : " \(c.year!)"
            return "\(weekdays[RoutineDays.isoWeekday(date, calendar)]) \(c.day!) \(months[c.month!])\(year)"
        }
    }

    static func duration(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60)"
    }

    static func recurrence(_ recurrence: RoutineRecurrence) -> String {
        let names = ["", "lunes", "martes", "miércoles", "jueves", "viernes", "sábados", "domingos"]
        switch recurrence {
        case .daily: return "Cada día"
        case let .everyDays(n): return "Cada \(n) días"
        case let .weekdays(days) where days == [1, 2, 3, 4, 5]: return "Entre semana"
        case let .weekdays(days) where days == [6, 7]: return "Fines de semana"
        case let .weekdays(days):
            let list = days.sorted().map { names[$0] }
            if list.count == 1 { return "Los " + list[0] }
            let text = list.dropLast().joined(separator: ", ") + " y " + list.last!
            return text.prefix(1).uppercased() + text.dropFirst()
        }
    }

}
