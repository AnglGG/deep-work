import Foundation

/// A date that is worth hearing of before it comes, while something can still be done: whose birthday, what runs out, where he goes. Read from the words he already
/// wrote, or one that everybody knows.
public struct Ahead: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case birthday(String), anniversary, valentine, father, mother, christmas, kings, papers(String), inspection, insurance, renewal, expiry, trip, exam
    }
    public var kind: Kind
    /// Its words, as they are written.
    public var title: String
    public var day: Day
    /// The task that says it: ended, it is over. nil: a yearly date, or an event.
    public var task: String?
    /// The mark of the contact whose birthday it is: its name is not kept anywhere.
    var contact: String?
    /// The calendar's, that the contacts had too: under those names it may have been said already. `answered`: the one he answered to, that is its name from then on.
    var also: [String] = [], answered: String?
    /// The same thing said twice (Google and Reminders) is one; another year, another.
    public var key: String {
        if let contact { return "\(contact)-\(day.year)" }
        if let answered { return answered }
        let name: String = switch kind {
        case let .birthday(who): Self.birthday + (Self.own(who).first ?? Spanish.fold(who))
        case .valentine: Self.valentine
        case .father: Self.father
        case .mother: Self.mother
        case .kings: Self.kings
        case .christmas: Self.christmas
        // The calendar's and the one he wrote, its two parts, or its room put in later: that day, of that subject, it is one.
        case .exam: ["examen", Self.own(title).first].compactMap { $0 }.joined(separator: "-")
        default: Self.words(title).joined(separator: "-")
        }
        return "\(name)-\(day)"
    }
    static let birthday = "cumple-", valentine = "san-valentin", kings = "reyes", christmas = "navidad", father = "dia-del-padre", mother = "dia-de-la-madre"
    /// One that everybody knows: he is asked, the first time, whether he wants to hear of it. Its name, for good.
    public var known: String? { switch kind { case .valentine: Self.valentine; case .father: Self.father; case .mother: Self.mother; case .kings: Self.kings; case .christmas: Self.christmas; default: nil } }

    /// How many days before. A present has to arrive; papers need an appointment; an insurance is left a month before; an inspection keeps its date only in the last thirty days.
    var lead: Int {
        switch kind {
        case .birthday, .anniversary, .valentine, .father, .mother, .exam: 10
        case .kings: 21
        case .christmas: 28
        case .papers: 56
        case .insurance: 45
        case .inspection: 30
        case .trip, .expiry: 14
        case .renewal: 7
        }
    }
    /// With fewer days left there is nothing to do any more but the day itself.
    var least: Int { switch kind { case .birthday, .anniversary, .valentine, .father, .mother, .kings, .christmas, .exam: 2; default: 1 } }
    /// Done in an office: said on a working day.
    var office: Bool { switch kind { case .papers, .inspection, .insurance: true; default: false } }
    /// What costs money or days if it is forgotten goes first; then people; then what is studied; then the calendar's.
    /// The contacts' go last: they may be many.
    var rank: Int { switch kind { case _ where contact != nil: 4; case .papers, .inspection, .insurance, .renewal, .expiry: 0; case .birthday, .anniversary, .trip: 1; case .exam: 2; case .valentine, .father, .mother, .kings, .christmas: 3 } }
}

