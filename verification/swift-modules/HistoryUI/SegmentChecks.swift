import Foundation
import Sessions

func segmentChecks(_ root: URL, _ checks: Checks) throws {
    let store = try FixtureStore(root.appendingPathComponent("segments")), clock = Clock()
    let sessions = try makeSessions(storage: store, clock: clock)
    try sessions.start(objective: "Tramos")
    clock.now += 120000; try sessions.pause(); clock.now += 60000; try sessions.resume()
    clock.now += 120000; try sessions.finish()
    let history = try makeSessionHistory(reading: sessions)
    let original = sessions.records()[0], first = original.segments![0]
    let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let end = formatter.date(from: first.end!)!
    let short = try history.editSegment(id: original.id, index: 0, expected: original,
        start: first.start, end: formatter.string(from: end.addingTimeInterval(-60)), objective: "Acortado")
    try checks.expect("Shortening caps effective time and recalculates totals", sessions.records()[0].elapsedMs == 180000 && sessions.records()[0].segments![0].elapsedMs == 60000)
    _ = try history.undo(short)
    let expansion = try history.editSegment(id: original.id, index: 0, expected: original,
        start: first.start, end: formatter.string(from: end.addingTimeInterval(30)), objective: "Ampliado")
    try checks.expect("Expansion adds no work or artificial segment fusion", sessions.records()[0].elapsedMs == 240000 && sessions.records()[0].segments?.count == 2)
    _ = try history.undo(expansion)
    try checks.rejects("Overlap with another retained segment rejected", {
        _ = try history.editSegment(id: original.id, index: 0, expected: original,
            start: first.start, end: formatter.string(from: end.addingTimeInterval(120)), objective: "Solape")
    })
    let deleted = try history.deleteSegment(id: original.id, index: 0, expected: original)
    try checks.expect("Deleting retains index and second marker", sessions.records()[0].segments?.count == 2 && sessions.records()[0].segments?[0].removed == true && sessions.records()[0].segments?[1] == original.segments?[1])
    let fields = try CalendarSyncFields(["calendarEvent": .object(["identifier": .string("latest-ack")])])
    try sessions.updateCalendarMetadata(sessionID: original.id, segmentIndex: 0, fields: fields)
    _ = try history.undo(deleted)
    try checks.expect("Undo preserves latest ledger acknowledgement", sessions.records()[0].segments?[0].calendarSync == fields && sessions.records()[0].elapsedMs == original.elapsedMs)
    let edit = try history.edit(id: original.id, patch: HistoryPatch(note: "Concurrent"))
    try checks.rejects("Editor expected snapshot prevents lost updates", {
        _ = try history.edit(id: original.id, patch: HistoryPatch(note: "Stale"), expected: original)
    })
    _ = try history.undo(edit)
}
