import Foundation
import Sessions
import CalendarDomain

/// A service that answers writes only when the test says so: the ledger protocol with a write in flight, step by step.
final class HeldService: CalendarService {
    let inner = Service()
    var onChange: (CalendarChange) -> Void = { _ in }
    var held: [(fields: CalendarEvent, expected: CalendarEvent?, completion: (Result<CalendarEvent, Error>) -> Void)] = []
    var sent = 0
    var permission: CalendarPermission { inner.permission }
    var savesInBackground: Bool { true }
    func requestPermission(_ completion: @escaping (CalendarPermission) -> Void) { inner.requestPermission(completion) }
    func calendars() throws -> [CalendarOption] { try inner.calendars() }
    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent] { try inner.read(start: start, end: end, calendarIDs: calendarIDs) }
    func save(_ fields: CalendarEvent, replacing expected: CalendarEvent?) throws -> CalendarEvent { try inner.save(fields, replacing: expected) }
    func delete(_ expected: CalendarEvent) throws { try inner.delete(expected) }
    func saveInBackground(_ fields: CalendarEvent, replacing expected: CalendarEvent?, completion: @escaping (Result<CalendarEvent, Error>) -> Void) {
        sent += 1; held.append((fields, expected, completion))
    }
    /// Deletions wait too, if asked to.
    var holdsDeletions = false, deletions: [(Error?) -> Void] = [], asked = 0
    func deleteInBackground(_ expected: CalendarEvent, completion: @escaping (Error?) -> Void) throws -> Bool {
        guard holdsDeletions else { return false }
        asked += 1; deletions.append(completion); return true
    }
    /// Google answers the oldest write: it applies (or fails) and the controller hears about it.
    func answer(failing error: Error? = nil) {
        let write = held.removeFirst()
        if let error { write.completion(.failure(error)) } else { write.completion(Result { try inner.save(write.fields, replacing: write.expected) }) }
    }
}

