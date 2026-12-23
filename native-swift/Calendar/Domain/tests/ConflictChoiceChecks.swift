import Foundation
import Sessions
import CalendarDomain

/// «Por resolver»: what each one says it is, and that a choice does that to that one only.
func conflictChoiceChecks(_ checks: Checks) throws {
    // Three pieces of work on one block of Google: the first gave it its hours, so the other two no longer find it where it was.
    var plan = event("Bloque de ejemplo"); plan.originalStart = ""
    let base = CalendarDates.parse(plan.start)!
    func stamp(_ minutes: Double) -> String { CalendarDates.text(base.addingTimeInterval(minutes * 60)) }
    func record(_ id: String, _ from: Double, _ to: Double, _ fields: [String: Any]) throws -> SessionRecord {
        var values = fields; values["plannedEvent"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(plan))
        return try JSONDecoder().decode(SessionRecord.self, from: JSONSerialization.data(withJSONObject: ["id": id, "objective": id, "kind": "deep",
            "mode": "timer", "targetMs": 5400000, "elapsedMs": (to - from) * 60000, "startedAt": stamp(from), "endedAt": stamp(to),
            "phase": "finished", "audioPaused": false, "calendarSync": ["values": values]] as [String: Any]))
    }
    let settings = MemorySettings(), service = Service(), clock = Clock(), store = MemorySessions()
    var block = plan; block.start = stamp(10); block.end = stamp(40); service.events = [block]
    let marked: [String: Any] = ["calendarPending": true, "calendarConflict": "El evento previsto ya no existe; no se creará un duplicado."]
    store.archive = SessionsArchive(configuration: SessionConfiguration(), active: nil, records: [
        try record("primera", 10, 40, ["calendarPending": false, "calendarEvent": ["eventID": plan.eventID, "calendarID": "work", "separate": "false",
            "writtenStart": block.start, "writtenEnd": block.end, "writtenTitle": block.title, "writtenNotes": block.notes]]),
        try record("segunda", 45, 60, marked), try record("tercera", 65, 80, marked)])
    let sessions = try makeSessions(storage: store, clock: clock)
    let calendar = try controller(settings, service, sessions, clock)
    func one(_ id: String) -> CalendarSyncConflict? { calendar.syncConflicts.first { $0.sessionID == id } }
    try calendar.synchronize()
    try checks.check("The ones from before are never resolved on their own", service.writes == 0 && calendar.syncConflicts.count == 2)
    let second = one("segunda")!
    try checks.check("A block with another session's hours is not said to be gone", second.finding == .taken && second.choices == [.leave, .apart])
    try checks.check("Each one says which it is", second.title == "segunda" && second.start == stamp(45) && second.end == stamp(60))
    try calendar.resolveSyncConflict(second, .apart); try calendar.synchronize()
    try checks.check("An event apart: one, at its hours, and the block as it was", service.writes == 1 && service.events.count == 2 && service.events.first == block
        && CalendarDates.same(service.events[1].start, stamp(45)) && CalendarDates.same(service.events[1].end, stamp(60)))
    try checks.check("Resolving one leaves the rest for him", calendar.syncConflicts.map(\.sessionID) == ["tercera"])
    try calendar.resolveSyncConflict(one("tercera")!, .leave); try calendar.synchronize(); try calendar.synchronize()
    try checks.check("Left as it is, nothing is written, now or later", service.writes == 1 && service.events.count == 2 && calendar.syncConflicts.isEmpty)

    // Its event was changed in Google.
    func edited(_ id: String) throws -> (CalendarController, Service, MemorySettings, VisibleSessions, any SessionsAPI) {
        let settings = MemorySettings(), service = Service(), clock = Clock()
        let sessions = try makeSessions(storage: MemorySessions(), clock: clock, identify: { id }), reading = VisibleSessions(sessions)
        let calendar = try CalendarController(storage: settings, deletions: settings, service: service, reading: reading, metadata: sessions,
                                              clock: { Date(timeIntervalSince1970: clock.now / 1000) })
        try sessions.start(objective: id); clock.now += 600_000; try sessions.finish(); try reconcileSessions(calendar, reading)
        return (calendar, service, settings, reading, sessions)
    }
    do {
        let (calendar, service, _, reading, sessions) = try edited("cambiada"), mine = service.events[0]
        service.events[0].end = CalendarDates.text(CalendarDates.parse(mine.end)!.addingTimeInterval(1800))
        // Its note changed here: the event is owed again.
        try calendar.cancelDeletion(recordID: "cambiada")
        try checks.rejects("What he changed in Google is not written over") { try reconcileSessions(calendar, reading) }
        let seen = calendar.syncConflicts[0]
        try checks.check("It is there, and he may give it his hours", seen.finding == .there && seen.choices == [.leave, .hours])
        try checks.check("It says how it is in Google", seen.event?.end == service.events[0].end && seen.end != seen.event?.end)
        service.events[0].title = "Otra vez cambiado"
        let before = service.events
        try checks.rejects("A choice made over something that changed again does nothing") { try calendar.resolveSyncConflict(seen, .hours) }
        try checks.check("…not even to it", service.events == before && calendar.syncConflicts.count == 1)
        service.fail = true
        let blind = calendar.syncConflicts[0]
        try checks.check("What cannot be read is not said to be gone", blind.finding == .unread && blind.choices == [.leave])
        service.fail = false
        try calendar.resolveSyncConflict(calendar.syncConflicts[0], .hours); try reconcileSessions(calendar, reading)
        try checks.check("«Poner mis horas» gives it the session's", service.events.count == 1 && CalendarDates.same(service.events[0].end, mine.end)
            && calendar.syncConflicts.isEmpty && sessions.records()[0].calendarSync?.values["calendarPending"] == .bool(false))
    }
    // A session deleted here whose event had changed: it goes only if he says so.
    for choice in [CalendarSyncConflict.Choice.leave, .remove] {
        let (calendar, service, settings, reading, sessions) = try edited("borrada")
        service.events[0].title = "Cambiado en Google"
        service.events.append(event("Otro evento", offset: 7200))
        try calendar.queueDeletion(sessions.records()[0]); reading.excluded = ["borrada"]
        try checks.rejects("Deleting here does not take what he changed there") { try reconcileSessions(calendar, reading) }
        let seen = calendar.syncConflicts[0]
        try checks.check("Both ways out are offered", seen.deleting && seen.finding == .there && seen.choices == [.leave, .remove] && service.events.count == 2)
        try calendar.resolveSyncConflict(seen, choice); try reconcileSessions(calendar, reading)
        try checks.check("Google keeps or loses that one, as he chose", service.events.map(\.title) == (choice == .leave ? ["Cambiado en Google", "Otro evento"] : ["Otro evento"])
            && settings.queue.isEmpty && calendar.syncConflicts.isEmpty)
    }
}
