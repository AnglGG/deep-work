import Foundation
@testable import TasksDomain

/// SplitMix64: the same seed is the same story.
private struct Dice: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: Int) { state = UInt64(seed); state = next() ^ 0xD1B54A32D192ED03 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func roll(_ n: Int) -> Int { Int.random(in: 0..<n, using: &self) }
    mutating func chance(_ percent: Int) -> Bool { roll(100) < percent }
}
private func need(_ ok: Bool, _ what: @autoclosure () -> String) throws { if !ok { throw NSError(domain: what(), code: 1) } }

/// Todoist (or Notion, that does not know a repeated create) with the network, the answers and the app failing at any moment, and Ángel editing there too.
private final class Story {
    let h: Harness, notion: Bool
    var dice: Dice, serial = 0, log: [String] = [], stats: [String: Int] = [:], rough = true
    /// The ledger as it was when a request left: what a new process finds if the app dies before the answer.
    var left: Data?
    /// Deleted in Todoist itself.
    var gone = Set<String>()

    init(_ seed: Int, _ root: URL, notion: Bool) throws {
        h = try Harness(root, "story"); dice = Dice(seed); self.notion = notion; h.source.idempotentCreates = !notion; h.source.doubtsCreates = notion
        // An ordinary morning, just before midnight, and the nights Spain changes the clock.
        h.now = Harness.date(["2026-12-21T09:00:00Z", "2026-12-21T23:40:00Z", "2027-03-28T00:30:00Z", "2027-10-31T00:30:00Z"][seed % 4])
        for i in 0..<4 { h.source.seed("s\(i)", title: "Tarea \(i)", due: i % 2 == 0 ? day(i) : nil) }
    }
    func note(_ what: String) { log.append("\(h.now.formatted(.iso8601)) \(what)") }
    func day(_ n: Int) -> TaskDue { TaskDue(date: TaskDates.day(h.now.addingTimeInterval(Double(n) * 86400), calendar: Harness.calendar)) }
    /// Before each request: what fails in this one.
    func weather() {
        h.source.applyErrors = []; h.source.lostResponses = []; h.source.readErrors = []
        guard rough else { h.source.beforeApply = nil; return }
        if dice.chance(20) { h.source.applyErrors = Array(repeating: .network("sin red"), count: 1 + dice.roll(4)) }
        if dice.chance(20) { h.source.lostResponses = Array(repeating: .network("respuesta perdida"), count: 1 + dice.roll(4)) }
        if dice.chance(15) { h.source.readErrors = Array(repeating: .network("sin red"), count: 1 + dice.roll(4)) }
        left = nil
        h.source.beforeApply = { [unowned self] in left = try? Data(contentsOf: h.engine.store.fileURL) }
    }
    func confirm(_ title: String, _ writes: [TaskWrite]) async throws {
        weather(); let unit = TaskWriteUnit(title: title, writes: writes); note("pide \(title)")
        await h.engine.confirm(units: [unit]); try die()
    }
    /// The app dies with the request sent and its answer not written down.
    func die() throws {
        guard rough else { return }
        if let left, dice.chance(25) { try left.write(to: h.engine.store.fileURL); _ = try h.restart(); note("muere con la petición fuera"); stats["muertes", default: 0] += 1 }
        else if dice.chance(8) { _ = try h.restart(); note("reinicio") }
        left = nil
    }
    func step() async throws {
        h.now.addTimeInterval(Double(dice.chance(8) ? 3600 * (1 + dice.roll(9)) : dice.roll(400))); serial += 1
        let task = h.engine.store.items.filter { !$0.completed }.sorted { $0.id < $1.id }.randomElement(using: &dice)
        switch dice.roll(14) {
        case 0, 1: try await confirm("Nueva \(serial)", [TaskWrite(.create(title: "Nueva \(serial)", due: dice.chance(50) ? day(dice.roll(5)) : nil, origin: .todoist, parent: nil))])
        case 2: if let task { try await confirm("Nombre \(serial)", [TaskWrite(.setTitle("Nombre \(serial)"), taskID: task.id)]) }
        case 3: if let task { let to = day(dice.roll(6)); try await confirm("Fecha \(serial)", [TaskWrite(.setDue(to), taskID: task.id)]) }
        case 4: if let task { try await confirm("Hecha \(serial)", [TaskWrite(.complete, taskID: task.id)]) }
        case 5: if let task { try await confirm("Borrar \(serial)", [TaskWrite(.delete, taskID: task.id)]) }
        case 6: if let task { try await confirm("Dos \(serial)", [TaskWrite(.setTitle("Nombre \(serial)"), taskID: task.id), TaskWrite(.setPriority(1 + dice.roll(3)), taskID: task.id)]) }
        case 7, 8:
            guard let unit = h.engine.units.suffix(4).randomElement(using: &dice) else { return }
            weather(); note("deshace \(unit.title)"); await h.engine.undo(unitID: unit.id); stats["deshacer", default: 0] += 1; try die()
        case 9: weather(); await h.engine.refresh(); try die()
        case 10: weather(); await h.engine.resume(); try die()
        default:
            // In Todoist itself.
            guard let id = h.source.remote.keys.sorted().randomElement(using: &dice) else { return }
            if dice.chance(20) { note("fuera: borra \(h.source.remote[id]!.title)"); gone.insert(h.source.remote[id]!.title); h.source.delete(id) }
            else { note("fuera: \(h.source.remote[id]!.title) → Fuera \(serial)"); h.source.edit(id) { $0.title = "Fuera \(serial)" } }
        }
    }
    func settle() async {
        rough = false; weather()
        for _ in 0..<4 { h.now.addTimeInterval(200); await h.engine.refresh(); await h.engine.resume() }
        await h.engine.refresh()
    }
    func verify() throws {
        let tale = log.suffix(18).joined(separator: "\n"), remote = h.source.remote
        // What is on screen is what Todoist has.
        func seen(_ list: [TaskItem]) -> [String] { list.map { "\($0.originID) \($0.title) \($0.due?.date ?? "-") \($0.completed) \($0.priority)" }.sorted() }
        try need(seen(h.engine.store.items) == seen(Array(remote.values)), "no acaban iguales:\n\(seen(h.engine.store.items))\n\(seen(Array(remote.values)))\n\(tale)")
        try need(h.engine.pending.isEmpty, "queda pendiente \(h.engine.pending.map { "\($0.title) \($0.status) \($0.writes.map { "\($0.state) deshacer \(String(describing: $0.undo)) \($0.lastError ?? "")" })" })\n\(tale)")
        for unit in h.engine.units { for write in unit.writes {
            guard case let .create(title, _, _, _, _, _, _) = write.change else { continue }
            let made = h.source.log.filter { $0 == "create:\(title)" }.count
            try need(made <= 1, "«\(title)» creada \(made) veces\n\(tale)")
            // Written once: it is there, somebody took it away, or its unit says it is not.
            guard write.undo == nil || write.undo == .conflict, [.applied, .pending, .uncertain].contains(write.state) else { continue }
            let alive = h.engine.store.item(id: write.taskID) != nil, deleted = h.engine.units.contains { $0.writes.contains { $0.taskID == write.taskID && $0.isDelete && $0.state == .applied } }
            try need(alive || deleted || !gone.isEmpty, "«\(title)» no está y nadie la borró: \(write.state) \(String(describing: write.undo)) origen \(write.originID ?? "-") tarea \(write.taskID.prefix(4)); hay \(remote.values.map { "\($0.originID) \($0.title)" }.sorted()); aquí \(h.engine.store.items.map { "\($0.id.prefix(4)) \($0.originID)" }); registro \(h.source.log.filter { $0.contains("create") || $0.contains("restore") || $0.contains("delete") || $0.contains("discard") })\n\(tale)")
        } }
        let titles = remote.values.map(\.title)
        try need(Set(titles).count == titles.count, "dos veces lo mismo: \(titles.sorted())\n\(tale)")
    }
}

func storyChecks(_ checks: Checks, _ root: URL, seeds: Int) async throws {
    let from = ProcessInfo.processInfo.environment["SYNC_FROM"].flatMap(Int.init) ?? 0
    var stats: [String: Int] = [:]
    for notion in [false, true] {
        var failures: [String] = []
        for seed in from..<from + seeds { advanced()
            let story = try Story(seed, root.appendingPathComponent("stories"), notion: notion)
            do {
                await story.h.engine.refresh()
                for _ in 0..<45 { try await story.step() }
                await story.settle(); try story.verify()
            } catch { failures.append("semilla \(seed): \((error as NSError).domain)") }
            stats.merge(story.stats, uniquingKeysWith: +)
            if failures.count > 3 { break }
        }
        if !failures.isEmpty { fputs(failures.map { String($0.prefix(2500)) }.joined(separator: "\n\n") + "\n", stderr) }
        try checks.check("\(seeds) stories of \(notion ? "Notion" : "Todoist") with the network, its answers and the app failing: nothing lost, nothing twice", failures.isEmpty)
    }
    print("stories", stats)
}
