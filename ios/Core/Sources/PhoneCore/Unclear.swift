import Foundation

/// Written down with something that could mean two things: «cena el viernes 14», when the 14th is no Friday. It is in the list as it was written, and
/// is asked later, once a day and all together. Nobody has to answer.
public struct Unclear: Codable, Equatable, Sendable, Identifiable {
    public var id: String, line: String, at: Date
    public init(id: String, line: String, at: Date) { self.id = id; self.line = line; self.at = at }
}
/// One of the things it could mean, to touch: «14 ene», «jueves».
public struct Meaning: Equatable, Sendable, Identifiable {
    public var id: String { label }
    public var label: String, detail: String, title: String, due: Day?, project: String
}
/// What is asked: the words that are not clear, why, and what they could be, the likeliest first.
public struct Question: Equatable, Sendable { public var words: String, why: String, meanings: [Meaning] }

extension CaptureReading {
    /// nil: it is clear, or there is nothing to choose from. Read by the same rules as when it is.
    public func question(_ line: String, now: Date, calendar: Calendar, projects: [String]) -> Question? {
        let what = whole(line, now: now, calendar: calendar, projects: projects), today = Day(now, calendar)
        guard case .list(let due) = what.target else { return nil }
        /// The line with `words` said another way, if that way is clear.
        func read(_ words: String, as way: String) -> (title: String, day: Day)? {
            guard let place = line.range(of: words) else { return nil }
            let read = whole(line.replacingCharacters(in: place, with: way), now: now, calendar: calendar, projects: projects)
            guard case .list(let day?) = read.target, day >= today else { return nil }
            return (read.title, day)
        }
        func meaning(_ title: String, _ day: Day) -> Meaning { Meaning(label: "\(day.day) \(Spanish.shortMonth(day))", detail: Spanish.weekday(day, calendar), title: title, due: day, project: what.project) }
        let name = "lunes|martes|mi[ée]rcoles|jueves|viernes|s[áa]bado|domingo", month = "(?: de (?:enero|febrero|marzo|abril|mayo|junio|julio|agosto|septiembre|octubre|noviembre|diciembre))?"
        if due == nil {
            // «el viernes 14», and it is a Thursday: that 14th, or the Friday nearest to it.
            if let found = Self.match("\\b(?:el |este )?(\(name)) (\\d{1,2})(\(month))\\b", line), let number = Int(found[2]), let wanted = Spanish.weekdays.firstIndex(where: { Spanish.fold($0) == Spanish.fold(found[1]) }),
               let title = read(found[0], as: "el " + found[1])?.title, let exact = Self.next(number, Spanish.months.firstIndex { !found[3].isEmpty && Spanish.fold(found[3]).hasSuffix($0) }, from: today, calendar) {
                let near = (-3...3).map { exact.adding($0, calendar) }.first { $0.weekday(calendar) == wanted + 1 }, days = [exact] + [near].compactMap { $0 }.filter { $0 >= today && $0 != exact }
                return Question(words: found[0], why: "El \(exact.day) de \(Spanish.months[exact.month - 1]) cae en \(Spanish.weekday(exact, calendar))", meanings: days.map { meaning(title, $0) })
            }
            // «el lunes o el martes».
            let one = "(?:el |este )?(?:(?:\(name))|\\d{1,2} de [a-z]+)|(?:pasado )?ma[ñn]ana|hoy"
            if let found = Self.match("(?<![\\wáéíóúñ])(\(one)) (?:o|u) (\(one))(?![\\wáéíóúñ])", line) {
                let days = [found[1], found[2]].compactMap { read(found[0], as: $0) }.sorted { $0.day < $1.day }
                if days.count == 2, days[0].day != days[1].day { return Question(words: found[0], why: "¿Cuál de los dos?", meanings: days.map { meaning($0.title, $0.day) }) }
            }
        }
        guard what.project.isEmpty else { return nil }
        // A long word of a project's name, that is not all of it: it may be that one.
        let words = Self.long(what.title), near = projects.filter { !Set(words.map(\.fold)).isDisjoint(with: Self.long($0).map(\.fold)) }
        guard (1...2).contains(near.count), let said = words.first(where: { word in near.contains { Self.long($0).contains { $0.fold == word.fold } } }) else { return nil }
        return Question(words: said.word, why: near.count == 1 ? "¿Es de este proyecto?" : "¿De qué proyecto?", meanings: near.map { Meaning(label: $0, detail: "proyecto", title: what.title, due: due, project: $0) })
    }
    /// The next time that number comes round, in that month if it says which. nil: there is none («30 de febrero»).
    private static func next(_ number: Int, _ month: Int?, from today: Day, _ calendar: Calendar) -> Day? {
        (0...400).lazy.map { today.adding($0, calendar) }.first { $0.day == number && (month == nil || $0.month == month! + 1) }
    }
    private static func long(_ text: String) -> [(word: String, fold: String)] { text.split { !$0.isLetter && !$0.isNumber }.filter { $0.count > 4 }.map { (String($0), Spanish.fold(String($0))) } }
    private static func match(_ pattern: String, _ line: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive), let found = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { return nil }
        return (0..<found.numberOfRanges).map { Range(found.range(at: $0), in: line).map { String(line[$0]) } ?? "" }
    }
}
extension Agenda {
    /// What is worth asking now: not what was just written, and only while it is still to be done as it was.
    public func toClear(now: Date, _ calendar: Calendar, with reader: CaptureReading) -> [(unclear: Unclear, task: TaskEntry, question: Question)] {
        guard later.map({ Day($0, calendar) < Day(now, calendar) }) ?? true else { return [] }
        return (unclear ?? []).compactMap { one in
            guard now.timeIntervalSince(one.at) > 1800, let task = task(one.id), !task.done, task.due == nil || task.project.isEmpty,
                  var question = reader.question(one.line, now: one.at, calendar: calendar, projects: projects) else { return nil }
            question.meanings.removeAll { $0.due.map { $0 < Day(now, calendar) } ?? false }
            return question.meanings.isEmpty ? nil : (one, task, question)
        }
    }
    /// `meaning` nil: as it is.
    public mutating func clear(_ one: Unclear, as meaning: Meaning?) {
        unclear?.removeAll { $0.id == one.id }
        guard let meaning, task(one.id) != nil else { return }
        rename(one.id, meaning.title); setDue(one.id, meaning.due); if !meaning.project.isEmpty { setProject(one.id, meaning.project) }
    }
    /// Another day: they stay in the list, and are asked again tomorrow.
    public mutating func clearLater(_ now: Date) { later = now }
    mutating func note(unclear line: String, _ id: String, now: Date, _ calendar: Calendar, with reader: CaptureReading) {
        var all = (unclear ?? []).filter { $0.id != id && task($0.id) != nil }
        if reader.question(line, now: now, calendar: calendar, projects: projects) != nil { all.append(Unclear(id: id, line: line, at: now)) }
        if all != unclear ?? [] { unclear = all }
    }
}
