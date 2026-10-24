import Foundation
import Sessions

func restoreProcess(_ root: URL, _ checks: Checks) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    process.arguments = [root.path, "--restore"]
    try process.run(); process.waitUntilExit()
    try checks.expect("Independent process reloads edited history", process.terminationStatus == 0)
}
func restoreChecks(_ root: URL, _ checks: Checks) throws {
    let store = try FixtureStore(root.appendingPathComponent("domain"))
    let sessions = try makeSessions(storage: store, clock: Clock())
    try checks.expect("Separate process sees last acknowledged note", sessions.records().count == 2 && sessions.records()[0].result == "second")
}
