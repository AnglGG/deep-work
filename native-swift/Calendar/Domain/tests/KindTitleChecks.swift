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
        && service.events[0].notes.contains("Sesión: ") && calendar.syncError.isEmpty)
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