extension Ahead {
    static func words(_ text: String) -> [String] { Spanish.fold(text).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
    /// The ones that tell one thing from another: «coche» in «El seguro del coche se renueva», «madre» in «mi madre».
    static func own(_ text: String) -> [String] { marks(text).map(Spanish.fold) }
    /// The same, as they are written.
    static func marks(_ text: String) -> [String] {
        text.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { word in let plain = Spanish.fold(word); return !common.contains(plain) && !Spanish.months.contains(plain) && Int(plain) == nil }
    }
    private static let common = Set("el la los las un una de del al a en con para por desde y mi mis tu su es se que caduca caducan caducidad vence vencen vencimiento expira expiran renueva renuevan renovacion seguro seguros poliza dni nie tie pasaporte carnet carne visado itv cita aniversario viaje viajamos vuelo examen parcial final asignatura practico teorico oral escrito test ordinario ordinaria extraordinario extraordinaria convocatoria".split(separator: " ").map(String.init))
    /// `date`: a yearly date or an all-day event, not something to do that day: «Preparar el cumpleaños de Ana» is a task, and so is «Viaje a Lisboa: reservar hotel».
    static func read(_ title: String, date: Bool) -> Kind? {
        let words = words(title), has = Set(words)
        guard let first = words.first else { return nil }
        if date, let who = person(title) { return .birthday(who) }
        if date, has.contains("aniversario") { return .anniversary }
        // Said as something that happens by itself; «Renovar el DNI» is already what he is going to do.
        let ends = !has.isDisjoint(with: ["caduca", "caducan", "caducidad", "vence", "vencen", "vencimiento", "expira", "expiran"]), renews = has.contains("renueva") || has.contains("renuevan") || date && has.contains("renovacion")
        if has.contains("itv"), ends || date || first == "itv" { return .inspection }
        if ends || renews {
            if let paper = ["dni", "nie", "tie", "pasaporte", "carnet", "visado"].first(where: has.contains) { return .papers(paper) }
            // With its accent: without it, it is meat.
            if title.lowercased().contains("carné") { return .papers("carné") }
            if has.contains("seguro") || has.contains("poliza") { return .insurance }
            return renews ? .renewal : .expiry
        }
        // Of a subject, not of the eyes; and «Repasar para el examen» is already what he is going to do.
        if first == "examen" || first == "parcial", words.count > 1, title.count < 80, has.isDisjoint(with: ["medico", "vista", "sangre", "salud", "repasar", "estudiar", "preparar", "corregir", "cita", "revision", "nota", "notas", "ginecologico", "dental"]) { return .exam }
        if date, ["viaje", "viajamos", "vuelo"].contains(first), words.count > 1, title.count < 60 { return .trip }
        return nil
    }
    /// «Marta» from «Cumpleaños de Marta», «Cumple Marta», «Marta cumple 30 años» or Google's «Marta's birthday». Nobody in «¡Feliz cumpleaños!», that is his own.
    static func person(_ title: String) -> String? {
        let title = String(title.drop { !$0.isLetter })
        for regex in people {
            guard let found = regex.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)), let name = Range(found.range(at: 1), in: title) else { continue }
            let who = title[name].trimmingCharacters(in: CharacterSet.letters.inverted.subtracting(CharacterSet(charactersIn: ")"))); return who.isEmpty ? nil : who
        }
        return nil
    }
    private static let people = ["^(?:el )?cumple(?:a[nñ]os)?(?: del?)? (.+)$", "^(.+?) cumple\\b.*$", "^(.+?)['’]s birthday$"].compactMap { try? NSRegularExpression(pattern: $0, options: .caseInsensitive) }
}

/// What he answered to one of them.
public enum AheadAnswer: Codable, Hashable, Sendable {
    /// Of one that everybody knows: tell me every year, or never again.
    case yes, never
    /// «Ya está», or written down: nothing else until the day itself.
    case done
    /// «Más tarde», pressed that day: once more, halfway.
    case later(Day)
    /// As the Mac keeps it, without knowing what it says.
    var code: String { switch self { case .yes: "si"; case .never: "nunca"; case .done: "ya"; case let .later(day): "luego \(day)" } }
    init?(code: String) {
        switch code {
        case "si": self = .yes
        case "nunca": self = .never
        case "ya": self = .done
        default: guard code.hasPrefix("luego "), let day = Day(String(code.dropFirst(6))) else { return nil }; self = .later(day)
        }
    }
}

extension Ahead {
    /// The calendar says it that day in its own words («Día de la Madre», «Epifanía del Señor»).
    func isNamed(in title: String) -> Bool {
        let its: [String] = switch kind { case .valentine: ["valentin"]; case .father: ["padre"]; case .mother: ["madre"]; case .christmas: ["navidad"]; case .kings: ["reyes", "epifania"]; default: [] }
        return !Set(Self.words(title)).isDisjoint(with: its)
    }
}

