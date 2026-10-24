import Foundation
import Sessions
import Infrastructure
import Contracts

func blockingDocumentFile(_ directory: URL, _ body: () throws -> Void) throws {
    let file = directory.appendingPathComponent("state.json")
    let backup = directory.appendingPathComponent("acknowledged.json")
    try FileManager.default.moveItem(at: file, to: backup)
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
    defer {
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.moveItem(at: backup, to: file)
    }
    try body()
}
func documentFailureChecks(_ directory: URL, _ document: CompatibleDocument,
                           _ sessions: any SessionsAPI, _ checks: Checks) throws {
    let sound = document.soundSettings()
    let previous = try Data(contentsOf: directory.appendingPathComponent("state.json"))
    try blockingDocumentFile(directory) {
        do {
            try sound.apply(SettingsPatch(["volume": .integer(99)]))
            try checks.expect("Blocked real file write must fail", false)
        } catch {
            try checks.expect("Failed settings save leaves acknowledged memory intact", try sound.load()["volume"] == .integer(7))
        }
        do {
            try sessions.configure(SessionConfiguration(minutes: 99))
            try checks.expect("Blocked session write must fail", false)
        } catch {
            try checks.expect("Session rollback preserves logical configuration", sessions.snapshot().configuration.minutes == 37)
        }
    }
    try checks.expect("Failed writes preserve acknowledged disk bytes",
        try Data(contentsOf: directory.appendingPathComponent("state.json")) == previous)
    try document.calendarSettings().apply(SettingsPatch(["calendarEnabled": .bool(false)]))
    try sound.apply(SettingsPatch(["volume": .integer(8)]))
    try sessions.configure(SessionConfiguration(minutes: 38))
    try checks.expect("Retry merges latest settings without publishing failed candidate",
        try sound.load()["volume"] == .integer(8) && document.calendarSettings().load()["calendarEnabled"] == .bool(false)
        && sessions.records().count == 1 && sessions.snapshot().configuration.minutes == 38)
}
