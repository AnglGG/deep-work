import AppKit
import DesktopComposition

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let root = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
var checks: [[String: Any]] = [], errorText = "", becameActive = app.isActive
let observer = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
    object: app, queue: nil) { _ in becameActive = true }
do {
    try MainActor.assumeIsolated {
        let check: (String, Bool) throws -> Void = { name, passed in
        checks.append(["name": name, "passed": passed])
        if !passed { throw NSError(domain: name, code: 1) }
        }
        if CommandLine.arguments.contains("--drag-only") { try organizerDragChecks(root.appendingPathComponent("drag"), check); return }
        if CommandLine.arguments.contains("--energy-only") { try organizerEnergyChecks(root.appendingPathComponent("energy"), check); return }
        try organizerChecks(root.appendingPathComponent("organizer"), check)
        if CommandLine.arguments.contains("--organizer-only") { return }
        try mailboxWakeupChecks(root.appendingPathComponent("mailbox-wakeups"), check)
        try test_shouldReportReplayFailure_whenForegroundReturns(root.appendingPathComponent("foreground-failure"), check)
        try test_shouldDiagnoseReadFailure_whenMailboxDirectoryIsMissing(root.appendingPathComponent("mailbox-list-failure"), check)
        try test_shouldRejectUnknownOperation_whenMailboxRequestIsAuthenticated(root.appendingPathComponent("mailbox-operation"), check)
        try test_shouldPreserveCommittedEdit_whenMailboxResponseIsLost(root.appendingPathComponent("mailbox-response-failure"), check)
        try calendarExecutionChecks(root.appendingPathComponent("calendar-execution"), check)
        try calendarContextStartChecks(root.appendingPathComponent("calendar-context"), check)
        try backgroundRefreshChecks(root.appendingPathComponent("background-refresh"), check)
        try calendarLatencyChecks(root.appendingPathComponent("calendar-latency"), check)
        try historyMailboxChecks(root.appendingPathComponent("history-mailbox"), check)
        try t3WorkReaderChecks(root.appendingPathComponent("t3-work"), check)
        try assistantLookupChecks(root.appendingPathComponent("assistant-lookups"), check)
        try notchFeedChecks(check)
        try t3AgentChecks(root.appendingPathComponent("t3-agents"), check)
        try latencyChecks(root.appendingPathComponent("latency"), check)
        // A heavy organizer load; after the latency groups so its leftover layout work never lands in their timings.
        try organizerSwitchingChecks(root.appendingPathComponent("organizer/switching"), check)
        if !CommandLine.arguments.contains("--latency-only") {
            try activeMusicChecks(root.appendingPathComponent("active-music"), check)
            try soundHostingChecks(root.appendingPathComponent("sound-hosting"), check)
            try sessionOverlapRemovalChecks(root.appendingPathComponent("session-context-removal"), check)
            try calendarSettingsChecks(root.appendingPathComponent("calendar-settings"), check)
            try videoSoundChecks(root.appendingPathComponent("video194512"), check)
            try videoWorkChecks(root.appendingPathComponent("video153440"), check)
            try parityChecks(root.appendingPathComponent("parity"), check)
            try desktopChecks(root, check)
            try connectedChecks(root.appendingPathComponent("connected"), check)
        }
    }
} catch { errorText = String(describing: error) }
NotificationCenter.default.removeObserver(observer)
let report: [String: Any] = ["passed": errorText.isEmpty, "error": errorText, "checks": checks,
    "verification": ["becameActive": becameActive || app.isActive], "windowCountVisible": app.windows.filter(\.isVisible).count,
    "nativeAudio": ["outputMuted": true], "services": "external fakes only; real composed domain modules and views"]
try JSONSerialization.data(withJSONObject: report).write(to: root.appendingPathComponent("native-module.json"))
if !errorText.isEmpty { fputs(errorText + "\n", stderr); exit(1) }
