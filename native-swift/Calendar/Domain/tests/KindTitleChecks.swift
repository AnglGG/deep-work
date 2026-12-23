import Foundation
import Sessions
import CalendarDomain

/// A session written down with the calendar's old id reaches it by the new one.
func renamedCalendarChecks(_ checks: Checks) throws {
    let service = Service(), clock = Clock(), sessions = try makeSessions(storage: MemorySessions(), clock: clock), calendar = try controller(MemorySettings(), service, sessions, clock)
    try sessions.start(objective: "Correo"); clock.now += 60000; try sessions.pause(); try reconcileSessions(calendar, sessions)
    let written = service.events.count
    service.events[0].calendarID = "mac-work"; service.options = [CalendarOption(id: "mac-work", title: "Trabajo")]; service.renamed = ["work": "mac-work"]
    try sessions.finish(); try reconcileSessions(calendar, sessions)
    try checks.check("A session written down before its calendar changed its id is finished in the same event", written == 1 && service.events.count == 1
        && service.events[0].notes.contains("Sesión: ") && service.events[0].calendarID == "mac-work" && calendar.syncError.isEmpty)
    try calendar.queueDeletion(sessions.records()[0]); try calendar.synchronize()
    try checks.check("…and deleted from it", service.events.isEmpty && calendar.syncError.isEmpty)

    // Two pieces of work on one block, noted before and after the change: the second still knows that the block has the first one's hours.
    var plan = event("Bloque de ejemplo"); plan.originalStart = ""
    let base = CalendarDates.parse(plan.start)!
    func stamp(_ minutes: Double) -> String { CalendarDates.text(base.addingTimeInterval(minutes * 60)) }
    var block = plan; block.calendarID = "mac-work"; block.start = stamp(10); block.end = stamp(40)
    func record(_ id: String, _ from: Double, _ to: Double, in calendarID: String, _ fields: [String: Any]) throws -> SessionRecord {
        var values = fields, planned = plan; planned.calendarID = calendarID
        values["plannedEvent"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(planned))
        return try JSONDecoder().decode(SessionRecord.self, from: JSONSerialization.data(withJSONObject: ["id": id, "objective": id, "kind": "deep",
            "mode": "timer", "targetMs": 5400000, "elapsedMs": (to - from) * 60000, "startedAt": stamp(from), "endedAt": stamp(to),
            "phase": "finished", "audioPaused": false, "calendarSync": ["values": values]] as [String: Any]))
    }
    let store = MemorySessions(), shared = Service()
    shared.options = service.options; shared.renamed = service.renamed; shared.events = [block]
    store.archive = SessionsArchive(configuration: SessionConfiguration(), active: nil, records: [
        try record("primera", 10, 40, in: "work", ["calendarPending": false, "calendarEvent": ["eventID": plan.eventID, "calendarID": "work", "separate": "false",
            "writtenStart": block.start, "writtenEnd": block.end, "writtenTitle": block.title, "writtenNotes": block.notes]]),
        try record("segunda", 45, 60, in: "mac-work", ["calendarPending": true])])
    let both = try controller(MemorySettings(), shared, makeSessions(storage: store, clock: clock), clock)
    try both.synchronize()
    try checks.check("A block's second session goes apart also across the change, and the first one's hours stay",
        shared.events.count == 2 && shared.events[0] == block && CalendarDates.same(shared.events[1].start, stamp(45)) && both.syncConflicts.isEmpty)
    // The same, marked before as one that no longer fits: it is said to have the hours of the other, and is only offered apart.
    let marked = MemorySessions(), waiting = Service()
    waiting.options = service.options; waiting.renamed = service.renamed; waiting.events = [block]
    marked.archive = SessionsArchive(configuration: SessionConfiguration(), active: nil, records: [store.archive.records[0],
        try record("segunda", 45, 60, in: "mac-work", ["calendarPending": true, "calendarConflict": "El evento previsto ya no existe; no se creará un duplicado."])])
    let asking = try controller(MemorySettings(), waiting, makeSessions(storage: marked, clock: clock), clock), seen = asking.syncConflicts
    try checks.check("«Por resolver» across the change: the block has another session's hours, and writing over them is not offered",
        seen.count == 1 && seen[0].finding == .taken && seen[0].choices == [.leave, .apart])
    try asking.resolveSyncConflict(seen[0], .apart); try asking.synchronize()
    try checks.check("…and apart it goes, with the first one's hours as they were", waiting.events.count == 2 && waiting.events[0] == block && waiting.events[1].calendarID == "mac-work" && asking.syncConflicts.isEmpty)
}

