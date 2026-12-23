import XCTest
@testable import PhoneCore

/// The phone alone: any gestures, at any hour, and what must hold after each one.
final class AgendaStoryTests: XCTestCase {
    /// An hour counted once: what the clock went by while something was running.
    private func tell(_ seed: Int) throws {
        var fingers = Fingers(seed), now = Fingers.start(seed), calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        var agenda = Agenda.sample(now: now, calendar)
        for i in agenda.blocks.indices where !agenda.blocks[i].isEvent { agenda.blocks[i].work = nil }
        let events = agenda.blocks.filter(\.isEvent)
        var log: [String] = []
        for _ in 0..<60 {
            let later = now.addingTimeInterval(fingers.wait())
            if fingers.dice.chance(2) { calendar.timeZone = TimeZone(identifier: Fingers.zones[fingers.dice.roll(4)])! }
            // Time goes by.
            let was = agenda, running = agenda.running(at: now), counted = total(agenda, now)
            agenda.settle(now: later, calendar)
            let expected = running.map { $0.openPause != nil ? 0 : max(0, min(later, $0.end).timeIntervalSince(now)) } ?? 0
            try need(abs(total(agenda, later) - counted - expected) < 1, "de \(now) a \(later) pasan \(expected) s de trabajo y se cuentan \(total(agenda, later) - counted)\n\(log.suffix(8))\n\(was.blocks.filter { $0.work != nil })")
            now = later
            let before = agenda
            guard let name = fingers.touch(&agenda, now: now, calendar) else { continue }
            log.append("\(now.formatted(.iso8601)) \(name)")
            if traced { print(log.last!) }
            try check(before, agenda, events, fingers, now, name, log)
        }
    }
    private func total(_ agenda: Agenda, _ now: Date) -> TimeInterval { agenda.blocks.reduce(0) { $0 + $1.workedTime(at: now) } }
    private func texts(_ agenda: Agenda) -> Set<String> { Set(agenda.tasks.map(\.title) + agenda.blocks.filter { !$0.isEvent }.map(\.title) + agenda.reminders.map(\.title)) }

    private func check(_ before: Agenda, _ after: Agenda, _ events: [Block], _ fingers: Fingers, _ now: Date, _ name: String, _ log: [String]) throws {
        let story = "\(log.suffix(10).joined(separator: "\n"))"
        for ids in [after.tasks.map(\.id), after.blocks.map(\.id), after.reminders.map(\.id)] { try need(Set(ids).count == ids.count, "dos veces lo mismo\n\(story)") }
        try need(after.blocks.filter(\.isEvent).sorted { $0.id < $1.id } == events.sorted { $0.id < $1.id }, "un evento de otros ha cambiado\n\(story)")
        try need(after.blocks.filter { [.running, .paused].contains($0.phase(at: now)) }.count <= 1, "dos bloques en marcha\n\(story)")
        if name != "deshacer" {
            let lost = texts(before).subtracting(texts(after)).subtracting(fingers.binned).subtracting(["Bloque de trabajo"] + before.projects)
            try need(lost.isEmpty, "desaparece \(lost)\n\(story)")
            for old in before.blocks where old.phase(at: now) == .done { try need(after.block(old.id)?.work == old.work && after.block(old.id)?.start == old.start && after.block(old.id)?.end == old.end, "lo trabajado cambia: \(old.title)\n\(story)") }
            if !name.hasPrefix("lo hice") { try need(abs(total(after, now) - total(before, now)) < 1, "un gesto cambia el tiempo trabajado \(total(before, now)) → \(total(after, now))\n\(before.blocks.filter { b in after.block(b.id)?.workedTime(at: now) != b.workedTime(at: now) })\n\(after.blocks.filter { b in before.block(b.id)?.workedTime(at: now) != b.workedTime(at: now) })\n\(story)") }
        }
        // A task whose block has gone, or that never had one, is in the list.
        for task in after.tasks where !task.done { try need(after.pending(at: now).contains { $0.id == task.id } || after.blocks.contains { $0.tasks.contains(task.id) }, "\(task.title) no se ve\n\(story)") }
        // The same thing is not both a block and the task it turned into.
        for block in after.blocks { try need(after.task("t-" + block.id) == nil, "\(block.title) está en el día y en la lista\n\(story)") }
    }

