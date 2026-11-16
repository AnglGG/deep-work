import Foundation
import DeepWorkMCP

let root = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
let checks = Checks()
var failure = ""
let done = DispatchSemaphore(value: 0)
Task.detached {
    do {
        let token = try tokenChecks(root, checks)
        try await serverChecks(root, checks, token: token)
        try await limitChecks(checks, token: token)
        try await lookupChecks(checks, token: token)
        try isolationChecks(checks)
    } catch { failure = String(describing: error) }
    done.signal()
}
done.wait()
let report: [String: Any] = ["passed": failure.isEmpty, "checks": checks.values, "error": failure,
    "verification": ["becameActive": false, "observation": "Foundation/Network only; real loopback HTTP on 127.0.0.1, servers stopped before exit, no outbound network"],
    "windowCountVisible": 0, "nativeAudio": ["outputMuted": true, "engine": "none"]]
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
    .write(to: root.appendingPathComponent("native-module.json"))
if !failure.isEmpty { fputs(failure + "\n", stderr); exit(1) }
