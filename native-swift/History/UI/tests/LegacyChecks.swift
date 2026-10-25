import AppKit
import Sessions
import Progress
import HistoryUI

func legacyChecks(_ root: URL, _ checks: Checks) throws {
    let directory = root.appendingPathComponent("legacy")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let fixture = """
    {"version":1,"settings":{"dailyGoalMin":120,"objectivePeriod":"week","sound":"silent"},
    "active":null,"calendarDeletions":[{"id":"untouched"}],"sessions":[
    {"id":"legacy","objective":"Legado","elapsedMs":120000,"endedAt":"2026-10-24T09:00:00Z",
    "quality":2,"result":"Nota antigua","interruptions":3,"legacySentinel":{"preserve":true},
    "calendarEvent":{"identifier":"fixture-event"}}]}
    """
    try Data(fixture.utf8).write(to: directory.appendingPathComponent("state.json"))
    let store = try FixtureStore(directory), clock = Clock()
    let sessions = try makeSessions(storage: store, clock: clock)
    let history = try makeSessionHistory(reading: sessions)
    let progress = ProgressController(reading: sessions, storage: Settings(directory), now: { Date(timeIntervalSince1970: clock.now / 1000) })
    try checks.expect("Legacy missing type mode target normalize through real adapter", sessions.records()[0].kind == "deep" && sessions.records()[0].mode == "timer" && sessions.records()[0].targetMs == 120000)
    let screen = HistoryScreen(reading: sessions, commands: history, progress: progress)
    let window = NSWindow(contentRect: screen.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = screen; screen.layoutSubtreeIfNeeded()
    try click(screen, "details-legacy")
    try checks.expect("Legacy review remains available through real details control", descendantLabels(screen).contains { $0.contains("Nota antigua") && $0.contains("A ratos") })
    try click(screen, "edit-legacy")
    (find(screen, "editor-minutes") as! NSTextField).stringValue = "1"
    try click(screen, "editor-save")
    try checks.expect("Legacy effective-time field saves through owner", sessions.records()[0].elapsedMs == 60000)
    let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("state.json"))) as! [String: Any]
    let records = raw["sessions"] as! [[String: Any]]
    try checks.expect("Edit retains opaque legacy fields and untouched ledger", records[0]["legacySentinel"] != nil && (raw["calendarDeletions"] as? [Any])?.count == 1)
}
func descendantLabels(_ view: NSView) -> [String] {
    (view as? NSTextField).map { [$0.stringValue] } ?? view.subviews.flatMap(descendantLabels)
}
