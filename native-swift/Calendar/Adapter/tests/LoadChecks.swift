import Foundation
import CalendarDomain
@testable import CalendarAdapter

/// A calendar the size of Ángel's (2.000 events, 70 series, 110 exceptions), read as every redraw of the day reads it.
/// What an edit, a sync or a deletion changes must be in the very next read.
func loadChecks(_ checks: Checks) throws {
    let now = Date(timeIntervalSince1970: 1_792_843_200), day = Calendar.current.startOfDay(for: now)
    func event(_ id: String, _ start: Date, rules: [String] = []) -> CalendarEvent {
        var event = CalendarEvent(eventID: id, calendarID: "work", title: id, start: CalendarDates.text(start), end: CalendarDates.text(start.addingTimeInterval(1800)))
        event.recurrence = rules
        return event
    }
    var raw: [String: GoogleRawRecord] = [:]
    for i in 0..<1800 { let id = "single\(i)"; raw[id] = GoogleRawRecord(event: event(id, day.addingTimeInterval(Double(i % 600 - 500) * 86400 + Double(8 + i % 12) * 3600)), etag: "\"\(i)\"") }
    for i in 0..<70 {
        let id = "series\(i)", start = day.addingTimeInterval(Double(-400 - i) * 86400 + Double(8 + i % 12) * 3600)
        raw[id] = GoogleRawRecord(event: event(id, start, rules: [i % 7 == 0 ? "RRULE:FREQ=DAILY" : i % 4 == 0 ? "RRULE:FREQ=YEARLY" : "RRULE:FREQ=WEEKLY"]), etag: "\"s\(i)\"", timeZone: "Europe/Madrid")
        for k in 0..<2 {
            let original = start.addingTimeInterval(Double(7 * (55 + k)) * 86400), override = "\(id)_\(k)"
            var moved = event(override, original.addingTimeInterval(3600))
            moved.seriesID = id; moved.originalStart = CalendarDates.text(original)
            raw[override] = GoogleRawRecord(event: moved, etag: "\"o\(i)\(k)\"")
        }
    }
    let backend = GoogleCalendarBackend(session: GoogleSession(store: MemoryCredentials(), transport: SyncTokenGoogleDouble()), clock: { now })
    func best(_ times: Int = 3, _ work: () throws -> Void) rethrows -> Double {
        var value = Double.infinity
        for _ in 0..<times { let start = ProcessInfo.processInfo.systemUptime; try work(); value = min(value, ProcessInfo.processInfo.systemUptime - start) }
        return value * 1000
    }
    func read(_ days: Double = 1) throws -> [CalendarEvent] { try backend.read(start: day, end: day.addingTimeInterval(days * 86400), calendarIDs: ["work"]) }
    let range = CalendarRange(start: day.addingTimeInterval(-35 * 86400), end: day.addingTimeInterval(120 * 86400))
    let packed = GoogleRawMap(raw)
    let all = GoogleCalendarRecurrence.materialize(raw: packed, exotic: [:], rangeStart: range.start, rangeEnd: range.end)
    backend.rawByCalendar["work"] = packed
    backend.publish("work", .init(range: range, events: all.events, checked: now), all.etags) // the launch
    let published = best { backend.publish("work", .init(range: range, events: all.events, checked: now), all.etags) }
    let one = try best { _ = try read() }, week = try best { _ = try read(7) }, photo = try best { _ = try read(14) }
    print(String(format: "load: publish %.1f ms (%d events), day %.1f ms, week %.1f ms, 14 days %.1f ms", published, all.events.count, one, week, photo))

    func fresh(_ days: Double = 14) -> [String] {
        GoogleCalendarRecurrence.materialize(raw: backend.rawByCalendar["work"]!, exotic: [:], rangeStart: day, rangeEnd: day.addingTimeInterval(days * 86400))
            .events.map { $0.eventID + $0.start + $0.title }.sorted()
    }
    func shown(_ days: Double = 14) throws -> [String] { try read(days).map { $0.eventID + $0.start + $0.title }.sorted() }
    try checks.check("Load: a repeated read gives the same two weeks", shown() == fresh() && fresh().count > 200)
    let edited = try read().first { $0.eventID.hasPrefix("single") }!.eventID
    backend.rawByCalendar["work"]![edited]!.event.title = "Cambiado"
    try checks.check("Load: an edit is in the next read of every range", try read().contains { $0.title == "Cambiado" } && shown() == fresh())
    backend.rawByCalendar["work"]![edited] = nil
    try checks.check("Load: a deletion is in the next read", try !read().contains { $0.eventID == edited } && shown() == fresh())
    // Editing one day of a series needs its version, also after a sync replaced the versions held.
    let occurrence = try read().first { $0.eventID.hasPrefix("series") && !$0.originalStart.isEmpty }!
    backend.etags = [:]
    _ = try read()
    try checks.check("Load: an occurrence keeps its version after a sync", backend.versions[occurrence.eventID] != nil)
    // Generous on purpose (it takes under 10 ms): only going back to expanding everything on each redraw fails it.
    _ = try read(14)
    let again = try best { for _ in 0..<5 { _ = try read(14) } }
    try checks.check("Load: five redraws of two weeks take under 100 ms (\(Int(again)) ms)", inTime(again, under: 100))
}
