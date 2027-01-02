import CaptureDomain
import DayDomain
import Foundation
import TasksDomain

/// One line, one thing. A sentence with several is several only when each says what to do by itself («llamar a Marta, comprar pan y pagar la
/// luz»): one too many together is better than one badly cut.
public enum CaptureLines {
    /// What is read whole is not cut here: whoever reads it knows better where one thing ends.
    nonisolated(unsafe) public static var whole: @Sendable (String) -> Bool = { _ in false }
    public static func split(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).flatMap { line in let line = bare(String(line)); return whole(line) ? [line] : phrases(line) }.filter { !$0.isEmpty }
    }
    /// Without the mark of a list: «- pan», «2. luz».
    private static func bare(_ line: String) -> String {
        let line = line.trimmingCharacters(in: .whitespaces)
        guard let mark = line.firstMatch(of: #/^(?:[\-•*–]\s+|\d{1,2}[.)]\s+)/#) else { return line }
        return String(line[mark.range.upperBound...]).trimmingCharacters(in: .whitespaces)
    }
    private static func phrases(_ line: String) -> [String] {
        guard !line.contains(where: { "«»\"“”/#".contains($0) }) else { return [line] }
        var pieces: [Substring] = [], start = line.startIndex
        for cut in line.matches(of: #/\s*[,;.]\s+(?:y\s+|e\s+)?|\s+(?:y|e)\s+/#) where cut.range.lowerBound >= start {
            let before = line[start..<cut.range.lowerBound], stop = line[cut.range].contains(".")
            // With one word («preparar y enviar») or two actions («hacer el resumen para enviar») it is not sure to be another thing.
            guard before.split(separator: " ").count > 1, doing(before) == 1, let next = line[cut.range.upperBound...].split(separator: " ").first,
                  stop || next.first?.isLowercase == true, action(next, begins: true) else { continue }
            pieces.append(before); start = cut.range.upperBound
        }
        guard !pieces.isEmpty else { return [line] }
        return (pieces + [line[start...]]).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " .,;")) }.map { $0.prefix(1).uppercased() + $0.dropFirst() }
    }
    /// How many actions it says, when it begins with one; 0 when it does not.
    private static func doing(_ piece: Substring) -> Int {
        let words = piece.split(separator: " ")
        guard let first = words.first, action(first, begins: true) else { return 0 }
        return 1 + words.dropFirst().filter { action($0, begins: false) }.count
    }
    private static let names: Set<String> = ["lugar", "hogar", "mujer", "ayer", "taller", "bar", "mar", "par", "azucar", "dolar", "alquiler", "placer", "lunar", "collar", "celular", "escolar", "familiar",
        "militar", "popular", "particular", "regular", "similar", "solar", "cualquier", "primer", "tercer", "auxiliar", "titular", "ejemplar", "pilar", "altar", "bazar", "lider", "poster", "master", "chofer",
        "super", "ser", "poder", "deber", "anterior", "mayor", "flor", "olor", "color", "elixir", "nadir", "caviar", "calamar", "manjar", "pajar", "lagar", "hangar", "radar", "nectar", "revolver", "caracter", "canter"]
    /// An infinitive, that says what to do. With «lo», «la» behind it speaks of what was said before, and is not another thing.
    private static func action(_ word: Substring, begins: Bool) -> Bool {
        let word = word.trimmingCharacters(in: .punctuationCharacters)
        guard begins || word.first?.isLowercase == true else { return false }
        let plain = Spanish.fold(word)
        if plain == "ir" { return begins }
        guard plain.count > 2, !names.contains(plain) else { return false }
        return plain.wholeMatch(of: #/[a-zñ]*(?:ar|er|ir)(?:me|te|nos)?/#) != nil
    }
}

