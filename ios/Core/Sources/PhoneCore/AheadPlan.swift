import Foundation

/// What its buttons do, whoever presses them: also with the app closed, and long after.
public struct AheadOffer: Codable, Equatable, Sendable {
    public var key: String
    /// The name, for good, of one that everybody knows.
    public var known: String?
    /// The task it writes down.
    public var write: TaskEntry
    /// The task that said the date: with «Ya está» it is over too.
    public var ends: String?
}
public enum AheadButton: String, Sendable, CaseIterable { case write = "antes-apuntar", done = "antes-ya", later = "antes-luego", tell = "antes-solo", never = "antes-nunca" }

/// When each one comes, and what it says. Two in seven days at most, each on a morning of its own so that it has buttons; never later than it should.
public enum AheadPlan {
    struct Place: Equatable { var one: Ahead, key: String, morning: Day, alone: Bool, last: Bool }
    static let most = 2, again = "~2", prefix = "antes-"

    /// `said`: the ones given, and on what morning; the ones still to come are placed again each time. `busy`: the mornings that already have a notice.
    static func places(_ agenda: Agenda, said: [String: Day], busy: Set<Day>, now: Date, _ calendar: Calendar) -> [Place] {
        let today = Day(now, calendar), first = NoticePlan.nine(today, calendar) > now ? today : today.adding(1, calendar), given = said.filter { $0.value < first }
        var taken = Array(given.values), own = Set<Day>(), all: [Place] = []
        func wanted(_ one: Ahead) -> (ideal: Day, key: String, last: Bool)? {
            let known = one.known.flatMap { agenda.answers?[$0] }
            // Two years asked and never answered is an answer.
            if known == .never || known != .yes && one.known.map({ name in given.keys.count { $0.hasPrefix(name + "-") && !$0.hasPrefix(one.key) } >= 2 }) == true { return nil }
            var ideal = one.day.adding(-one.lead, calendar), key = one.key, last = false
            switch agenda.answers?[one.key] {
            case .done, .never: return nil
            case let .later(day): ideal = day.adding((one.day.days(since: day, calendar) + 2) / 2, calendar); key += again; last = true
            case .yes, nil: break
            }
            while one.office, ideal.weekday(calendar) > 5 { ideal = ideal.adding(-1, calendar) }
            return given[key] == nil && (last || one.also.allSatisfy { given[$0] == nil }) && !agenda.has(one, calendar) ? (ideal, key, last) : nil
        }
        let waiting = agenda.ahead(from: today, calendar).compactMap { one in wanted(one).map { (one: one, ideal: $0.ideal, key: $0.key, last: $0.last) } }
        for (one, ideal, key, last) in waiting.sorted(by: { ($0.one.rank, $0.ideal, $0.key) < ($1.one.rank, $1.ideal, $1.key) }) {
            func fits(_ day: Day) -> Bool {
                day >= first && one.day.days(since: day, calendar) >= one.least && !(one.office && day.weekday(calendar) > 5)
                    && (0..<7).allSatisfy { back in let from = day.adding(-back, calendar), to = from.adding(6, calendar); return taken.count { $0 >= from && $0 <= to } < most }
            }
            // Its time began before this was here: the next morning there is.
            let late = ideal < first, start = late ? first : ideal, step = late ? 1 : -1, near = (0..<4).map { start.adding($0 * step, calendar) }
            let far = late ? [] : (4..<60).map { start.adding(-$0, calendar) }, after = (1..<60).map { start.adding($0, calendar) }
            let morning = near.first { fits($0) && !busy.contains($0) && !own.contains($0) } ?? near.first { fits($0) && busy.contains($0) } ?? (far + after).first { fits($0) && !own.contains($0) }
            guard let morning else { continue }
            let alone = !busy.contains(morning); taken.append(morning); if alone { own.insert(morning) }
            all.append(Place(one: one, key: key, morning: morning, alone: alone, last: last))
        }
        return all
    }
    static func notice(_ one: Ahead, key: String, last: Bool, on day: Day, _ agenda: Agenda, _ calendar: Calendar) -> PlannedNotice {
        let asks = one.known.map { agenda.answers?[$0] != .yes } ?? false
        return PlannedNotice(id: prefix + key, title: one.says(on: day, calendar), body: one.why(on: day, asks: asks, calendar), at: NoticePlan.nine(day, calendar), ahead: one.offer(on: day, calendar), asks: one.button.id + (asks ? "-pregunta" : last ? "-ultima" : ""))
    }
    /// Every group of buttons there can be, for iOS to know them: one that everybody knows asks; put off once, it is not put off again.
    public static var groups: [(id: String, buttons: [(AheadButton, String)])] {
        var all: [(id: String, buttons: [(AheadButton, String)])] = []
        for kind in Ahead.Kind.examples {
            let id = prefix + kind.button.id, write = (AheadButton.write, kind.button.title), done = (AheadButton.done, "Ya está")
            if !all.contains(where: { $0.id == id }) { all.append((id, [write, done, (.later, "Más tarde")])); all.append((id + "-ultima", [write, done])) }
            if [.valentine, .father, .kings].contains(kind) { all.append((id + "-pregunta", [write, (.tell, "Solo avisar"), (.never, "No, nunca")])) }
        }
        return all
    }
}

