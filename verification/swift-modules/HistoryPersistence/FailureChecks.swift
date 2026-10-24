import Foundation
@testable import Sessions
import Infrastructure

func failureChecks(_ directory: URL) throws {
    try seed(directory)
    let document = CompatibleDocument.open(directory: directory)
    let store = document.sessions()
    let sessions = try owner(store)
    let first = try change(sessions, id: "committed", note: "confirmed")
    let before = sessions.records()
    let file = directory.appendingPathComponent("state.json")
    let backup = directory.appendingPathComponent("saved.json")
    let bytes = try Data(contentsOf: file)
    try FileManager.default.moveItem(at: file, to: backup)
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
    var failed = false
    do { _ = try change(sessions, id: "failed", note: "phantom") } catch { failed = true }
    try expect(failed, "real filesystem error propagates")
    try expect(sessions.records() == before, "real disk failure rolls back Sessions memory")
    try expect(try store.load().records == before, "real disk failure keeps document memory")
    try expect(try document.historyJournal().pendingHistoryMutations() == [first], "failed commit adds no ghost effect")
    try expect(try Data(contentsOf: backup) == bytes, "confirmed bytes remain intact after failed atomic write")
    try FileManager.default.removeItem(at: file)
    try FileManager.default.moveItem(at: backup, to: file)
    try document.progressSettings().apply(.init(["dailyGoalMin": .number(120)]))
    let retried = try change(sessions, id: "failed", note: "retry")
    try expect(try document.historyJournal().pendingHistoryMutations() == [first, retried], "retry appends exactly once")
    let raw = try envelope(directory)
    try expect((raw["settings"] as! [String: Any])["dailyGoalMin"] as? Int == 120, "retry keeps interleaved committed setting")
    // ACK itself must also be transactional on a real write failure.
    try FileManager.default.moveItem(at: file, to: backup)
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
    failed = false
    do { try document.historyJournal().acknowledgeHistoryMutation(id: first.id) } catch { failed = true }
    try expect(failed, "real ACK disk failure propagates")
    try expect(try document.historyJournal().pendingHistoryMutations().count == 2, "failed ACK retains pending for replay")
    try FileManager.default.removeItem(at: file)
    try FileManager.default.moveItem(at: backup, to: file)
}
