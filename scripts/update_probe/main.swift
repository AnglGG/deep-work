// Headless host for native-entry/Updates.swift (the product's updater), used by scripts/update_e2e.py.
// PROBE_LOG: file for events; PROBE_FOCUS=1: a focus session is active; PROBE_CHANNEL: stable|nightly.
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let environment = ProcessInfo.processInfo.environment
let logURL = URL(fileURLWithPath: environment["PROBE_LOG"] ?? "/dev/stderr")
func record(_ line: String) {
    let text = "\(Bundle.main.infoDictionary?["CFBundleVersion"] ?? "?") \(line)\n"
    if let handle = try? FileHandle(forWritingTo: logURL) { handle.seekToEndOfFile(); handle.write(Data(text.utf8)); try? handle.close() }
    else { try? Data(text.utf8).write(to: logURL) }
}
var probeUpdates: AppUpdates?
MainActor.assumeIsolated {
    let focus = environment["PROBE_FOCUS"] == "1"
    let updates = AppUpdates(focusActive: { focus }, log: record)
    probeUpdates = updates
    if let channel = environment["PROBE_CHANNEL"] { updates.channel = channel }
    let finals = ["ready-on-quit", "refused", "up-to-date", "aborted", "download-failed"]
    updates.onEvent = { event in
        guard finals.contains(where: { event.hasPrefix($0) }) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { record("quit"); NSApp.terminate(nil) }
    }
    guard updates.start() else { record("not-started"); exit(2) }
    updates.updater?.checkForUpdatesInBackground()
}
DispatchQueue.main.asyncAfter(deadline: .now() + 180) { record("timeout"); exit(3) }
app.run()
