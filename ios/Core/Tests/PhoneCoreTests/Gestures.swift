import Foundation
@testable import PhoneCore

/// What Ángel's fingers can do to the agenda, at random: the same calls as `DayModel`, the widget, Siri and the share sheet.
struct Fingers {
    var dice: Dice, serial = 0
    /// Of the notice on screen: its «Deshacer», which stays there while other things are touched.
    var undo: AgendaUndo?
    /// Texts taken away on purpose.
    var binned = Set<String>()
    /// Every text written, by the thing it belongs to.
    var written: [(id: String, text: String)] = []
    init(_ seed: Int) { dice = Dice(seed) }

    func texts(_ a: Agenda) -> Set<String> { Set(a.tasks.map(\.title) + a.blocks.filter { !$0.isEvent }.map(\.title) + a.reminders.map(\.title)) }
    mutating func word(_ kind: String) -> String { serial += 1; return "\(kind) \(serial)" }
    mutating func day(_ today: Day, _ calendar: Calendar) -> Day { today.adding(dice.roll(9) - 2, calendar) }
    mutating func hour(_ day: Day, _ calendar: Calendar) -> Date { day.at(minutes: dice.roll(96) * 15, calendar) }

    /// One change as `DayModel.change` makes it. Returns its name; nil when there was nothing to do.
    mutating func touch(_ a: inout Agenda, now: Date, _ calendar: Calendar) -> String? {
        a.settle(now: now, calendar)
        if let undo, dice.chance(18) { let had = texts(a); undo.apply(to: &a, now: now); self.undo = nil; binned.formUnion(had.subtracting(texts(a))); return "deshacer" }
        let before = a, today = Day(now, calendar)
        var name = "", says = true
        let ahead = a.blocks.filter { !$0.isEvent && [.planned, .due, .missed].contains($0.phase(at: now)) }.randomElement(using: &dice)
        let open = a.pending(at: now).randomElement(using: &dice), running = a.running(at: now)
        switch dice.roll(22) {
        case 0, 1:
            guard let block = ahead else { return nil }
            let to = dice.chance(75) ? today : day(today, calendar)
            name = "mover \(block.title)"; a.move(block.id, to: hour(to, calendar), now: now, calendar)
        case 2:
            guard let block = dice.chance(50) ? running ?? ahead : ahead else { return nil }
            name = "estirar \(block.title)"; a.resize(block.id, to: block.projectedEnd(at: now).addingTimeInterval(Double(dice.roll(13) - 4) * 900), now: now, calendar)
        case 3, 4: guard let block = ahead else { return nil }; name = "empezar \(block.title)"; says = false; a.start(block.id, now: now, calendar)
        case 5, 6: guard running != nil else { return nil }; name = "pausar o seguir"; says = false; widget(&a, now, calendar)
        case 7: guard running != nil else { return nil }; name = "terminar"; a.finish(now: now, calendar)
        case 8: guard let block = ahead, block.phase(at: now) == .missed else { return nil }
            if let to = a.later(block, now: now, calendar), dice.chance(50) { name = "mover a su hueco \(block.title)"; a.moveLater(block.id, to: to, now: now, calendar) } else { name = "lo hice \(block.title)"; a.didIt(block.id) }
        case 9: guard let block = ahead else { return nil }; name = "a la lista \(block.title)"; if block.tasks.contains(where: { a.task($0)?.done == false }) { binned.insert(block.title) }; a.sendToList(block.id, due: block.tasks.isEmpty ? today : nil)
        case 10: guard let block = ahead else { return nil }; name = "quitar \(block.title)"; binned.insert(block.title); a.removeBlock(block.id)
        case 11: guard let task = open else { return nil }; name = "hecha \(task.title)"; a.complete(task.id, true)
        case 12: guard let task = ahead?.tasks.first.flatMap(a.task) else { return nil }; name = "paso \(task.title)"; says = false; a.complete(task.id, !task.done)
        case 13: guard let task = open else { return nil }; name = "fecha \(task.title)"; says = false; a.setDue(task.id, dice.chance(20) ? nil : day(today, calendar))
        case 14: guard let task = open else { return nil }; name = "prioridad \(task.title)"; says = false; a.setPriority(task.id, dice.chance(30) ? nil : 1 + dice.roll(3))
        case 15:
            guard let task = open else { return nil }
            let title = word("Nombre"); name = "\(task.title) → \(title)"; says = false; binned.insert(task.title); written.append((task.id, title)); a.rename(task.id, title)
        case 16: guard let task = open else { return nil }; name = "borrar \(task.title)"; binned.insert(task.title); a.removeTask(task.id)
        case 17: guard let reminder = a.reminders.randomElement(using: &dice) else { return nil }; name = "quitar \(reminder.title)"; binned.insert(reminder.title); a.removeReminder(reminder.id)
        case 18, 19: name = "bloque nuevo"; plan(BlockPlan(start: hour(dice.chance(75) ? today : day(today, calendar), calendar), length: Double(1 + dice.roll(8)) * 900), &a, now, calendar)
        case 20:
            guard let block = dice.chance(30) ? running ?? ahead : ahead else { return nil }
            var edited = a.plan(for: block); name = "editar \(block.title)"
            if dice.chance(30) { edited.start = hour(today, calendar) }
            if dice.chance(30) { edited.length = Double(1 + dice.roll(8)) * 900 }
            if dice.chance(40), !edited.tasks.isEmpty { edited.tasks.remove(at: dice.roll(edited.tasks.count)) }
            binned.insert(block.title) // Another name, or the one its tasks give it.
            plan(edited, &a, now, calendar)
        default: name = "apuntar"; capture(&a, now, calendar)
        }
        // The notice of a change without words is the one there was.
        if says { undo = a == before ? nil : AgendaUndo(before: before, after: a) }
        return name
    }
    mutating func plan(_ draft: BlockPlan, _ a: inout Agenda, _ now: Date, _ calendar: Calendar) {
        var draft = draft
        let named = dice.chance(50)
        if named { draft.title = word("Bloque") }
        for task in a.pending(at: now).shuffled(using: &dice).prefix(dice.roll(3)) where !draft.tasks.contains(task.id) { draft.tasks.append(task.id) }
        if dice.chance(40) { let task = TaskEntry(id: "f\(serial)-\(dice.roll(1_000_000))", title: word("Paso")); draft.fresh.append(task); draft.tasks.append(task.id) }
        guard let made = a.save(draft, now: now, calendar) else { return }
        for task in draft.fresh { written.append((task.id, task.title)) }
        if named, a.block(made.id)?.title == draft.title { written.append((made.id, draft.title)) }
    }
    /// From the field, Siri or another app.
    mutating func capture(_ a: inout Agenda, _ now: Date, _ calendar: Calendar) {
        a.settle(now: now, calendar)
        let title = word("Apunte"), today = Day(now, calendar), had = Set(a.tasks.map(\.id) + a.blocks.map(\.id) + a.reminders.map(\.id))
        let targets: [CaptureTarget] = [.list(nil), .list(day(today, calendar)), .calendar(today.adding(dice.roll(3), calendar), minutes: dice.roll(96) * 15, duration: 60), .remember(day(today, calendar))]
        let link = dice.chance(30) ? URL(string: "https://example.com/\(serial)") : nil
        a.capture(Understanding(title: title, project: "", target: targets[dice.roll(4)], parts: [], notice: nil, link: link), now: now, calendar)
        for id in a.tasks.filter({ $0.title == title }).map(\.id) + a.blocks.filter({ $0.title == title }).map(\.id) + a.reminders.filter({ $0.title == title }).map(\.id) where !had.contains(id) { written.append((id, title)) }
    }
    func widget(_ a: inout Agenda, _ now: Date, _ calendar: Calendar) {
        if a.running(at: now)?.openPause == nil { a.pause(now: now, calendar) } else { a.resume(now: now, calendar) }
    }

