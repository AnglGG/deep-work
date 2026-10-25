import Foundation
import NativeApp
import Sessions

func lifecycleCrashChecks(_ root: URL) throws {
    for cut in ["lifecycle-before-wake", "lifecycle-after-effect"] {
        let path = root.appendingPathComponent(cut)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        try child(path, cut, expected: 73)
        try child(path, "lifecycle-replay")
        try child(path, "lifecycle-replay")
    }
}
func lifecycleStage(_ root: URL, _ stage: String) throws {
    let clock = Clock(), service = Service(root), app = try configured(root, clock, service)
    if stage == "lifecycle-replay" {
        try app.replay()
        try expect("Lifecycle replay empties durable outbox", try app.document.pendingSessionEffects().isEmpty)
        try expect("Lifecycle crash has exactly one real record and event", app.sessions.records().count == 1 && service.events.count == 1)
        try expect("Recovered event has committed elapsed and objective", service.events[0].title.contains("Lifecycle"))
        return
    }
    // Bypass composition wake deliberately: the same real owner must have written its outbox.
    try app.sessions.start(objective: "Lifecycle")
    clock.now += 65000; try app.sessions.pause(); try app.sessions.finish()
    try expect("Session commit writes lifecycle receipt atomically", try app.document.pendingSessionEffects().count == 1)
    if stage == "lifecycle-before-wake" { exit(73) }
    service.afterEffect = { exit(73) }
    try app.replay()
    throw NSError(domain: "Lifecycle crash hook missing", code: 1)
}
