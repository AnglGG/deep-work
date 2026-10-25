import Foundation
import Infrastructure

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
do {
    if CommandLine.arguments.contains("--reopen-unchanged") {
        try reopenedUnchangedChecks(directory)
    } else if CommandLine.arguments.contains("--crash-after-commit") {
        try crashWrite(directory)
    } else if CommandLine.arguments.contains("--reopen") {
        try reopenChecks(directory)
    } else {
        try manualBoundaryChecks(directory.appendingPathComponent("manual-boundaries"))
        try manualFailureChecks(directory.appendingPathComponent("manual-failure"))
        try manualChecks(directory.appendingPathComponent("manual"))
        try configurationChecks(directory.appendingPathComponent("configuration"))
        try unchangedChecks(directory.appendingPathComponent("unchanged"))
        try compatibilityChecks(directory.appendingPathComponent("compatibility"))
        try journalChecks(directory.appendingPathComponent("journal"))
        try failureChecks(directory.appendingPathComponent("failure"))
        try capabilityChecks(directory.appendingPathComponent("capability"))
        try segmentChecks(directory.appendingPathComponent("segments"))
        try activeChecks(directory.appendingPathComponent("active"))
        try draftChecks(directory.appendingPathComponent("draft"))
        try recoveryChecks(directory.appendingPathComponent("recovery"))
        try concurrencyChecks(directory.appendingPathComponent("concurrency"))
        let crash = Process()
        crash.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        crash.arguments = [directory.appendingPathComponent("crash").path, "--crash-after-commit"]
        try crash.run()
        crash.waitUntilExit()
        try expect(crash.terminationStatus == 0, "writer exited after commit before callback")
        try crashReopen(directory.appendingPathComponent("crash"))
        let child = Process()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        child.arguments = [directory.appendingPathComponent("journal").path, "--reopen"]
        try child.run()
        child.waitUntilExit()
        try expect(child.terminationStatus == 0, "pending replay restored in separate process")
    }
    let report: [String: Any] = ["passed": true, "checks": checks,
        "verification": ["becameActive": false], "windowCountVisible": 0,
        "nativeAudio": ["outputMuted": true]]
    // Foundation-only executable: no application, windows or audio engine is constructed.
    try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys, .prettyPrinted])
        .write(to: directory.appendingPathComponent("native-module.json"))
    print("HistoryPersistence: \(checks.count) checks passed")
} catch {
    fputs("HistoryPersistence failure: \(error)\n", stderr)
    exit(1)
}
