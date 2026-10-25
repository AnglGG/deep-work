import Foundation
import Sessions
import Contracts
import Infrastructure

final class Clock: SessionClock { var now = 1792832400000.0 }
final class FixtureStore: SessionHistoryStorage, SessionRecordExporting {
    let underlying: CompatibleSessionStore
    var fails = false
    init(_ root: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        underlying = CompatibleDocument.open(directory: root).sessions()
    }
    func commitHistory(_ archive: SessionsArchive, mutation: SessionHistoryMutation, expectedBefore: SessionRecord?) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        try underlying.commitHistory(archive, mutation: mutation, expectedBefore: expectedBefore)
    }
    func exportSessionRecords(_ records: [SessionRecord]) throws -> Data { try underlying.exportSessionRecords(records) }
    func load() throws -> SessionsArchive { try underlying.load() }
    func save(_ archive: SessionsArchive) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        try underlying.save(archive)
    }
}
final class Settings: ProgressSettingsStorage {
    let underlying: any ProgressSettingsStorage
    var fails = false
    init(_ root: URL) { underlying = CompatibleDocument.open(directory: root).progressSettings() }
    func load() throws -> [String: StoredValue] { try underlying.load() }
    func apply(_ patch: SettingsPatch) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        try underlying.apply(patch)
    }
}
final class Checks {
    var values: [[String: Any]] = []
    func expect(_ name: String, _ value: @autoclosure () throws -> Bool) throws {
        let passed = try value(); values.append(["name": name, "passed": passed])
        if !passed { throw NSError(domain: name, code: 1) }
    }
    func rejects(_ name: String, _ action: () throws -> Void) throws {
        var rejected = false
        do { try action() } catch { rejected = true }
        try expect(name, rejected)
    }
}
func seed(_ sessions: any SessionsAPI, clock: Clock, count: Int = 2) throws {
    for index in 0..<count {
        try sessions.configure(SessionConfiguration(minutes: 45, kind: index % 2 == 0 ? "deep" : "shallow"))
        try sessions.start(objective: index % 2 == 0 ? "Diseñar" : "Correo")
        clock.now += 600000
        try sessions.finish()
        clock.now += 60000
    }
}
