import Foundation
import Sessions
import Infrastructure

func metadataChecks(_ root: URL, _ checks: Checks) throws {
    let directory = root.appendingPathComponent("metadata")
    let store = try fixtureStore(directory)
    let clock = FixtureClock()
    let owner = try makeSessions(storage: store, clock: clock, identify: { "metadata-session" })
    try owner.start(objective: "Owned time")
    clock.advance(4)
    try owner.pause()
    let before = owner.snapshot()
    let fields = try CalendarSyncFields(["calendarPending": .bool(true),
        "calendarTarget": .string("fixture-only"), "calendarEvent": .object(["id": .string("event-fixture")])])
    try owner.updateCalendarMetadata(sessionID: "metadata-session", segmentIndex: 0, fields: fields)
    try checks.expect("Calendar metadata cannot change effective time", owner.snapshot().elapsedMs == before.elapsedMs && owner.snapshot().active?.segments?.first?.start == before.active?.segments?.first?.start)
    let restored = try makeSessions(storage: CompatibleSessionStore(directory: directory), clock: clock)
    try checks.expect("Restricted calendar fields restore through compatible JSON", restored.calendarMetadata(sessionID: "metadata-session", segmentIndex: 0) == fields)
    let data = try Data(contentsOf: directory.appendingPathComponent("state.json"))
    let document = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    let segment = ((document["active"] as! [String: Any])["segments"] as! [[String: Any]])[0]
    try checks.expect("Calendar metadata remains in existing flattened schema", segment["calendarPending"] as? Bool == true && segment["calendarSync"] == nil)
    let forged = try JSONDecoder().decode(CalendarSyncFields.self, from: Data("{\"values\":{\"elapsedMs\":9000}}".utf8))
    do {
        try owner.updateCalendarMetadata(sessionID: "metadata-session", segmentIndex: 0, fields: forged)
        try checks.expect("Decoded foreign writes must fail", false)
    } catch { try checks.expect("Calendar port revalidates decoded fields", owner.snapshot().elapsedMs == before.elapsedMs) }
    do { _ = try CalendarSyncFields(["elapsedMs": .number(9000)]); try checks.expect("Foreign writes must fail", false) }
    catch { try checks.expect("Calendar port rejects time fields", true) }
}
