import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let checks = Checks()
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
var error: String?
var becameActive = app.isActive
let observation = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
    object: app, queue: nil) { _ in becameActive = true }
do {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try extensionUIChecks(root, checks)
    try metalChecks(checks)
    try ruleChecks(root, checks)
    try reviewRecoveryChecks(root, checks)
    try preparationChecks(checks)
    try startEditorChecks(checks)
    try activeEditingChecks(root, checks)
    try featureUI(root, checks)
    try motionTransitionChecks(root, checks)
} catch let failure { error = String(describing: failure) }
NotificationCenter.default.removeObserver(observation)
let report: [String: Any] = ["passed":error == nil, "checks":checks.values, "error":error ?? "",
    "verification":["becameActive":becameActive || app.isActive],
    "windowCountVisible":app.windows.filter(\.isVisible).count,
    "nativeAudio":["outputMuted":true], "audioBackend":"none; no audio engine created"]
try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys, .prettyPrinted])
    .write(to: root.appendingPathComponent("native-module.json"))
if let error { fputs(error + "\n", stderr); exit(1) }
