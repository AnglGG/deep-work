import Foundation
import Sessions
import CalendarDomain

private final class BudgetReading: SessionsReading {
    let owner: any SessionsAPI
    var recordReads = 0
    init(_ owner: any SessionsAPI) { self.owner = owner }
    func records() -> [SessionRecord] { recordReads += 1; return owner.records() }
    func snapshot() -> SessionSnapshot { owner.snapshot() }
}

func workBudgetChecks(_ checks: Checks) throws {
    let storage = MemorySessions(), settings = MemorySettings(), service = Service(), clock = Clock()
    let sessions = try makeSessions(storage: storage, clock: clock)
    for _ in 0..<40 {
        try sessions.start(objective: "Sin tramos legacy")
        clock.now += 1000; try sessions.finish()
    }
    // Remove segments to represent the supported legacy history without changing its size.
    let archive = try storage.load()
    let records = try archive.records.map { record in
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as! [String: Any]
        json.removeValue(forKey: "segments"); json.removeValue(forKey: "calendarSync")
        return try JSONDecoder().decode(SessionRecord.self, from: JSONSerialization.data(withJSONObject: json))
    }
    try storage.save(SessionsArchive(configuration: archive.configuration, active: archive.active, records: records))
    let restored = try makeSessions(storage: storage, clock: clock), restoredReading = BudgetReading(restored)
    var clockReads = 0
    let calendar = try CalendarController(storage: settings, deletions: settings, service: service,
        reading: restoredReading, metadata: restored, clock: { clockReads += 1; return Date(timeIntervalSince1970: clock.now/1000) })
    service.events = (0..<40).map { index in
        var value = event("Bloque \(index)", offset: Double(index * 60))
        value.eventID = "budget-\(index)"; return value
    }
    calendar.refresh()
    clockReads = 0
    try checks.check("Preparation selects the first eligible event", calendar.preparedEvent?.eventID == "budget-0")
    try checks.check("Preparation stops inspecting candidates after its first match", clockReads < service.events.count)
    restoredReading.recordReads = 0
    try calendar.synchronize()
    try checks.check("Synchronizing legacy records avoids per-record history rescans", restoredReading.recordReads <= 2)
    try checks.check("Read budget keeps all legacy records and produces no external writes", restored.records().count == 40 && service.writes == 0)
}
