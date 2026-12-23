import Foundation
import Sessions
import Infrastructure

final class FixtureClock: SessionClock {
    var now = 1792872000000.0
    func advance(_ seconds: Double) { now += seconds * 1000 }
}
final class FailingStorage: SessionStorage {
    let underlying: SessionStorage
    var fails = false
    init(_ storage: SessionStorage) { underlying = storage }
    func load() throws -> SessionsArchive { try underlying.load() }
    func save(_ archive: SessionsArchive) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        try underlying.save(archive)
    }
}
final class Checks {
    var checks: [[String: Any]] = []
    func expect(_ name: String, _ value: @autoclosure () throws -> Bool) throws {
        advanced(); let passed = try value()
        checks.append(["name": name, "passed": passed])
        if !passed { throw NSError(domain: name, code: 1) }
    }
}
func fixtureStore(_ directory: URL) throws -> CompatibleSessionStore {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let fixture = """
    {"version":1,"settings":{"minutes":45,"sound":"silent","calendarEnabled":false,
    "calendarPlans":{"fixture":{"priority":true}},"youtubeLibrary":[]},"sessions":[],
    "active":null,"calendarDeletions":[{"id":"retained"}],"fixtureUnknown":{"keep":true}}
    """
    try Data(fixture.utf8).write(to: directory.appendingPathComponent("state.json"))
    return CompatibleSessionStore(directory: directory)
}