/// What is being written down, from the first letter: kept on this phone as it is typed, and each line in the list as soon as it is finished.
/// Writing on over a line changes what it made; it does not make another.
public struct CaptureSession: Codable, Equatable, Sendable {
    public struct Made: Codable, Equatable, Sendable, Identifiable {
        public var id: String, line: String, title: String, place: String
        /// Read whole (`understood`): all it became, and for what plan. `waits`: it is being read.
        public var parts: [String]?, plan: String?, waits: Bool?
    }
    public var text: String
    public private(set) var made: [Made] = []
    /// The line as it was, while one that was finished is being changed.
    public private(set) var changing: String?
    public init(_ text: String = "") { self.text = text }
    /// All that there is of it in the agenda.
    public var ids: [String] { made.flatMap { $0.parts ?? [$0.id] } }
    public var isEmpty: Bool { made.isEmpty && text.allSatisfy(\.isWhitespace) }

    /// Brings `agenda` to what is written. `finished`: nothing more is coming. Until then the line under the cursor waits, kept only in the session: half
    /// written it would go out to the lists («Llamar a M»), or move the day for nothing («a las 1…»).
    @discardableResult public mutating func write(to agenda: inout Agenda, finished: Bool, with reader: CaptureReading, now: Date, _ calendar: Calendar) -> [CapturePreview] {
        let lines = CaptureLines.split(text), open = finished || text.last?.isNewline != false ? nil : lines.indices.last
        var left = made, kept: [Int: Made] = [:]
        // The same words are the same thing, wherever they are now.
        for (i, line) in lines.enumerated() { if let at = left.firstIndex(where: { $0.line == line }) { kept[i] = left.remove(at: at) } }
        var next: [Made] = [], cards: [CapturePreview] = []
        for (i, line) in lines.enumerated() {
            if let same = kept[i] { next.append(same); continue }
            // To be read whole, it is kept with every word: what the field would take out of it may be what matters.
            let what = CaptureLines.whole(line) ? Understanding(title: line, project: "", target: .list(nil), parts: []) : reader.whole(line, now: now, calendar: calendar, projects: agenda.projects)
            if i == open { if !left.isEmpty { next.append(left.removeFirst()) }; continue }
            // What this line was before being changed. Its task goes on being the same one.
            let old = left.isEmpty ? nil : left.removeFirst()
            // How often is said only when it is made: said another way, it is made again. One that he made repeat somewhere else stays, on its own day.
            // Of another project it is another task too: nothing changes the project of one that the Mac has already.
            if let old, old.parts == nil, case .list(let due) = what.target, let task = agenda.task(old.id), !task.done, what.repeats == task.rule, task.rule == nil || task.repeats == true,
               task.rule == nil && task.repeats == true || reader.whole(old.line, now: now, calendar: calendar, projects: agenda.projects).project == what.project {
                agenda.rename(old.id, what.title); if task.repeats != true { agenda.setDue(old.id, due) }
                agenda.note(unclear: line, old.id, now: now, calendar, with: reader)
                let card = CapturePreview(list: due, repeats: task.rule.flatMap(TaskRule.init), now: now, calendar)
                next.append(Made(id: old.id, line: line, title: what.title, place: card.saved)); cards.append(card); continue
            }
            if let old { agenda.drop(old) }
            let had = agenda.ids, card = agenda.capture(what, now: now, calendar), before = next.last?.id
            // A block that carries a task is two: the block is what was written.
            guard let id = agenda.blocks.last(where: { !had.contains($0.id) })?.id ?? agenda.ids.subtracting(had).first else { continue }
            agenda.note(unclear: line, id, now: now, calendar, with: reader)
            // In the list as they were written, not the other way round.
            if let from = agenda.tasks.firstIndex(where: { $0.id == id }), let after = agenda.tasks.firstIndex(where: { $0.id == before }), from < after {
                let task = agenda.tasks.remove(at: from); agenda.tasks.insert(task, at: after)
            }
            next.append(Made(id: id, line: line, title: what.title, place: card.saved)); cards.append(card)
        }
        for gone in left { agenda.drop(gone) }
        made = next
        return cards
    }
    // MARK: The line under the cursor, and the ones above it