extension Agenda {
    /// All there is ahead, from today on, each thing once.
    func ahead(from today: Day, _ calendar: Calendar) -> [Ahead] {
        var all: [Ahead] = [], keys = Set<String>()
        func add(_ one: Ahead) { if one.day >= today, keys.insert(one.key).inserted { all.append(one) } }
        // His own words before the calendar's: both may say the same birthday.
        for r in (reminders + (further ?? [])).sorted(by: { !$0.id.hasPrefix("event:") && $1.id.hasPrefix("event:") }) where r.yearly || r.id.hasPrefix("event:") {
            // With what it needs inside, that is what is said of it (`NudgePlan`).
            if r.isPlan, r.tasks?.isEmpty == false { continue }
            if let kind = Ahead.read(r.title, date: true) {
                var one = Ahead(kind: kind, title: r.title, day: r.next(from: today, calendar))
                if case .birthday = kind { one.also = contacts(of: r, from: today, calendar).map { "\($0)-\(one.day.year)" }; one.answered = one.also.first { answers?[$0] != nil } }
                add(one)
            }
        }
        for r in strangers(from: today, calendar) { if let who = Ahead.person(r.title) { add(Ahead(kind: .birthday(who), title: r.title, day: r.next(from: today, calendar), contact: r.contact)) } }
        // An exam has its hour: it is something of the day, not a day of the calendar.
        // A block with its task takes its name, and is the time he gives it.
        for b in blocks where b.tasks.isEmpty && Ahead.read(b.title, date: false) == .exam { add(Ahead(kind: .exam, title: b.title, day: Day(b.start, calendar))) }
        for task in tasks where !task.done { if let due = task.due, let kind = Ahead.read(task.title, date: false) { add(Ahead(kind: kind, title: task.title, day: due, task: task.id)) } }
        // Worked out here, with or without the Mac. Only with nothing known yet nobody asks: he may have it all written down.
        guard alone != true else { return all }
        for (kind, title, month, day) in [(Ahead.Kind.valentine, "San Valentín", 2, 14), (.father, "Día del Padre", 3, 19), (.christmas, "Navidad", 12, 25), (.kings, "Los Reyes", 1, 6)] {
            add(Ahead(kind: kind, title: title, day: Reminder(id: "", title: title, day: Day(year: today.year, month: month, day: day), yearly: true).next(from: today, calendar)))
        }
        // The first Sunday of May.
        func mothers(_ year: Int) -> Day { let first = Day(year: year, month: 5, day: 1); return first.adding(7 - first.weekday(calendar), calendar) }
        add(Ahead(kind: .mother, title: "Día de la Madre", day: mothers(today.year) >= today ? mothers(today.year) : mothers(today.year + 1)))
        return all
    }
    /// He has already written it down, or put it in a day: nothing to say. Another date of the same sort is not that: two insurances kept each other quiet.
    func has(_ one: Ahead, _ calendar: Calendar) -> Bool {
        let its: [String], what: Set<String>
        switch one.kind {
        case let .birthday(who): its = [Ahead.own(who).first ?? Spanish.fold(who)]; what = ["regalo"]
        case .anniversary: its = Ahead.own(one.title); what = ["regalo", "detalle"]
        case .valentine: its = ["valentin"]; what = []
        case .father, .mother: its = [one.kind == .father ? "padre" : "madre"]; what = ["regalo", "regalos"]
        case .kings: its = ["reyes"]; what = ["regalo", "regalos"]
        case .christmas: its = ["navidad"]; what = ["regalo", "regalos"]
        // Whose, if it says so: the car's, or the house's.
        case let .papers(paper): its = Ahead.own(one.title); what = [Spanish.fold(paper)]
        case .inspection: its = Ahead.own(one.title); what = ["itv"]
        case .insurance: its = Ahead.own(one.title); what = ["seguro", "seguros", "poliza"]
        case .trip: its = Ahead.own(one.title); what = ["viaje", "vuelo", "vuelos", "tren", "billete", "billetes", "hotel", "alojamiento", "reserva", "reservas", "reservar", "maleta", "maletas"]
        case .exam: return studied(one, calendar)
        // Its words are anybody's: «Ir al gimnasio» is not leaving it. What its button writes down has been answered.
        case .renewal, .expiry: return false
        }
        func says(_ title: String) -> Bool {
            let words = Set(Ahead.words(title)); return (its.isEmpty ? !what.isEmpty : its.contains(where: words.contains)) && (what.isEmpty || !words.isDisjoint(with: what))
        }
        return tasks.contains { $0.id != one.task && Ahead.read($0.title, date: false) == nil && says($0.title) } || blocks.contains { $0.title != one.title && says($0.title) }
    }
    /// «Estudiar Historia» is for the exam it shares most words with; if it could be for two, for none.
    private func studied(_ one: Ahead, _ calendar: Calendar) -> Bool {
        let its = Set(tasks.filter { task in task.due.map { Ahead.read(task.title, date: false) == .exam && Ahead(kind: .exam, title: task.title, day: $0).key == one.key } == true }.map(\.id))
        if blocks.contains(where: { !its.isDisjoint(with: $0.tasks) && Day($0.start, calendar) < one.day }) { return true }
        let own = Set(Ahead.own(one.title)), titles = blocks.map(\.title) + tasks.map(\.title)
        let exams = blocks.filter(\.tasks.isEmpty).map { ($0.title, Day($0.start, calendar)) } + tasks.compactMap { task in task.due.map { (task.title, $0) } }
        let others = exams.filter { Ahead.read($0.0, date: false) == .exam && Ahead(kind: .exam, title: $0.0, day: $0.1).key != one.key }.map { Set(Ahead.own($0.0)) }
        return titles.contains { title in
            let words = Set(Ahead.words(title)); guard Ahead.read(title, date: false) == nil, !words.isDisjoint(with: ["repasar", "repaso", "estudiar", "estudio", "preparar", "apuntes", "temario"]) else { return false }
            let shared = words.intersection(own).count
            return own.isEmpty ? !words.isDisjoint(with: ["examen", "parcial", "final"]) && others.allSatisfy { words.isDisjoint(with: $0) } : shared > 0 && others.allSatisfy { words.intersection($0).count < shared }
        }
    }
}
