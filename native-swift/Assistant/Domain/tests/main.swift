import Foundation
import AssistantDomain

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let checks = Checks()
var failure = ""
do {
    try contextChecks(checks)
    try parserChecks(checks)
    try dependencyChecks(checks)
    try slotChecks(checks)
    try promptChecks(checks)
    try dayPlanChecks(checks)
    try insightsChecks(checks)
    try dayDriftChecks(checks)
} catch { failure = String(describing: error) }
let report: [String: Any] = ["passed": failure.isEmpty, "checks": checks.values, "error": failure,
    "verification": ["becameActive": false, "observation": "Foundation-only; no AppKit, no process, no network"],
    "windowCountVisible": 0, "nativeAudio": ["outputMuted": true, "engine": "none"]]
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
    .write(to: root.appendingPathComponent("native-module.json"))
if !failure.isEmpty { fputs(failure + "\n", stderr); exit(1) }
