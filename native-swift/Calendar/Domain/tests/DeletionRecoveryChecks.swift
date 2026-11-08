import Foundation
import Sessions
import CalendarDomain

func deletionRecoveryChecks(_ checks: Checks) throws {
    let settings = MemorySettings(), service = Service(), clock = Clock(), storage = MemorySessions()
    var serial = 0
    let sessions = try makeSessions(storage: storage, clock: clock, identify: { serial += 1; return "recovery-\(serial)" })
    let reading = VisibleSessions(sessions)
    let calendar = try CalendarController(storage: settings, deletions: settings, service: service,
        reading: reading, metadata: sessions, clock: { Date(timeIntervalSince1970: clock.now / 1000) })
    try sessions.start(objective: "Old segment"); clock.now += 2000; try sessions.finish()
    try reconcileSessions(calendar, reading)
    let old = sessions.records()[0]
    try calendar.queueDeletion(old); reading.excluded = [old.id]
    service.events[0].recurrent = true
    let protected = service.events[0]
    try sessions.start(objective: "Pending work"); clock.now += 60000; try sessions.finish()
    try checks.rejects("Recurring deletion exposes a recoverable conflict") { try reconcileSessions(calendar, reading) }
    try checks.check("Recurring event remains unchanged", service.events.first == protected)
    try checks.check("Deletion conflict does not stop pending session writes", service.events.count == 2 && sessions.records()[0].calendarSync?.values["calendarPending"] == .bool(false))
    let isolatedWrites = service.writes
    try checks.rejects("Unresolved deletion conflict keeps being reported") { try reconcileSessions(calendar, reading) }
    try checks.check("Retry with unresolved conflict never duplicates other work", service.writes == isolatedWrites && service.events.count == 2)
    try checks.check("Blocked deletion is available in existing conflict controls", calendar.syncConflicts.count == 1 && calendar.syncConflicts[0].deleting)
    let restored = try CalendarController(storage: settings, deletions: settings, service: service,
        reading: reading, metadata: sessions, clock: { Date(timeIntervalSince1970: clock.now / 1000) })
    try checks.check("Deletion conflict survives reconstruction", restored.syncConflicts.count == 1)
    try restored.resolveSyncConflict(restored.syncConflicts[0], keepCalendar: true)
    try reconcileSessions(restored, reading)
    try checks.check("Keeping recurring event drains deletion and pending work", settings.queue.isEmpty && service.events.count == 2 && service.events[0] == protected)
    try checks.check("Pending session is acknowledged locally", sessions.records()[0].calendarSync?.values["calendarPending"] == .bool(false))
    let writes = service.writes
    try reconcileSessions(restored, reading)
    try checks.check("Recovery retry never duplicates work", service.writes == writes && service.events.count == 2)
}
