import Foundation
import AppKit

let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let root = URL(fileURLWithPath: CommandLine.arguments[1]); try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
let checks = Checks(); var errorText = ""
do { try orderChecks(checks); try linkChecks(checks); try await engineChecks(checks, root.appendingPathComponent("tasks-domain")); try await moveChecks(checks, root.appendingPathComponent("tasks-domain")); try await storyChecks(checks, root.appendingPathComponent("tasks-domain"), seeds: ProcessInfo.processInfo.environment["SYNC_SEEDS"].flatMap(Int.init) ?? 40) } catch { errorText = String(describing: error) }
let report: [String: Any] = ["passed": errorText.isEmpty, "checks": checks.values, "error": errorText,
    "verification": ["becameActive": app.isActive], "windowCountVisible": app.windows.filter(\.isVisible).count,
    "nativeAudio": ["outputMuted": true], "services": "in-memory task source; no network or keychain"]
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: root.appendingPathComponent("native-module.json"))
if !errorText.isEmpty { fputs(errorText + "\n", stderr); exit(1) }
