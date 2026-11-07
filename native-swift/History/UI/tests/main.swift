import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let checks = Checks()
var failure: String?
do {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    if CommandLine.arguments.contains("--restore") { try restoreChecks(root, checks) }
    else if CommandLine.arguments.contains("--durable-restore") { try durableRestoreChecks(root, checks) }
    else if CommandLine.arguments.contains("--cleared-restore") { try clearedRestoreChecks(root, checks) }
    else {
        try durableChecks(root, checks)
        try domainChecks(root, checks)
        try segmentChecks(root, checks)
        try restoreProcess(root, checks)
        try uiChecks(root, checks)
        try extendedUIChecks(root, checks)
        try growthChecks(root, checks)
        try sideEffectUIChecks(root, checks)
        try referenceChecks(root, checks)
        try legacyChecks(root, checks)
    }
} catch { failure = String(describing: error) }
let reportName = CommandLine.arguments.contains("--cleared-restore") ? "native-cleared-restore.json" :
    CommandLine.arguments.contains("--restore") ? "native-restore.json" :
    CommandLine.arguments.contains("--durable-restore") ? "native-durable-restore.json" : "native-module.json"
let report: [String: Any] = ["passed": failure == nil, "checks": checks.values, "error": failure ?? "",
    "verification": ["becameActive": app.isActive], "windowCountVisible": app.windows.filter(\.isVisible).count,
    "nativeAudio": ["outputMuted": true], "effects": "No audio engine constructed; local AppKit actions only"]
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: root.appendingPathComponent(reportName))
if let failure { fputs(failure + "\n", stderr); exit(1) }