    /// Where a story starts: an ordinary morning, just before midnight or the new year, and the nights Spain changes the clock.
    static let starts = ["2026-12-21T09:00:00+01:00", "2026-12-21T22:40:00+01:00", "2026-12-31T23:10:00+01:00", "2027-03-28T00:20:00+01:00", "2027-10-31T00:50:00+02:00", "2027-10-31T22:30:00+01:00"]
    static let zones = ["Europe/Madrid", "Atlantic/Canary", "America/New_York", "Asia/Tokyo"]
    static func start(_ seed: Int) -> Date { ISO8601DateFormatter().date(from: starts[seed % starts.count])! }
    /// Mostly minutes; now and then, hours in a pocket.
    mutating func wait() -> TimeInterval { dice.chance(8) ? Double(1 + dice.roll(9)) * 3600 : Double(dice.roll(1500)) }
}

/// `SYNC_SEEDS=4000` tells that many stories, a part for each processor; without it, a few.
func seeds(_ few: Int) -> Range<Int> {
    let environment = ProcessInfo.processInfo.environment
    let from = environment["SYNC_FROM"].flatMap(Int.init) ?? 0
    return from..<(from + (environment["SYNC_SEEDS"].flatMap(Int.init) ?? few))
}
let traced = ProcessInfo.processInfo.environment["SYNC_TRACE"] != nil
