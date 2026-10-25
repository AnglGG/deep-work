import Foundation
import NativeApp
import Sessions
import Infrastructure
import CalendarDomain

func child(_ root: URL, _ stage: String, expected: Int32 = 0) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
    process.arguments = [root.path, stage]
    try process.run(); process.waitUntilExit()
    try expect("Crash subprocess " + stage, process.terminationStatus == expected)
}
func crashChecks(_ root: URL) throws {
    for cut in ["before-callback", "partial-reconcile", "before-ack", "after-effect"] {
        let path = root.appendingPathComponent(cut)
        try child(path, "seed")
        try child(path, cut, expected: 73)
        try child(path, "replay")
        try child(path, "replay")
    }
}
func crashStage(_ root: URL, _ stage: String) throws {
    let clock = Clock(), service = Service(root), app = try configured(root, clock, service)
    if stage == "seed" {
        try app.commands.start(objective: "Crash")
        clock.now += 65000; try app.commands.pause(); clock.now += 65000
        try app.commands.resume(); clock.now += 65000; try app.commands.finish()
        try expect("Crash fixture has two real segments", service.events.count == 2)
        return
    }
    if stage == "replay" {
        try app.replay()
        try expect("Reopen drains history journal", try app.document.historyJournal().pendingHistoryMutations().isEmpty)
        try expect("Reopen drains compensation queue", try app.document.calendarDeletions().loadDeletions().isEmpty)
        try expect("Replay does not duplicate or lose events", service.events.count == app.sessions.records().count * 2)
        if let record = app.sessions.records().first {
            try expect("Replay preserves final title", service.events.allSatisfy { $0.title.contains(record.objective) })
        }
        return
    }
    let history = try makeSessionHistory(reading: app.sessions)
    let id = app.sessions.records()[0].id
    if stage == "partial-reconcile" {
        _ = try history.edit(id: id, patch: HistoryPatch(objective: "Crash edit"))
        let metadata = CrashMetadata(app.sessions)
        let calendar = try CalendarController(storage: app.document.calendarSettings(), deletions: app.document.calendarDeletions(),
            service: service, reading: app.sessions, metadata: metadata)
        try calendar.reconcileHistoryMutation(app.document.historyJournal().pendingHistoryMutations()[0])
    } else {
        _ = try history.delete(id: id)
        if stage == "before-callback" { exit(73) }
        try app.calendar.reconcileHistoryMutation(app.document.historyJournal().pendingHistoryMutations()[0])
        if stage == "before-ack" { exit(73) }
        try app.document.historyJournal().acknowledgeHistoryMutation(id: app.document.historyJournal().pendingHistoryMutations()[0].id)
        service.afterEffect = { exit(73) }
        try app.replay()
    }
    throw NSError(domain: "Crash hook was not reached", code: 1)
}
final class CrashMetadata: SessionCalendarMetadata {
    let owner: any SessionsAPI
    init(_ owner: any SessionsAPI) { self.owner = owner }
    func calendarMetadata(sessionID: String, segmentIndex: Int?) -> CalendarSyncFields? {
        owner.calendarMetadata(sessionID: sessionID, segmentIndex: segmentIndex)
    }
    func updateCalendarMetadata(sessionID: String, segmentIndex: Int?, fields: CalendarSyncFields) throws {
        try owner.updateCalendarMetadata(sessionID: sessionID, segmentIndex: segmentIndex, fields: fields)
        exit(73) // Actual process loss after the first durable partial metadata write.
    }
}