extension Ahead.Kind {
    static var examples: [Ahead.Kind] { [.birthday(""), .valentine, .father, .kings, .papers(""), .insurance, .renewal, .expiry, .trip, .exam] }
    var button: (id: String, title: String) {
        switch self {
        case .birthday, .anniversary, .father, .mother: ("regalo", "Apuntar el regalo")
        case .valentine: ("plan", "Apuntar un plan")
        case .kings, .christmas: ("regalos", "Apuntar los regalos")
        case .papers, .inspection: ("cita", "Apuntar la cita")
        case .insurance: ("seguros", "Apuntar comparar seguros")
        case .renewal: ("baja", "Apuntar darla de baja")
        case .expiry: ("resolver", "Apuntar resolverlo")
        case .trip: ("viaje", "Apuntar qué falta")
        case .exam: ("repaso", "Apuntar el repaso")
        }
    }
}
extension Ahead {
    var button: (id: String, title: String) { kind.button }
    /// Its words without the date he may have written with them.
    private var words: String {
        let text = title.trimmingCharacters(in: CharacterSet(charactersIn: " .")); return text.capitalizedFirst
    }
    private func says(_ word: String) -> Bool { Self.words(title).contains(word) }
    func says(on today: Day, _ calendar: Calendar) -> String {
        let left = day.days(since: today, calendar), date = Spanish.date(day, from: today, calendar)
        switch kind {
        case let .birthday(who): return "\(who.capitalizedFirst) cumple \(date)"
        case .anniversary, .exam: return "\(words) \(date)"
        case .valentine: return "San Valentín es \(date)"
        case .father, .mother: return "El \(title) es \(date)"
        case .kings: return "Los Reyes son \(Spanish.span(left))"
        case .christmas: return "Navidad es \(Spanish.span(left))"
        case .trip: return "\(words) \(Spanish.span(left))"
        case .papers, .inspection, .insurance, .renewal, .expiry: return Spanish.months.contains(where: says) ? words : "\(words) \(says("itv") && words.split(separator: " ").count < 3 ? "caduca " : "")\(date)"
        }
    }
    func why(on today: Day, asks: Bool, _ calendar: Calendar) -> String {
        let left = day.days(since: today, calendar), days = left == 1 ? "Queda 1 día" : "Quedan \(left) días"
        switch kind {
        case .birthday:
            if left > 7 { return days + ": da tiempo a que llegue un regalo." }
            let weekend = (1..<max(left, 1)).contains { today.adding($0, calendar).weekday(calendar) == 6 }
            return weekend ? "Te queda el fin de semana para el regalo." : days + " para el regalo."
        case .anniversary: return days + " para un detalle."
        case .exam: return days + " para repasar."
        case .valentine, .father, .mother: return days + "." + (asks ? " ¿Te aviso cada año?" : "")
        case .kings, .christmas: return (left > 13 ? "Lo que pidas ahora llega con margen." : days + " para los regalos.") + (asks ? " ¿Te aviso cada año?" : "")
        // Real Decreto 255/2025: in the last 180 days. Of the others nothing is said that has not been looked up.
        case .papers("dni"): return "Ya se puede renovar. Pide la cita con tiempo."
        case .papers: return "Pide la cita con tiempo."
        // Real Decreto 920/2017, article 6: in the thirty days before, the next one counts from the same date.
        case .inspection: return left <= 30 ? "Si la pasas ya, no pierdes fecha." : "Pide la cita con tiempo."
        case .insurance:
            // Ley 50/1980, article 22: a month before, whoever takes it; not of a life insurance.
            let limit = Day(calendar.date(byAdding: .month, value: -1, to: day.start(calendar))!, calendar)
            return today < limit && !says("vida") ? "Si quieres cambiarte, avisa antes \(Spanish.of(limit))." : "Mira si te compensa seguir."
        case .renewal: return "Si no la quieres, dala de baja antes."
        case .expiry: return days + "."
        case .trip: return "Sales \(Spanish.date(day, from: today, calendar)). Revisa reservas y documentación."
        }
    }
    func offer(on today: Day, _ calendar: Calendar) -> AheadOffer {
        // The words that tell it from another: «Comparar seguros (coche)».
        let own = Self.marks(title), whose = own.isEmpty ? "" : " (\(own.joined(separator: " ")))"
        func before(_ days: Int) -> Day { max(today, day.adding(-days, calendar)) }
        let what: (String, Day) = switch kind {
        case let .birthday(who): ("Comprar el regalo de \(who.capitalizedFirst)", before(4))
        case .anniversary: ("Regalo: \(words)", before(4))
        case .valentine: ("Plan para San Valentín", before(4))
        case .father, .mother: ("Comprar el regalo del \(title)", before(4))
        case .kings: ("Comprar los regalos de Reyes", before(4))
        case .christmas: ("Comprar los regalos de Navidad", before(4))
        case let .papers(paper): ("Pedir cita: \(["dni", "nie", "tie"].contains(paper) ? paper.uppercased() : paper)\(whose)", today)
        case .inspection: ("Pedir cita para la ITV\(whose)", today)
        case .insurance: ("Comparar seguros\(whose)", today)
        case .renewal: ("Dar de baja\(whose)", before(2))
        case .expiry: ("Resolver\(whose)", today)
        case .trip: ("Preparar: \(words)", before(7))
        case .exam: ("Repasar para el \(words.prefix(1).lowercased() + words.dropFirst())", before(7))
        }
        let ends: String? = if kind == .trip || kind == .exam { nil } else { task }
        return AheadOffer(key: key, known: known, write: TaskEntry(id: "apuntado-" + key, title: what.0, due: what.1), ends: ends)
    }
}
extension Spanish {
    /// «mañana», «el lunes», «el domingo 14», «el lunes 3 de mayo»; far away, «el 15 de septiembre».
    static func date(_ day: Day, from today: Day, _ calendar: Calendar) -> String {
        let left = day.days(since: today, calendar)
        if left < 2 { return left == 0 ? "hoy" : "mañana" }
        if left > 21 { return "el \(day.day) de \(months[day.month - 1])" }
        return "el " + weekday(day, calendar) + (left < 7 ? "" : " \(day.day)" + (day.month == today.month ? "" : " de \(months[day.month - 1])"))
    }
    static func of(_ day: Day) -> String { "del \(day.day) de \(months[day.month - 1])" }
    /// «en 3 semanas», «en 13 días».
    static func span(_ left: Int) -> String { left >= 14 && left % 7 == 0 ? "en \(left / 7) semanas" : inDays(left) }
}

