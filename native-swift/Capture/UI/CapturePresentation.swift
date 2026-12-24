import Foundation

/// What a row does when confirmed.
enum CaptureAction: Equatable {
    case open(CaptureRow)
    /// Completes the «#» being typed with this project; the panel stays open.
    case pickProject(CaptureProject)
    /// «Sin resultados»; not selectable.
    case nothing
}

struct CaptureLine: Equatable {
    var action: CaptureAction
    var title: String
    var detail = ""
    var selectable: Bool { action != .nothing }
}

/// The line under the field: where the text will go, said before saving.
struct CaptureOutcome: Equatable {
    /// The colour of what was understood: the day's amber, or the hour's own.
    enum Tint: Equatable { case none, day, hour(Double) }
    var place = ""
    var detail = ""
    var tint = Tint.none
}

/// Turns the parse and the search results into rows and words. Pure, so tests read it directly.
enum CapturePresentation {
    static let resultLimit = 6, foundLimit = 10, projectLimit = 8

    /// «#…» being typed lists the projects; «/…» the open tasks that match and then, in the room left, the blocks and events.
    static func lines(text: String, parse: CaptureParse, index: CaptureIndex, blocks: () -> CaptureIndex, context: CaptureContext) -> [CaptureLine] {
        if let suggestions = CaptureParser.projectSuggestions(text, projects: context.projects), !suggestions.isEmpty {
            return suggestions.prefix(projectLimit).map { CaptureLine(action: .pickProject($0), title: $0.name, detail: $0.destination.label) }
        }
        guard case let .search(query) = parse.intent else { return [] }
        let tasks = index.search(query, limit: resultLimit)
        let results = tasks.map { CaptureLine(action: .open($0), title: $0.title, detail: $0.detail) }
            + blocks().find(query, now: context.now, limit: foundLimit - tasks.count).map { CaptureLine(action: .open($0), title: $0.title, detail: when($0.hours!, context)) }
        return results.isEmpty ? [CaptureLine(action: .nothing, title: "Sin resultados")] : results
    }

    static func outcome(_ parse: CaptureParse, context: CaptureContext) -> CaptureOutcome {
        var outcome: CaptureOutcome, details: [String] = []
        switch parse.intent {
        case .none, .search: return CaptureOutcome(detail: parse.notice ?? "Si pones un día o una hora, va a su sitio.")
        case let .createBlock(block):
            let parts = block.time.split(separator: ":").compactMap { Int($0) }, start = parts[0] * 60 + parts[1], end = start + block.durationMinutes
            outcome = CaptureOutcome(place: "Al calendario, " + day(block.day, context), tint: .hour(Double(start) / 60))
            details = [clock(start) + " – " + clock(end % 1440)]
        case let .createBirthday(birthday):
            outcome = CaptureOutcome(place: "Que no se te olvide, " + day(birthday.day, context), tint: .day)
            details = ["cada año, en Recordatorios"]
        case let .createTask(task):
            outcome = CaptureOutcome(place: "A la lista" + (task.repeats == nil ? "" : ", se repite") + (task.day.map { ", para " + day($0, context) } ?? ""), tint: task.day == nil ? .none : .day)
            // What stays written matters more than the origin, which the project chip already says.
            details = parse.notice != nil ? [] : [[task.project?.name, task.destination.label].compactMap { $0 }.joined(separator: " · ")]
        }
        outcome.detail = (details + [parse.notice].compactMap { $0 }).joined(separator: " · ")
        return outcome
    }

    static func clock(_ minutes: Int) -> String { String(format: "%d:%02d", minutes / 60, minutes % 60) }

    /// «hoy», «mañana», «el viernes» (within the week), «el 14 de marzo», with its year when it is another one.
    static func day(_ key: String, _ context: CaptureContext) -> String {
        let calendar = context.calendar, today = calendar.startOfDay(for: context.now)
        guard let date = RoutineDays.date(key, calendar) else { return key }
        let days = calendar.dateComponents([.day], from: today, to: date).day!
        if days == 0 { return "hoy" }
        if days == 1 { return "mañana" }
        if days < 7 { return "el " + ["", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo"][RoutineDays.isoWeekday(date, calendar)] }
        let months = ["", "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return "el \(c.day!) de \(months[c.month!])" + (c.year == calendar.component(.year, from: today) ? "" : " de \(c.year!)")
    }

    /// «hoy · 10:00», «mañana · 9:30», «jue 24 dic · todo el día».
    static func when(_ hours: DateInterval, _ context: CaptureContext) -> String {
        let calendar = context.calendar, day = calendar.startOfDay(for: hours.start)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: context.now), to: day).day!
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: hours.start)
        let week = ["", "lun", "mar", "mié", "jue", "vie", "sáb", "dom"], months = ["", "ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]
        let name = [-1: "ayer", 0: "hoy", 1: "mañana"][days] ?? "\(week[RoutineDays.isoWeekday(day, calendar)]) \(c.day!) \(months[c.month!])"
        return name + " · " + (hours.start == day && hours.duration >= 23 * 3600 ? "todo el día" : clock(c.hour! * 60 + c.minute!))
    }
}
