import Foundation
import Sessions
import Infrastructure
import AppShell

func restorationChecks(_ root: URL, _ checks: Checks) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    process.arguments = [root.path, "--restore"]
    try process.run(); process.waitUntilExit()
    try checks.expect("Restoration executes in a distinct process", process.terminationStatus == 0)
    let value = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("restored.json"))) as! [String: Any]
    try checks.expect("Separate process restores chosen dark appearance and completed session", value["appearance"] as? String == "dark" && value["records"] as? Int == 1 && value["active"] as? Bool == false)
}
func restore(_ root: URL) throws {
    let directory = root.appendingPathComponent("host")
    let port = makeShellAppearanceStorage(directory: directory)
    let values = try port.load()
    let owner = try makeSessions(storage: CompatibleSessionStore(directory: directory), clock: Clock())
    var appearance = ""
    if case .string(let raw) = values["appearance"] { appearance = raw }
    let result: [String: Any] = ["appearance": appearance, "records": owner.records().count, "active": owner.snapshot().active != nil]
    try JSONSerialization.data(withJSONObject: result).write(to: root.appendingPathComponent("restored.json"))
}
