import Foundation
import Sessions
import CalendarDomain
import Contracts

/// «Por resolver»: what each one says it is, and that a choice does that to that one only.
func conflictChoiceChecks(_ checks: Checks) throws {
    // Three pieces of work on one block of Google: the first gave it its hours, so the other two no longer find it where it was.
    var plan = event("Bloque de ejemplo"); plan.originalStart = ""
    let base = CalendarDates.parse(plan.start)!
    func stamp(_ minutes: Double) -> String { CalendarDates.text(base.addingTimeInterval(minutes * 60)) }
    func record(_ id: String, _ from: Double, _ to: Double, _ fields: [String: Any], on block: CalendarEvent? = nil, stretch: Bool = false) throws -> SessionRecord {
        var values = fields; values["plannedEvent"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(block ?? plan))
        var raw: [String: Any] = ["id": id, "objective": id, "kind": "deep", "mode": "timer", "targetMs": 5400000, "elapsedMs": (to - from) * 60000,
            "startedAt": stamp(from), "endedAt": stamp(to), "phase": "finished", "audioPaused": false, "calendarSync": ["values": values]]
        // As the app keeps them: what was written, in its stretch and in the session.
        if stretch { raw["segments"] = [["start": stamp(from), "end": stamp(to), "elapsedMs": (to - from) * 60000, "calendarSync": ["values": fields]] as [String: Any]] }
        return try JSONDecoder().decode(SessionRecord.self, from: JSONSerialization.data(withJSONObject: raw))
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
        try checks.check("It is there, and Deep Work's may go back", seen.finding == .there && seen.choices == [.leave, .replace])
        try checks.check("It says what is different in Google", seen.event?.end == service.events[0].end && seen.changes == [.hours])
        service.events[0].title = "Otra vez cambiado"; service.events[0].location = "Biblioteca"; service.events[0].colorID = "5"; service.events[0].allDay = true
        let before = service.events
        try checks.rejects("A choice made over something that changed again does nothing") { try calendar.resolveSyncConflict(seen, .replace) }
        try checks.check("…not even to it", service.events == before && calendar.syncConflicts.count == 1)
        service.fail = true
        let blind = calendar.syncConflicts[0]
        try checks.check("What cannot be read is not said to be gone", blind.finding == .unread && blind.choices == [.leave])
        service.fail = false
        let again = calendar.syncConflicts[0]
        try checks.check("…and then says that too", again.changes == [.hours, .title])
        try calendar.resolveSyncConflict(again, .replace); try reconcileSessions(calendar, reading)
        try checks.check("What Deep Work does not write stays: its place and colour", service.events[0].location == "Biblioteca" && service.events[0].colorID == "5")
        try checks.check("«Poner lo de Deep Work» gives it the session's", !service.events[0].allDay && service.events[0].title == mine.title && service.events.count == 1 && CalendarDates.same(service.events[0].end, mine.end)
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
    // Kept, and the session moves on here: Google keeps his, and he is asked again.
    do {
        let (calendar, service, _, reading, sessions) = try edited("dejada")
        service.events[0].title = "El suyo"; try calendar.cancelDeletion(recordID: "dejada")
        try checks.rejects("It is a conflict") { try reconcileSessions(calendar, reading) }
        try calendar.resolveSyncConflict(calendar.syncConflicts[0], .leave); try reconcileSessions(calendar, reading)
        try checks.check("Kept, it is settled", calendar.syncConflicts.isEmpty && service.events[0].title == "El suyo")
        // Owed again with nothing new for Google, as when T3 saves its summary.
        var same = sessions.records()[0].segments![0].calendarSync!.values; same["calendarPending"] = .bool(true)
        try sessions.updateCalendarMetadata(sessionID: "dejada", segmentIndex: 0, fields: CalendarSyncFields(same))
        try calendar.synchronize()
        try checks.check("With nothing new for Google he is not asked again", calendar.syncConflicts.isEmpty && service.events[0].title == "El suyo"
            && sessions.records()[0].segments![0].calendarSync!.values["calendarPending"] == .bool(false))
        try calendar.queueDeletion(sessions.records()[0]); reading.excluded = ["dejada"]
        try checks.rejects("Deleting the session does not take the one he kept") { try reconcileSessions(calendar, reading) }
        try checks.check("…it asks", service.events.map(\.title) == ["El suyo"] && calendar.syncConflicts.map(\.deleting) == [true])
    }
    // The session's own event, now with a guest or in a series: another would carry its mark, so it is not offered.
    for guests in [true, false] {
        let (calendar, service, _, reading, _) = try edited("acompañada")
        if guests { service.events[0].hasOtherAttendees = true } else { service.events[0].recurrent = true }
        service.events[0].title = "Con más"; try calendar.cancelDeletion(recordID: "acompañada")
        try checks.rejects("It is not written over") { try reconcileSessions(calendar, reading) }
        try checks.check("Only what works is offered", calendar.syncConflicts[0].choices == [.leave])
    }
    // A planned block: the hours of another session are looked at before the block itself, and what is left alone holds nothing.
    func planned(_ records: [SessionRecord], _ events: [CalendarEvent]) throws -> (CalendarController, Service, MemorySettings, VisibleSessions, any SessionsAPI) {
        let settings = MemorySettings(), service = Service(), clock = Clock(), store = MemorySessions(); service.events = events
        store.archive = SessionsArchive(configuration: SessionConfiguration(), active: nil, records: records)
        let sessions = try makeSessions(storage: store, clock: clock), reading = VisibleSessions(sessions)
        return (try CalendarController(storage: settings, deletions: settings, service: service, reading: reading, metadata: sessions,
                                       clock: { Date(timeIntervalSince1970: clock.now / 1000) }), service, settings, reading, sessions)
    }
    do {
        var used = plan; used.end = stamp(40)
        let first = try record("puntual", 0, 40, ["calendarPending": false, "calendarEvent": ["eventID": plan.eventID, "calendarID": "work", "separate": "false",
            "writtenStart": used.start, "writtenEnd": used.end, "writtenTitle": used.title, "writtenNotes": used.notes]])
        let other = try record("otra", 45, 60, marked), (calendar, service, settings, reading, sessions) = try planned([first, other], [used])
        try checks.check("Found at its hour, it is still the other session's", calendar.syncConflicts[0].finding == .taken && calendar.syncConflicts[0].choices == [.leave, .apart])
        // Left as it is, and changed here later: what is said of it is the same.
        try calendar.resolveSyncConflict(calendar.syncConflicts[0], .leave)
        var fields = reading.records().first { $0.id == "otra" }!.calendarSync!.values
        fields.removeValue(forKey: "calendarAccepted"); fields["calendarPending"] = .bool(true); fields["calendarConflict"] = .string("conflicto")
        try sessions.updateCalendarMetadata(sessionID: "otra", segmentIndex: nil, fields: CalendarSyncFields(fields))
        try checks.check("Asked again, it is still the other session's", calendar.syncConflicts[0].finding == .taken && calendar.syncConflicts[0].choices == [.leave, .apart])
        // Deleted here, its block keeps the hours of the other.
        try calendar.queueDeletion(reading.records().first { $0.id == "otra" }!); reading.excluded = ["otra"]
        let gone = calendar.syncConflicts
        try checks.check("Deleting it never offers to take the other's hours away", gone.map(\.deleting) == [true] && gone[0].choices == [.leave] && service.events == [used] && settings.queue.count == 1)
    }
    do {
        let (calendar, _, _, _, _) = try planned([try record("una", 10, 40, marked), try record("dos", 45, 60, marked)], [])
        let all = calendar.syncConflicts
        try checks.check("With the block gone, both say so", all.map(\.finding) == [.gone, .gone])
        try calendar.resolveSyncConflict(all[0], .leave)
        try checks.check("Leaving one does not change what is true of the other", calendar.syncConflicts.map(\.finding) == [.gone])
    }
    // The one who gave the block its hours was left as Google has it; the block is worked on again.
    do {
        var kept = plan; kept.end = stamp(120); kept.title = "Como lo dejó"
        let first = try record("de antes", 0, 40, ["calendarPending": false, "calendarAccepted": true, "calendarEvent": ["eventID": plan.eventID, "calendarID": "work",
            "separate": "false", "writtenStart": plan.start, "writtenEnd": stamp(40), "writtenTitle": plan.title, "writtenNotes": plan.notes]])
        let (calendar, service, _, _, _) = try planned([first, try record("de ahora", 45, 60, ["calendarPending": true], on: kept)], [kept])
        try calendar.synchronize()
        try checks.check("What he kept is not written over by another session of the same block", service.events.first == kept && service.events.count == 2)
    }
    // Its session deleted here, the block had been changed there.
    do {
        var moved = plan; moved.end = stamp(200); moved.title = "Cambiado"
        let worked = try record("prevista", 10, 40, ["calendarPending": false, "calendarEvent": ["eventID": plan.eventID, "calendarID": "work", "separate": "false",
            "writtenStart": plan.start, "writtenEnd": stamp(40), "writtenTitle": plan.title, "writtenNotes": plan.notes]])
        let (calendar, service, settings, reading, _) = try planned([worked], [moved])
        try calendar.queueDeletion(worked); reading.excluded = ["prevista"]
        try checks.rejects("It is not put back without asking") { try calendar.synchronize() }
        let seen = calendar.syncConflicts[0]
        try checks.check("Going back to the plan is offered", seen.choices == [.leave, .restore] && seen.changes == [.hours, .title] && service.events == [moved])
        try calendar.resolveSyncConflict(seen, .restore); try calendar.synchronize()
        try checks.check("«Volver a lo previsto» does", service.events.count == 1 && service.events[0].title == plan.title && service.events[0].end == plan.end && settings.queue.isEmpty)
    }
    // Two stretches, the first one waiting for him; he deletes the second: only that one is said to be deleted.
    do {
        let settings = MemorySettings(), service = Service(), clock = Clock()
        let sessions = try makeSessions(storage: MemorySessions(), clock: clock, identify: { "tramos" })
        let calendar = try controller(settings, service, sessions, clock)
        try sessions.start(objective: "tramos"); clock.now += 600_000; try sessions.pause(); clock.now += 600_000
        try sessions.resume(); clock.now += 600_000; try sessions.finish(); try reconcileSessions(calendar, sessions)
        var entry = try JSONSerialization.jsonObject(with: JSONEncoder().encode(sessions.records()[0])) as! [String: Any]
        var stretches = entry["segments"] as! [[String: Any]]
        for (index, done) in [true, false].enumerated() {
            let sync = (stretches[index].removeValue(forKey: "calendarSync") as? [String: Any])?["values"] as? [String: Any] ?? [:]
            stretches[index].merge(sync) { _, new in new }
            stretches[index]["calendarConflict"] = "conflicto"; stretches[index]["calendarDeleted"] = done
        }
        entry["segments"] = stretches; entry.removeValue(forKey: "calendarSync")
        settings.queue = [try JSONDecoder().decode(StoredValue.self, from: JSONSerialization.data(withJSONObject: entry))]
        try checks.check("A stretch he did not delete is not offered to delete", calendar.syncConflicts.map(\.index) == [1])
    }
    // Written with the app closed before Google answered: on opening it was seen as written, and then Google said no.
    for created in [false, true] {
        let (calendar, service, _, reading, sessions) = try edited("tarde"), asked = service.events[0]
        var before = asked; before.end = before.start
        // As Google has it, without what was asked.
        if created { service.events = [] } else { service.events[0] = before }
        try reconcileSessions(calendar, reading)
        try checks.check("Seen as written, nothing is waiting", calendar.syncConflicts.isEmpty)
        service.refusals = [CalendarRefusal(id: "no", change: created ? .create : .change, event: asked, before: created ? nil : before, reason: "Google rechazó el cambio (400)", steps: [""])]
        service.onChange(.storeChanged); service.onChange(.storeChanged)
        let found = calendar.syncConflicts
        try checks.check("What Google refuses later of a session\(created ? " it was creating" : "") is for him to resolve, once", found.count == 1 && found[0].finding == (created ? .never : .there)
            && found[0].choices == [.leave, created ? .apart : .replace] && found[0].message == "Google rechazó el cambio (400)" && service.refusals.count == 1)
        let writes = service.writes
        try reconcileSessions(calendar, reading)
        try checks.check("It is not sent again without him", service.writes == writes && calendar.syncConflicts.count == 1)
        try calendar.resolveSyncConflict(found[0], found[0].choices[1]); try reconcileSessions(calendar, reading); service.onChange(.storeChanged)
        try checks.check("Resolved, it is written and not asked again", service.refusals.isEmpty && calendar.syncConflicts.isEmpty && service.events.count == 1
            && CalendarDates.same(service.events[0].end, asked.end) && sessions.records()[0].calendarSync?.values["calendarPending"] == .bool(false))
    }
    // A planned block whose hours Google refused: it has nobody's, so another session of it may give them.
    do {
        var asked = plan; asked.start = stamp(10); asked.end = stamp(40); asked.notes = "Previsto\ndeepwork-session:primera"
        let wrote: [String: Any] = ["calendarPending": false, "calendarEvent": ["eventID": plan.eventID, "calendarID": "work", "separate": "false",
            "writtenStart": asked.start, "writtenEnd": asked.end, "writtenTitle": asked.title, "writtenNotes": asked.notes]]
        let (calendar, service, _, _, sessions) = try planned([try record("primera", 10, 40, wrote, stretch: true), try record("siguiente", 45, 60, [:])], [plan])
        service.refusals = [CalendarRefusal(id: "no", change: .change, event: asked, before: plan, reason: "Google rechazó el cambio (400)", steps: [""])]
        service.onChange(.storeChanged)
        let found = calendar.syncConflicts
        try checks.check("A planned block refused says why, and nothing changed in it", found.map(\.sessionID) == ["primera"] && found[0].finding == .there && found[0].changes.isEmpty)
        var next = sessions.records().first { $0.id == "siguiente" }!.calendarSync!.values; next["calendarPending"] = .bool(true)
        try sessions.updateCalendarMetadata(sessionID: "siguiente", segmentIndex: nil, fields: CalendarSyncFields(next)); try calendar.synchronize()
        try checks.check("…and is free for another session", service.events.count == 1 && CalendarDates.same(service.events[0].start, stamp(45)))
    }
    // A session deleted with the app closed before Google answered, and Google said no: the event is there, and he had asked for it to go.
    for choice in [CalendarSyncConflict.Choice.leave, .remove] {
        let (calendar, service, settings, reading, sessions) = try edited("quitada"), asked = service.events[0]
        try calendar.queueDeletion(sessions.records()[0]); reading.excluded = ["quitada"]; try reconcileSessions(calendar, reading)
        try checks.check("Deleted, nothing here remembers it", service.events.isEmpty && settings.queue.isEmpty)
        service.events = [asked]
        service.refusals = [CalendarRefusal(id: "no", change: .remove, event: asked, before: asked, reason: "Google rechazó el cambio (400)", steps: [""])]
        service.onChange(.storeChanged); service.onChange(.storeChanged)
        let found = calendar.syncConflicts
        try checks.check("What Google did not delete is for him to resolve, once", found.count == 1 && found[0].deleting && found[0].title == "quitada" && found[0].choices == [.leave, .remove]
            && found[0].message == "Google rechazó el cambio (400)" && service.events == [asked])
        try calendar.resolveSyncConflict(found[0], choice); try reconcileSessions(calendar, reading); service.onChange(.storeChanged)
        try checks.check("Resolved, it is not asked again", service.events == (choice == .leave ? [asked] : []) && settings.queue.isEmpty && service.refusals.isEmpty && calendar.syncConflicts.isEmpty)
    }
    // By then another session has its hours in that block: taking them away is not what he had asked.
    do {
        var worked = plan; worked.start = stamp(45); worked.end = stamp(60); worked.notes = "Previsto\ndeepwork-session:otra"
        var gone = worked; gone.notes = "Previsto\ndeepwork-session:ida"
        let (calendar, service, _, _, _) = try planned([try record("otra", 45, 60, ["calendarPending": false, "calendarEvent": ["eventID": plan.eventID, "calendarID": "work", "separate": "false",
            "writtenStart": worked.start, "writtenEnd": worked.end, "writtenTitle": worked.title, "writtenNotes": worked.notes]])], [worked])
        service.refusals = [CalendarRefusal(id: "no", change: .change, event: plan, before: gone, reason: "Google rechazó el cambio (400)", steps: [""])]
        service.onChange(.storeChanged)
        try checks.check("A block that has the hours of another session is not offered back to its plan", calendar.syncConflicts.isEmpty && service.events == [worked])
    }
    // The same with a planned block, that was to be as before the session.
    do {
        var worked = plan; worked.start = stamp(10); worked.end = stamp(40); worked.notes = "Previsto\ndeepwork-session:ida"
        let (calendar, service, settings, _, _) = try planned([], [worked])
        service.refusals = [CalendarRefusal(id: "no", change: .change, event: plan, before: worked, reason: "Google rechazó el cambio (400)", steps: [""])]
        service.onChange(.storeChanged)
        let found = calendar.syncConflicts
        try checks.check("A block that did not go back to its plan is for him to resolve", found.count == 1 && found[0].deleting && found[0].choices == [.leave, .restore] && service.events == [worked])
        try calendar.resolveSyncConflict(found[0], .restore); try calendar.synchronize()
        try checks.check("…and goes back", service.events.count == 1 && service.events[0].notes == plan.notes && CalendarDates.same(service.events[0].start, plan.start) && settings.queue.isEmpty)
    }
}
