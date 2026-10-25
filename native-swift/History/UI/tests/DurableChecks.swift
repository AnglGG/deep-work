import AppKit
import Sessions
import Progress
import Infrastructure
import HistoryUI

func durableChecks(_ root: URL, _ checks: Checks) throws {
    let directory = root.appendingPathComponent("durable-history")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let fixture = """
    {"version":1,"settings":{},"active":null,"calendarDeletions":[{"id":"untouched"}],"sessions":[
    {"id":"opaque","objective":"Legado","elapsedMs":120000,"endedAt":"2026-10-24T09:02:00Z",
    "reviewDraft":"Borrador anterior","legacyMarker":{"keep":[1,2]},"segments":[
    {"start":"2026-10-24T09:00:00Z","end":"2026-10-24T09:02:00Z","elapsedMs":120000,"legacySegment":{"token":7}}]}]}
    """
    try Data(fixture.utf8).write(to: directory.appendingPathComponent("state.json"))
    let store = try FixtureStore(directory), sessions = try makeSessions(storage: store, clock: Clock())
    let journal = CompatibleDocument.open(directory: directory).historyJournal()
    let history = try makeSessionHistory(reading: sessions) // Deliberately omit wake callback.
    let original = sessions.records()[0]
    let progress = ProgressController(reading: sessions, storage: Settings(directory), exporter: store)
    let screen = HistoryScreen(reading: sessions, commands: history, progress: progress)
    let window = NSWindow(contentRect: screen.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = screen; screen.layoutSubtreeIfNeeded()
    try click(screen, "details-opaque")
    try checks.expect("Typed legacy review draft appears through details control", hasText(screen, "Borrador anterior"))
    let deletion = try history.delete(id: original.id)
    let pending = try journal.pendingHistoryMutations()
    try checks.expect("Delete commits full journal before callback independently", sessions.records().isEmpty && pending.count == 1 && pending[0].before == original && pending[0].after == nil)
    let process = Process(); process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    process.arguments = [root.path, "--durable-restore"]; try process.run(); process.waitUntilExit()
    try checks.expect("Independent reopening finds deletion and replay despite omitted callback", process.terminationStatus == 0)
    _ = try history.undo(deletion)
    try checks.expect("Delete undo preserves opaque record and segment snapshots", sessions.records()[0] == original && (try journal.pendingHistoryMutations().last?.before) == nil)
    let edit = try history.edit(id: original.id, patch: HistoryPatch(note: ""))
    try checks.expect("Clearing historical note clears typed fallback without resurrection", sessions.records()[0].result == "" && sessions.records()[0].reviewDraft == "")
    let cleared = Process(); cleared.executableURL = process.executableURL
    cleared.arguments = [root.path, "--cleared-restore"]; try cleared.run(); cleared.waitUntilExit()
    try checks.expect("Independent reopening keeps cleared result and review draft empty", cleared.terminationStatus == 0)
    let fields = try CalendarSyncFields(["calendarEvent": .object(["identifier": .string("current-ack")])])
    try sessions.updateCalendarMetadata(sessionID: original.id, segmentIndex: nil, fields: fields)
    let current = sessions.records()[0]
    _ = try history.undo(edit)
    try checks.expect("Undo journals actual current metadata and preserves acknowledgement", try journal.pendingHistoryMutations().last?.before == current && sessions.records()[0].calendarSync == fields)
    let before = sessions.records()[0]
    let segment = try history.editSegment(id: before.id, index: 0, expected: before,
        start: before.segments![0].start, end: "2026-10-24T09:01:00Z", objective: "Acortado")
    try checks.expect("Temporal edit uses durable segment operation and opaque snapshot", try journal.pendingHistoryMutations().last?.operation == .editSegment && sessions.records()[0].segments?[0].compatibilityPayload == original.segments?[0].compatibilityPayload)
    _ = try history.undo(segment)
    try progress.export(to: DirectoryProgressExport(directory: directory))
    let data = try Data(contentsOf: directory.appendingPathComponent("deep-work.json"))
    let exported = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    try checkOpaqueExport(exported["sessions"] as! [[String: Any]], checks)
    let count = try journal.pendingHistoryMutations().count
    store.fails = true
    try checks.rejects("Failed historical commit rejects before publishing", { _ = try history.delete(id: original.id) })
    try checks.expect("Failed historical commit leaves record and journal unchanged", try sessions.records().count == 1 && journal.pendingHistoryMutations().count == count)
    try checks.expect("Durable UI fixture stays hidden and inactive", !window.isVisible && !NSApp.isActive)
}
func durableRestoreChecks(_ root: URL, _ checks: Checks) throws {
    let directory = root.appendingPathComponent("durable-history")
    let store = try FixtureStore(directory), sessions = try makeSessions(storage: store, clock: Clock())
    let pending = try CompatibleDocument.open(directory: directory).historyJournal().pendingHistoryMutations()
    try checks.expect("Reopened archive and journal are one acknowledged atomic state", sessions.records().isEmpty && pending.count == 1 && pending[0].operation == .delete)
    let records = try JSONSerialization.jsonObject(with: store.exportSessionRecords([pending[0].before!])) as! [[String: Any]]
    try checkOpaqueExport(records, checks)
}
func checkOpaqueExport(_ records: [[String: Any]], _ checks: Checks) throws {
    let record = records[0], segment = (record["segments"] as! [[String: Any]])[0]
    try checks.expect("Injected exporter retains legacy fields without internal wrappers", record["legacyMarker"] != nil && record["reviewDraft"] as? String == "Borrador anterior" && segment["legacySegment"] != nil && record["compatibilityPayload"] == nil && segment["compatibilityPayload"] == nil)
}

func clearedRestoreChecks(_ root: URL, _ checks: Checks) throws {
    let store = try FixtureStore(root.appendingPathComponent("durable-history"))
    let sessions = try makeSessions(storage: store, clock: Clock())
    try checks.expect("Cleared legacy fallback stays empty after process restart", sessions.records().count == 1 && sessions.records()[0].result == "" && sessions.records()[0].reviewDraft == "")
}