    public var current: String {
        get { text.lastIndex(where: \.isNewline).map { String(text[text.index(after: $0)...]) } ?? text }
        set { text = String(text.dropLast(current.count)) + newValue }
    }
    private var above: String { String(text.dropLast(current.count)) }
    /// What is finished, each with what it made.
    public var finished: ArraySlice<Made> { made.prefix(CaptureLines.split(above).count) }
    /// False: there was nothing to finish.
    @discardableResult public mutating func finishLine() -> Bool {
        guard current.contains(where: { !$0.isWhitespace }) else { return false }
        text += "\n"; changing = nil; return true
    }
    /// A line that was finished, again under the cursor. nil: the last one, as when rubbing out from an empty line.
    public mutating func reopen(_ one: Made? = nil) {
        finishLine()
        var lines = finished.map(\.line)
        guard let line = one?.line ?? lines.last else { return }
        if let at = lines.lastIndex(of: line) { lines.remove(at: at) } else if let one { made.append(one) }
        text = lines.map { $0 + "\n" }.joined() + line; changing = line
    }
    /// Out without the line under the cursor. One that was there already stays as it was. False: there was nothing before it.
    @discardableResult public mutating func leaveLine() -> Bool {
        current = changing ?? ""; defer { changing = nil }; return changing != nil
    }
    public mutating func remove(_ one: Made) {
        let now = current; var lines = finished.map(\.line)
        if let at = lines.lastIndex(of: one.line) { lines.remove(at: at) }
        text = lines.map { $0 + "\n" }.joined() + now
    }
    /// What the line under the cursor would be, said as it is written.
    public func preview(over agenda: Agenda, with reader: CaptureReading, now: Date, _ calendar: Calendar) -> [(jotted: Jotted, card: CapturePreview)] {
        var copy = agenda, line = CaptureSession(current)
        for one in made.dropFirst(finished.count) { copy.drop(one) }
        let cards = line.write(to: &copy, finished: true, with: reader, now: now, calendar)
        return zip(line.made, cards).compactMap { one, card in copy.jotted(one.id, now: now, calendar).map { ($0, card) } }
    }
    /// It has been read: each thing where it goes, in place of the line.
    public mutating func understood(_ id: String, _ result: Agenda.Sensed?) {
        guard let i = made.firstIndex(where: { $0.id == id }) else { return }
        made[i].waits = nil
        guard let result else { return }
        made[i].id = result.parts.first ?? id; made[i].parts = result.parts; made[i].plan = result.plan; made[i].title = result.title; made[i].place = result.said
    }
    public mutating func waits(_ id: String) { if let i = made.firstIndex(where: { $0.id == id }) { made[i].waits = true } }
    /// Badly understood: as he said it, one thing. `id`: the one it has now in the list.
    public mutating func asSaid(_ one: Made, _ id: String) {
        guard let i = made.firstIndex(where: { $0.id == one.id }) else { return }
        made[i].id = id; made[i].parts = nil; made[i].plan = nil; made[i].title = one.line; made[i].place = ""
    }
    /// «Llamar a Marta. Al calendario…», or how many.
    public var said: String { made.count == 1 ? made[0].place.isEmpty ? "Apuntado" : made[0].place : "\(ids.count) cosas apuntadas" }
}
extension CaptureReading {
    /// Never nothing: «mañana», alone, is kept as it was written.
    public func whole(_ line: String, now: Date, calendar: Calendar, projects: [String]) -> Understanding {
        var what = read(line, now: now, calendar: calendar, projects: projects)
        if what.target == .nothing { what = Understanding(title: line, project: "", target: .list(nil), parts: []) }
        // Its whole name, said once and no other's: then it is clear.
        if what.project.isEmpty, case .list = what.target {
            let words = Self.words(what.title), said = projects.filter { let name = Self.words($0); return !name.isEmpty && words.windows(of: name.count).contains { $0 == name } }
            if said.count == 1 { what.project = said[0] }
        }
        return what
    }
    private static func words(_ text: String) -> [String] { Spanish.fold(text).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
}
/// Something written down, in the shape of where it lives: with an hour, a block of its colour; without, a line with its circle.
public struct Jotted: Codable, Hashable, Identifiable, Sendable {
    public var id: String, title: String
    /// «Mañana, 10:00», «El lunes», or nothing.
    public var place: String
    /// The same in a sentence: «Mañana a las 10:00», «Para el lunes», «A la lista».
    public var said: String
    public var project: String
    /// The hour that gives the colour; nil without one.
    public var hour: Double?
}
extension Agenda {
    public func jotted(_ id: String, now: Date, _ calendar: Calendar) -> Jotted? {
        let today = Day(now, calendar)
        func when(_ day: Day) -> String { Spanish.when(day, today: today, calendar).capitalizedFirst }
        if let block = block(id) {
            let day = Day(block.start, calendar), left = day.days(since: today, calendar), clock = Spanish.clock(block.start, calendar)
            let short = (2...6).contains(left) ? String(Spanish.weekday(day, calendar).prefix(3)).capitalizedFirst : when(day)
            return Jotted(id: id, title: block.title, place: short + ", " + clock, said: when(day) + " a las " + clock, project: block.project, hour: DayColor.hour(of: block.start, calendar: calendar))
        }
        if let task = task(id) { return Jotted(id: id, title: task.title, place: task.due.map(when) ?? "", said: (task.repeats == true ? task.rule.flatMap(TaskRule.init) : nil)?.spanish.capitalizedFirst ?? task.due.map { "Para " + Spanish.when($0, today: today, calendar) } ?? "A la lista", project: task.project) }
        return reminders.first { $0.id == id }.map { Jotted(id: id, title: $0.title, place: when($0.day), said: "Te aviso " + Spanish.when($0.day, today: today, calendar), project: "") }
    }
}
/// What takes back what was written that time, also from another process: what it made goes, and who made room for it returns if nobody has moved it since.
public struct JottedUndo: Codable, Equatable, Sendable {
    public struct Move: Codable, Equatable, Sendable { var id: String, from: Date, to: Date }
    public private(set) var made: [String]
    var moved: [Move]
    public init(_ made: [String], before: Agenda?, after: Agenda) {
        self.made = made
        moved = (before?.blocks ?? []).compactMap { old in after.block(old.id).flatMap { $0.start != old.start ? Move(id: old.id, from: old.start, to: $0.start) : nil } }
    }
    /// The day as it would be had `made` never been written, and nothing else: what came from the Mac meanwhile stays. `steps`: each time it was saved.
    public static func without(_ made: [String], _ steps: [JottedUndo], in agenda: Agenda) -> Agenda {
        var agenda = agenda; JottedUndo(made, before: nil, after: agenda).apply(to: &agenda)
        steps.reversed().forEach { $0.apply(to: &agenda) }
        return agenda
    }
    public func apply(to agenda: inout Agenda) {
        made.forEach { agenda.drop($0) }
        for move in moved { if let i = agenda.blocks.firstIndex(where: { $0.id == move.id && $0.start == move.to && $0.work == nil }) { let long = agenda.blocks[i].end.timeIntervalSince(move.to); agenda.blocks[i].start = move.from; agenda.blocks[i].end = move.from.addingTimeInterval(long) } }
    }
}
private extension Array {
    func windows(of size: Int) -> [[Element]] { size > count ? [] : (0...(count - size)).map { Array(self[$0..<$0 + size]) } }
}
extension Agenda {
    public mutating func drop(_ one: CaptureSession.Made) { (one.parts ?? [one.id]).forEach { drop($0) } }
    /// Takes away what was written down, whatever it became.
    public mutating func drop(_ id: String) {
        if plan(id) != nil { removePlan(id) } else if let block = block(id) { let own = block.tasks.filter { task($0)?.title == block.title }; removeBlock(id); own.forEach { removeTask($0) } }
        else if task(id) != nil { removeTask(id) } else if reminders.contains(where: { $0.id == id }) { removeReminder(id) }
    }
}
