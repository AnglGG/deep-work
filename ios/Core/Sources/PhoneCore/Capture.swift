import Foundation
import DayDomain
import TasksDomain

/// Where what you wrote goes.
public enum CaptureTarget: Equatable, Sendable {
    case nothing
    case list(Day?)
    case calendar(Day, minutes: Int, duration: Int)
    case remember(Day)
}

/// What the field understood. `parts` are UTF-16 ranges of the text, to light them up.
public struct Understanding: Equatable, Sendable {
    public var title: String
    public var project: String
    public var target: CaptureTarget
    public var parts: [NSRange]
    /// What is missing, or what stayed written because it was not clear.
    public var notice: String?
    public var link: URL?
    /// How often it comes back (`TaskRule`).
    public var repeats: String?
}

/// A page shared from another app.
public struct SharedLink: Equatable, Sendable {
    public var url: URL, title: String
    /// Only web pages, and never with a user, a password or a session inside (`TaskLink`).
    public init?(_ url: URL, title: String?) {
        guard ["http", "https"].contains(url.scheme?.lowercased()), let clean = TaskLink.clean(url.absoluteString).flatMap(URL.init) else { return nil }
        let name = (title ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        self.url = clean; self.title = name.isEmpty || URL(string: name)?.scheme != nil ? TaskLink.name(clean.absoluteString) : name
    }
}

/// What another app shares: a page, or text. A link inside the text counts as the page, and the rest is its title;
/// text without a link goes to the field, to correct it before saving.
public struct SharedPiece: Equatable, Sendable {
    public var link: SharedLink?, text = ""
    public init(url: URL? = nil, title: String? = nil, text: String? = nil) {
        if let url, SharedLink(url, title: nil) != nil {
            let said = SharedPiece(text: text)
            link = SharedLink(url, title: title ?? said.link?.title ?? said.text); return
        }
        let words = (text ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if let found = TaskLink.first(in: words), let page = URL(string: found), let place = words.range(of: found) {
            let rest = (words[..<place.lowerBound] + " " + words[place.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: " :-–—|·"))
            if let link = SharedLink(page, title: rest) { self.link = link; return }
        }
        self.text = words
    }
}

/// Reads the field. The only thing the app knows about the parser.
public protocol CaptureReading: Sendable {
    func read(_ text: String, now: Date, calendar: Calendar, projects: [String]) -> Understanding
}
extension CaptureReading {
    /// With a page, what is not written is its title: nothing, or only «mañana a las 10», is enough.
    public func read(_ text: String, link: SharedLink?, now: Date, calendar: Calendar, projects: [String]) -> Understanding {
        var what = read(text, now: now, calendar: calendar, projects: projects)
        guard let link else { return what }
        if what.target == .nothing {
            let stand = "Enlace "
            what = read(stand + text, now: now, calendar: calendar, projects: projects)
            what.title = link.title; what.parts = what.parts.map { NSRange(location: $0.location - stand.utf16.count, length: $0.length) }
        }
        what.link = link.url
        return what
    }
}

/// Said before saving, and it is the truth: it comes from saving in a copy.
public struct CapturePreview: Equatable, Sendable {
    public enum Tint: Equatable, Sendable { case empty, list, dated, remember, hour(Double) }
    public var title: String, detail: String, tint: Tint
    /// What the notice says once saved.
    public var saved: String
    public var day: Day?
    /// Who makes room for it, or that it had none at its hour: «Llamar al gestor pasa a las 18:00».
    public var moves: String?
}
extension CapturePreview {
    /// What goes to the list, with its day or without it.
    init(list due: Day?, repeats rule: TaskRule? = nil, now: Date, _ calendar: Calendar) {
        let today = Day(now, calendar)
        guard let due else { self.init(title: "A la lista", detail: "Lo colocas en el día cuando quieras.", tint: .list, saved: "En la lista"); return }
        let when = Spanish.when(due, today: today, calendar), past = due < today
        if let rule { self.init(title: "A la lista, \(rule.spanish)", detail: "Empieza \(when). Al hacerla, vuelve sola a su siguiente día.", tint: .dated, saved: "En la lista, \(rule.spanish)"); return }
        self.init(title: "A la lista, para \(when)", detail: past ? "Ese día ya pasó: sale la primera." : due == today ? "Sale arriba, con lo de hoy." : "Sube en la lista según se acerca. Te aviso ese día.",
                  tint: .dated, saved: "En la lista, para \(when)")
    }
}

extension Agenda {
    /// Writes it down and says where it went.
    @discardableResult
    public mutating func capture(_ what: Understanding, now: Date, _ calendar: Calendar) -> CapturePreview {
        let today = Day(now, calendar)
        func list(_ due: Day?) -> CapturePreview {
            var task = TaskEntry(title: what.title, project: what.project, due: due, link: what.link)
            let rule = what.repeats.flatMap(TaskRule.init); task.rule = rule?.text; task.repeats = rule == nil ? nil : true
            tasks.insert(task, at: 0)
            return CapturePreview(list: due, repeats: rule, now: now, calendar)
        }
        func calendarPlace(_ day: Day, _ start: Date, _ duration: Int) -> CapturePreview {
            // The link lives in a task, that the block holds.
            let task = what.link.map { TaskEntry(title: what.title, project: what.project, link: $0) }
            let block = Block(title: what.title, project: what.project, start: start, end: start.addingTimeInterval(Double(duration) * 60), tasks: task.map { [$0.id] } ?? [])
            let before = self
            blocks.append(block)
            guard day >= today, move(block.id, to: start, now: now, calendar) != nil, let placed = self.block(block.id) else {
                blocks.removeAll { $0.id == block.id }; return list(max(day, today))
            }
            if let task { tasks.insert(task, at: 0) }
            let when = Spanish.when(day, today: today, calendar), hours = Spanish.clock(placed.start, calendar) + " – " + Spanish.clock(placed.end, calendar)
            let aside = placed.start != start ? "a las \(Spanish.clock(start, calendar)) no cabe" : pushed(since: before, by: block.id, calendar)
            let moved = placed.start != start ? ". A las \(Spanish.clock(start, calendar)) no cabe" : pushed(since: before, by: block.id, calendar).map { ". " + $0 } ?? ""
            return CapturePreview(title: "Al calendario, \(when)", detail: hours + moved, tint: .hour(DayColor.hour(of: placed.start, calendar: calendar)),
                                  saved: "Al calendario, \(when) a las \(Spanish.clock(placed.start, calendar))", day: day, moves: aside)
        }
        switch what.target {
        case .nothing:
            return CapturePreview(title: "Escríbelo como te salga", detail: "Si pones un día o una hora, va a su sitio.", tint: .empty, saved: "")
        case .list(let due): return list(due)
        case .calendar(let day, let minutes, let duration): return calendarPlace(day, day.at(minutes: minutes, calendar), duration)
        case .remember(let day) where what.link != nil: return list(day)
        case .remember(let day):
            reminders.append(Reminder(title: what.title, day: day, yearly: true))
            let when = Spanish.when(day, today: today, calendar)
            return CapturePreview(title: "Que no se te olvide, \(when)", detail: "Te aviso con tiempo y ese mismo día.", tint: .remember, saved: "Te aviso \(when)")
        }
    }
    public func preview(_ what: Understanding, now: Date, _ calendar: Calendar) -> CapturePreview {
        var copy = self, card = copy.capture(what, now: now, calendar)
        if let notice = what.notice { card.detail = notice + (notice.hasSuffix(".") ? "" : ".") }
        return card
    }
}