    /// The app, the widget and the share sheet, each with its own store, on the same file at the same time.
    func testStoriesOfOneFileForThree() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), url = folder.appendingPathComponent("agenda.json")
        defer { try? FileManager.default.removeItem(at: folder) }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        for seed in seeds(8) {
            try? FileManager.default.removeItem(at: url)
            let start = Fingers.start(seed), sample = Agenda.sample(now: start, calendar), days = calendar, lock = NSLock()
            nonisolated(unsafe) var written: [String] = [], failed: [String] = []
            DispatchQueue.concurrentPerform(iterations: 3) { who in
                let store = FileAgendaStore(url: url) { sample }
                var fingers = Fingers(seed * 3 + who); fingers.serial = who * 1000
                for n in 0..<25 {
                    let now = start.addingTimeInterval(Double(n) * 200)
                    do {
                        try store.update { a in
                            a.settle(now: now, days)
                            switch who {
                            case 0:
                                guard let block = a.blocks.filter({ !$0.isEvent && $0.work == nil }).randomElement(using: &fingers.dice) else { return }
                                if n % 5 == 0 { a.start(block.id, now: now, days) } else { a.move(block.id, to: fingers.hour(Day(now, days), days), now: now, days) }
                            case 1: if a.running(at: now) != nil { fingers.widget(&a, now, days) }
                            default: fingers.capture(&a, now, days)
                            }
                        }
                    } catch { lock.withLock { failed.append("\(error)") } }
                }
                lock.withLock { written += fingers.written.map(\.text) }
            }
            let end = try FileAgendaStore(url: url).read(), there = Set(end.tasks.map(\.title) + end.blocks.map(\.title) + end.reminders.map(\.title))
            XCTAssertEqual(written.filter { !there.contains($0) }, [], "semilla \(seed)"); XCTAssertEqual(failed, []); XCTAssertGreaterThanOrEqual(written.count, 25)
            for ids in [end.tasks.map(\.id), end.blocks.map(\.id), end.reminders.map(\.id)] { XCTAssertEqual(Set(ids).count, ids.count, "semilla \(seed)") }
            XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.contains("ilegible") })
        }
    }
    func testStoriesOfOnePhone() {
        var failures = 0
        for seed in seeds(120) {
            do { try tell(seed) } catch { failures += 1; XCTFail("semilla \(seed): \((error as NSError).domain)"); if failures > 3 { return } }
        }
    }
    /// The notice's «Deshacer» gives back exactly what there was, and keeps whatever was changed meanwhile.
    func testStoriesOfUndo() {
        var failures = 0
        for seed in seeds(120) {
            var fingers = Fingers(seed), calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
            let now = Fingers.start(seed); var agenda = Agenda.sample(now: now, calendar)
            for _ in 0..<12 {
                let before = agenda; fingers.undo = nil
                guard let name = fingers.touch(&agenda, now: now, calendar), let undo = fingers.undo, name != "deshacer" else { continue }
                var back = agenda; undo.apply(to: &back, now: now)
                if back != before { failures += 1; XCTFail("semilla \(seed): deshacer «\(name)» no devuelve lo que había") }
                // The Mac or the widget changes something else in between.
                var mixed = agenda; mixed.tasks.append(TaskEntry(id: "mac", title: "Del Mac")); mixed.reminders.append(Reminder(id: "mac", title: "Del Mac", day: Day(now, calendar)))
                let other = mixed.tasks.indices.filter { i in before.tasks.contains(mixed.tasks[i]) }.randomElement(using: &fingers.dice)
                if let other { mixed.tasks[other].title = "Cambiada en el Mac" }
                let id = other.map { mixed.tasks[$0].id }
                undo.apply(to: &mixed, now: now)
                if mixed.task("mac") == nil || mixed.reminders.last?.id != "mac" || id.map({ mixed.task($0)?.title != "Cambiada en el Mac" }) ?? false { failures += 1; XCTFail("semilla \(seed): deshacer «\(name)» se lleva lo del Mac") }
                if mixed.blocks != before.blocks { failures += 1; XCTFail("semilla \(seed): deshacer «\(name)» con otra cosa cambiada no devuelve el día") }
                if failures > 3 { return }
            }
        }
    }
}
