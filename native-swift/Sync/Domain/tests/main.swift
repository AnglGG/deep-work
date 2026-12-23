import Foundation
import AppKit

if let place = CommandLine.arguments.firstIndex(of: "--phone") { await folderPhone(CommandLine.arguments[place + 1], CommandLine.arguments[place + 2]); exit(0) }
if CommandLine.arguments.count > 4, CommandLine.arguments[1] == "--stories", let from = Int(CommandLine.arguments[3]), let to = Int(CommandLine.arguments[4]) {
    FileHandle.standardOutput.write(try JSONEncoder().encode(await tell(calm: CommandLine.arguments[2] == "calm", seeds: from..<to))); exit(0)
}
// The rules alone, for checking that a broken copy of the module is noticed.
if CommandLine.arguments.contains("--rules") { do { try await rulesChecks(Checks()); exit(0) } catch { print((error as NSError).domain); exit(1) } }
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let root = URL(fileURLWithPath: CommandLine.arguments[1]); try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
let checks = Checks(); var errorText = "", measures: [String: Double] = [:]
do {
    try await rulesChecks(checks)
    try await fileChecks(checks, root)
    try await storyChecks(checks, seeds: ProcessInfo.processInfo.environment["SYNC_SEEDS"].flatMap(Int.init) ?? 300)
    measures = try await sizeChecks(checks, root)
} catch { errorText = String(describing: error) }
let report: [String: Any] = ["passed": errorText.isEmpty, "checks": checks.values, "error": errorText, "measures": measures,
    "verification": ["becameActive": app.isActive], "windowCountVisible": app.windows.filter(\.isVisible).count,
    "services": "none"]
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: root.appendingPathComponent("native-module.json"))
if !errorText.isEmpty { fputs(errorText + "\n", stderr); exit(1) }
