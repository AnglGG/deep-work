import Foundation
import NativeApp

let root = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
var errorText = ""
do {
    if CommandLine.arguments.count > 2 {
        let stage = CommandLine.arguments[2]
        if stage.hasPrefix("lifecycle-") { try lifecycleStage(root, stage) }
        else { try crashStage(root, stage) }
    }
    else { try historyBridgeChecks(root.appendingPathComponent("history-bridge")); try activeEditingChecks(root.appendingPathComponent("active-edit")); try manualChecks(root.appendingPathComponent("manual")); try integrationChecks(root); try preparedChecks(root.appendingPathComponent("prepared")); try rewritePlanChecks(root.appendingPathComponent("rewrite-plan")); try crashChecks(root.appendingPathComponent("crashes")); try lifecycleCrashChecks(root.appendingPathComponent("lifecycle")); try backgroundRuntimeChecks(root.appendingPathComponent("background")) }
} catch { errorText = String(describing: error) }
let report: [String: Any] = ["passed": errorText.isEmpty, "error": errorText,
    "checks": observations,
    "verification": ["becameActive": false], "windowCountVisible": 0, "nativeAudio": ["outputMuted": true],
    "services": "durable external Calendar fake; real Sessions/History/Calendar/Infrastructure/Progress"]
try JSONSerialization.data(withJSONObject: report).write(to: root.appendingPathComponent("native-module.json"))
if !errorText.isEmpty { fputs(errorText + "\n", stderr); exit(1) }
