import Foundation
@testable import Sessions
import Infrastructure

func configurationChecks(_ directory: URL) throws {
    try seed(directory)
    let document = CompatibleDocument.open(directory: directory), store = document.sessions()
    let stale = try owner(store), writer = try owner(store)
    _ = try change(writer, id: "other-writer", note: "confirmed elsewhere")
    try document.soundSettings().apply(.init(["sound": .string("pink")]))
    let pending = try document.historyJournal().pendingHistoryMutations()
    let original = try envelope(directory)["sessions"] as! [[String: Any]]
    try stale.configure(.init(minutes: 37, mode: "stopwatch"))
    try expect(NSDictionary(dictionary: ["sessions": original]).isEqual(to: ["sessions": try envelope(directory)["sessions"]!]),
               "scoped configuration preserves another writer's confirmed record and extras")
    try expect(try document.historyJournal().pendingHistoryMutations() == pending,
               "scoped configuration preserves another writer's journal and versions")
    try expect(try document.soundSettings().load()["sound"] == .string("pink"), "scoped configuration merges unrelated settings")
    try expect(stale.configuration.minutes == 37 && (try store.load()).configuration == stale.configuration,
               "scoped configuration publishes memory only after confirmed write")
    let file = directory.appendingPathComponent("state.json"), backup = directory.appendingPathComponent("confirmed.json")
    let confirmed = try Data(contentsOf: file), config = stale.configuration
    try FileManager.default.moveItem(at: file, to: backup)
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
    var failed = false
    do { try stale.configure(.init(minutes: 90)) } catch { failed = true }
    try expect(failed && stale.configuration == config, "scoped configuration disk failure preserves owner memory")
    try expect(try store.load().configuration == config && Data(contentsOf: backup) == confirmed,
               "scoped configuration disk failure preserves document and durable bytes")
    try FileManager.default.removeItem(at: file)
    try FileManager.default.moveItem(at: backup, to: file)
    try stale.configure(.init(minutes: 90))
    try expect(try store.load().configuration.minutes == 90, "scoped configuration retry commits once")
    try expect(try document.historyJournal().pendingHistoryMutations() == pending, "retry never consumes pending effects")
}