func backgroundWriteChecks(_ checks: Checks) throws {
    func make(_ identity: String, identify: (() -> String)? = nil) throws -> (CalendarController, HeldService, any SessionsAPI, VisibleSessions, MemorySettings, Clock) {
        let settings = MemorySettings(), service = HeldService(), clock = Clock(), storage = MemorySessions()
        let sessions = try makeSessions(storage: storage, clock: clock, identify: identify ?? { identity })
        let reading = VisibleSessions(sessions)
        let calendar = try CalendarController(storage: settings, deletions: settings, service: service,
            reading: reading, metadata: sessions, clock: { Date(timeIntervalSince1970: clock.now / 1000) })
        return (calendar, service, sessions, reading, settings, clock)
    }
    func pending(_ sessions: any SessionsAPI) -> Bool {
        (sessions.records() + (sessions.snapshot().active.map { [$0] } ?? [])).contains { $0.segments?.first?.calendarSync?.values["calendarPending"] == .bool(true) }
    }

    // Start: written as pending first, sent without waiting, finished by the answer.
    do {
        let (calendar, service, sessions, reading, _, _) = try make("held-start")
        try sessions.start(objective: "Sin esperar")
        try reconcileSessions(calendar, reading)
        try checks.check("A write in flight leaves the ledger pending with its attempt, and Calendar untouched",
            service.sent == 1 && pending(sessions) && service.inner.events.isEmpty
            && sessions.snapshot().active?.segments?.first?.calendarSync?.values["calendarAttempt"] != nil)
        try reconcileSessions(calendar, reading)
        try checks.check("Another pass over an item in flight sends nothing", service.sent == 1)
        service.answer()
        try checks.check("The answer settles the ledger once", !pending(sessions) && service.inner.events.count == 1
            && sessions.snapshot().active?.segments?.first?.calendarSync?.values["calendarEvent"] != nil
            && sessions.snapshot().active?.segments?.first?.calendarSync?.values["calendarAttempt"] == nil)
    }

    // Finish while the start is in flight: the answer finds the ledger moved on and sends the final content next, in order.
    do {
        let (calendar, service, sessions, reading, _, clock) = try make("held-finish")
        try sessions.start(objective: "En orden")
        try reconcileSessions(calendar, reading)
        clock.now += 60000; try sessions.finish()
        try reconcileSessions(calendar, reading)
        try checks.check("A finish during the start's flight waits for its answer instead of racing it", service.sent == 1)
        service.answer()
        try checks.check("The answer keeps the item pending and sends the finished content as an update of the saved event",
            service.sent == 2 && pending(sessions) && service.held[0].expected?.eventID == service.inner.events.first?.eventID)
        service.answer()
        let notes = service.inner.events.first?.notes ?? ""
        try checks.check("One event ends with the finished content, in order and settled", !pending(sessions) && service.inner.events.count == 1
            && notes.contains("Minutos efectivos") && !notes.contains("En curso"))
        let before = service.sent
        try reconcileSessions(calendar, reading)
        try checks.check("Nothing is sent again once settled", service.sent == before && service.held.isEmpty)
    }

    // A deleted session whose create is still in flight leaves no orphan.
    do {
        let (calendar, service, sessions, reading, settings, clock) = try make("held-delete")
        try sessions.start(objective: "Borrado en vuelo")
        try reconcileSessions(calendar, reading)
        clock.now += 60000; try sessions.finish()
        let record = sessions.records()[0]
        try calendar.queueDeletion(record); reading.excluded = [record.id]
        try? reconcileSessions(calendar, reading)
        try checks.check("A deletion waits while the create of its event is in flight", service.inner.events.isEmpty && !settings.queue.isEmpty && service.sent == 1)
        service.answer()
        try checks.check("The create's answer lets the deletion remove the new event", service.inner.events.isEmpty && settings.queue.isEmpty && service.held.isEmpty)
    }

    // A refused write is reported, stays pending and is retried by the next pass.
    do {
        let (calendar, service, sessions, reading, _, _) = try make("held-failure")
        var reported = 0
        calendar.onFailure = { _ in reported += 1 }
        try sessions.start(objective: "Sin red")
        try reconcileSessions(calendar, reading)
        service.answer(failing: CalendarFailure.unavailable("Google no responde; queda pendiente."))
        try checks.check("A failed write is reported once, keeps the block pending and does not retry by itself",
            reported == 1 && pending(sessions) && service.held.isEmpty && service.sent == 1 && calendar.syncError.isEmpty == false)
        try reconcileSessions(calendar, reading)
        try checks.check("The next pass sends it again", service.sent == 2)
        service.answer()
        try checks.check("…and settles without duplicates", !pending(sessions) && service.inner.events.count == 1 && calendar.syncError.isEmpty)
    }

    // A conflict answered in the background is kept on the item, as in the synchronous path.
    do {
        let (calendar, service, sessions, reading, settings, clock) = try make("held-refused-delete")
        try sessions.start(objective: "Borrado rechazado"); try reconcileSessions(calendar, reading); clock.now += 60000; try sessions.finish()
        service.answer(); try? reconcileSessions(calendar, reading); while !service.held.isEmpty { service.answer() }
        service.holdsDeletions = true; let record = sessions.records()[0]
        try calendar.queueDeletion(record); reading.excluded = [record.id]; try? reconcileSessions(calendar, reading)
        try checks.check("The deletion is asked for once", service.asked == 1)
        service.deletions.removeFirst()(CalendarFailure.invalid("Google rechazó el cambio (400)."))
        try? calendar.synchronize()
        try checks.check("Refused for good, it is not asked again and again: it is for him to resolve", service.asked == 1 && settings.queue.count == 1 && calendar.syncConflicts.map(\.deleting) == [true])
        try calendar.resolveSyncConflict(calendar.syncConflicts[0], .remove); try? calendar.synchronize()
        service.deletions.removeFirst()(CalendarFailure.unavailable("Sin red"))
        try checks.check("What may still get there waits for the next pass, without a rush", service.asked == 2 && calendar.syncConflicts.isEmpty && settings.queue.count == 1)
    }
    do {
        let (calendar, service, sessions, reading, _, _) = try make("held-conflict")
        try sessions.start(objective: "Conflicto")
        try reconcileSessions(calendar, reading)
        service.answer(failing: CalendarFailure.conflict("Conflicto: el evento cambió en Google; no se ha sobrescrito."))
        try checks.check("A background conflict is stored on the item and not retried",
            sessions.snapshot().active?.segments?.first?.calendarSync?.values["calendarConflict"] != nil)
        try reconcileSessions(calendar, reading)
        try checks.check("A conflicted item is left alone by later passes", service.sent == 1)
    }

    // The session moved to other times before it was deleted: the deletion learns where the created event is.
    do {
        let (calendar, service, sessions, reading, settings, clock) = try make("held-moved")
        try sessions.start(objective: "Movido y borrado")
        try reconcileSessions(calendar, reading)
        clock.now += 60000; try sessions.finish()
        let record = sessions.records()[0]
        var raw = try JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as! [String: Any]
        var segments = raw["segments"] as! [[String: Any]]
        for key in ["start", "end"] {
            if let text = segments[0][key] as? String, let date = CalendarDates.parse(text) { segments[0][key] = CalendarDates.text(date.addingTimeInterval(3 * 3600)) }
        }
        raw["segments"] = segments
        let moved = try JSONDecoder().decode(SessionRecord.self, from: JSONSerialization.data(withJSONObject: raw))
        try calendar.queueDeletion(moved); reading.excluded = [record.id]
        try? reconcileSessions(calendar, reading)
        service.answer()
        try checks.check("A deletion of a moved session removes the event its create made at the old times", service.inner.events.isEmpty && settings.queue.isEmpty)
    }

    // One flight failing does not swallow another's pending pass.
    do {
        var serial = 0
        let (calendar, service, sessions, reading, settings, clock) = try make("held-two") { serial += 1; return "two-\(serial)" }
        try sessions.start(objective: "Primera"); clock.now += 60000; try sessions.finish()
        try reconcileSessions(calendar, reading)
        clock.now += 60000
        try sessions.start(objective: "Segunda"); clock.now += 60000; try sessions.finish()
        try reconcileSessions(calendar, reading)
        try checks.check("Two writes of different sessions are in flight together", service.sent == 2)
        let second = sessions.records().first { $0.objective == "Segunda" }!
        try calendar.queueDeletion(second); reading.excluded = [second.id]
        try? reconcileSessions(calendar, reading)
        service.answer(failing: CalendarFailure.unavailable("Google no responde; queda pendiente."))
        service.answer()
        try checks.check("The failure of one write does not leave the other's deletion waiting",
            service.inner.events.isEmpty && settings.queue.isEmpty)
        service.answer()
        try checks.check("…and the pass that ran retried the failed one once", service.held.isEmpty && service.inner.events.count == 1)
    }

    // The T3 closing summary stays in Deep Work: the event carries only Ángel's own note.
    try checks.check("The calendar result leaves out the T3 summary",
        CalendarController.calendarResult("Me costó\n\n— Resumen de T3 —\nHice X") == "Me costó"
        && CalendarController.calendarResult("— Resumen de T3 —\nHice X") == nil
        && CalendarController.calendarResult("Solo mía") == "Solo mía" && CalendarController.calendarResult(nil) == nil)
}
