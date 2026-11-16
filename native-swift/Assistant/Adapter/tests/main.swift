import Foundation
import AssistantAdapter
import AssistantDomain

let root = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
let checks = Checks()
var failure = ""
let done = DispatchSemaphore(value: 0)
Task.detached {
    do {
        try argumentChecks(checks)
        try await runnerChecks(root, checks)
        try await lookupRunnerChecks(root, checks)
        try await systemProcessChecks(root, checks)
    } catch { failure = String(describing: error) }
    done.signal()
}
done.wait()
let report: [String: Any] = ["passed": failure.isEmpty, "checks": checks.values, "error": failure,
    "verification": ["becameActive": false, "observation": "Foundation-only; fake process and /bin/sh scripts, never the real claude CLI"],
    "windowCountVisible": 0, "nativeAudio": ["outputMuted": true, "engine": "none"]]
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
    .write(to: root.appendingPathComponent("native-module.json"))
if !failure.isEmpty { fputs(failure + "\n", stderr); exit(1) }