/// A date still to come that asks for something now, for a list: the same words and the same button as its notice.
public struct AheadRow: Identifiable, Equatable, Sendable {
    public var id: String { offer.key }
    /// «Marta cumple el lunes», «Te queda el fin de semana para el regalo.», «Apuntar el regalo».
    public var title: String, detail: String, button: String
    public var day: Day
    /// With `answer(_:_:now:_:)`: `.write` is its button, `.done` «Ya está».
    public var offer: AheadOffer
    /// The reminder or event it is, when the list has it too.
    public var kind: Ahead.Kind
}
extension Agenda {
    /// Those whose time to do something has begun and nobody has answered nor written down, the nearest first. One that everybody knows, only if he said yes: a list does not ask.
    public func asking(now: Date, _ calendar: Calendar) -> [AheadRow] {
        let today = Day(now, calendar)
        return ahead(from: today.adding(1, calendar), calendar).filter { one in
            if let name = one.known, answers?[name] != .yes { return false }
            if case .done = answers?[one.key] { return false }
            return one.day.days(since: today, calendar) <= one.lead && !has(one, calendar)
        }.sorted { ($0.day, $0.key) < ($1.day, $1.key) }.map { AheadRow(title: $0.says(on: today, calendar), detail: $0.why(on: today, asks: false, calendar), button: $0.button.title, day: $0.day, offer: $0.offer(on: today, calendar), kind: $0.kind) }
    }
    /// What he pressed. The date may have gone by, or been answered since: nothing that he had already settled is asked again.
    public mutating func answer(_ offer: AheadOffer, _ button: AheadButton, now: Date, _ calendar: Calendar) {
        let today = Day(now, calendar); var all = answers ?? [:]
        switch button {
        case .write:
            // Of a contact, the mark does not go out with the task: pressed twice, what it says is that it is done.
            let contact = offer.key.hasPrefix(Person.prefix)
            if contact ? all[offer.key] != .done : task(offer.write.id) == nil { var task = offer.write; if contact { task.id = UUID().uuidString }; task.due = task.due.map { max($0, today) }; tasks.insert(task, at: 0) }
            all[offer.key] = .done; if let known = offer.known { all[known] = .yes }
        case .done: all[offer.key] = .done; if let ends = offer.ends { complete(ends, true) }
        case .later: all[offer.key] = .later(today)
        case .tell: all[offer.key] = .done; if let known = offer.known { all[known] = .yes }
        case .never: if let known = offer.known { all[known] = .never }
        }
        answers = all
    }
}
