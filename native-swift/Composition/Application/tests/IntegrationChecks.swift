import Foundation
import NativeApp
import Sessions
import Infrastructure
import CalendarDomain

func integrationChecks(_ root: URL) throws {
    let clock = Clock(), service = Service(root)
    let app = try configured(root, clock, service)
    var errors: [Error] = []
    app.onError = { errors.append($0) }
    try app.commands.start(objective: "Ensayo")
    clock.now += 65000
    try app.commands.pause()
    try app.commands.finish()
    try expect("Real session completes into same History owner", app.sessions.records().count == 1)
    try expect("Lifecycle creates a single durable Calendar marker", service.events.count == 1 && errors.isEmpty)
    let record = app.sessions.records()[0]
    try expect("Lifecycle close elapsed preserved", record.elapsedMs == 65000)
    let receipt = try app.history.edit(id: record.id, patch: HistoryPatch(objective: "Revisado"))
    try expect("History drains before sync and ACKs", try app.document.historyJournal().pendingHistoryMutations().isEmpty)
    try expect("History mutation updates same Calendar event", service.events.count == 1 && service.events[0].title.contains("Revisado"))
    _ = try app.history.undo(receipt)
    try expect("History undo restores external title", service.events[0].title.contains("Ensayo"))
    _ = try app.history.delete(id: record.id)
    try expect("History delete compensates then drains", service.events.isEmpty && app.sessions.records().isEmpty)
    try delayedMutationChecks(root.appendingPathComponent("delayed"))
}
func delayedMutationChecks(_ root: URL) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let clock = Clock(), service = Service(root), app = try configured(root, clock, service)
    try app.commands.start(objective: "Primero")
    clock.now += 65000; try app.commands.pause(); try app.commands.finish()
    // No wake: emulate a crash before callback, followed by another durable mutation.
    let history = try makeSessionHistory(reading: app.sessions)
    let id = app.sessions.records()[0].id
    _ = try history.edit(id: id, patch: HistoryPatch(objective: "Segundo"))
    _ = try history.delete(id: id)
    try expect("Two pending mutations survive missing callback", try app.document.historyJournal().pendingHistoryMutations().count == 2)
    try app.replay()
    try expect("Edited then deleted record drains without stale-state deadlock", try app.document.historyJournal().pendingHistoryMutations().isEmpty)
    try expect("Delayed deletion removes marker without duplication", service.events.isEmpty)
}