func kindTitleChecks(_ checks: Checks) throws {
    try renamedCalendarChecks(checks)
    for kind in ["deep", "shallow"] {
        for objective in ["", "Revisar correo"] {
            let settings = MemorySettings(), service = Service(), clock = Clock(), storage = MemorySessions()
            let sessions = try makeSessions(storage: storage, clock: clock)
            try sessions.configure(SessionConfiguration(kind: kind))
            let calendar = try controller(settings, service, sessions, clock)
            try sessions.start(objective: objective); clock.now += 60000; try sessions.pause()
            try reconcileSessions(calendar, sessions)
            let prefix = kind == "shallow" ? "Trabajo superficial" : "Deep work"
            let title = objective.isEmpty ? prefix : prefix + " · " + objective
            try checks.check("Calendar title reflects \(kind) with objective '\(objective)'", service.events[0].title == title)
            clock.now += 60000; try sessions.resume(); clock.now += 60000; try sessions.finish(); try reconcileSessions(calendar, sessions)
            try checks.check("All resumed segments retain the work kind", service.events.count == 2 && service.events.allSatisfy { $0.title == title })
        }
    }
    for scenario in ["unchanged", "external-edit", "external-notes", "guests", "foreign-marker", "deleted", "accepted", "interrupted", "disabled"] {
        let settings = MemorySettings(), service = Service(), clock = Clock(), storage = MemorySessions()
        let sessions = try makeSessions(storage: storage, clock: clock)
        try sessions.configure(SessionConfiguration(kind: "shallow"))
        let calendar = try controller(settings, service, sessions, clock)
        try sessions.start(objective: "Correo"); clock.now += 60000; try sessions.finish()
        try reconcileSessions(calendar, sessions)
        let record = sessions.records()[0], original = service.events[0]
        var fields = record.segments![0].calendarSync!.values
        guard case .object(var reference) = fields["calendarEvent"]! else { fatalError("Missing fixture reference") }
        reference["writtenTitle"] = .string("Deep work · Correo")
        fields["calendarEvent"] = .object(reference)
        service.events[0].title = "Deep work · Correo"
        if scenario == "external-edit" { service.events[0].title = "Mi título editado" }
        if scenario == "external-notes" { service.events[0].notes = "Nota editada en Google" }
        if scenario == "guests" { service.events[0].hasOtherAttendees = true }
        if scenario == "foreign-marker" { service.events[0].url = "https://example.com" }
        if scenario == "deleted" { service.events = [] }
        if scenario == "accepted" { fields["calendarAccepted"] = .bool(true) }
        if scenario == "interrupted" { service.events[0].title = original.title }
        if scenario == "disabled" { try calendar.configure(enabled: false) }
        try sessions.updateCalendarMetadata(sessionID: record.id, segmentIndex: 0, fields: CalendarSyncFields(fields))
        let before = service.events, writes = service.writes
        try calendar.synchronize()
        let repairs = ["unchanged", "interrupted"].contains(scenario)
        if repairs {
            try checks.check("Repair \(scenario) preserves identity, time, notes and marker", service.events == [original])
            try checks.check("Repair \(scenario) updates local reference", sessions.records()[0].segments![0].calendarSync!.values["calendarEvent"] == record.segments![0].calendarSync!.values["calendarEvent"])
        } else {
            try checks.check("Repair respects \(scenario)", service.events == before && service.writes == writes)
        }
        let once = service.writes
        try calendar.synchronize()
        try checks.check("Repeated \(scenario) repair never writes or duplicates", service.writes == once)
    }
}
