import Foundation
import Sessions
import Infrastructure
import Composition
import Contracts

func compositionChecks(_ root: URL, _ checks: Checks) throws {
    let clock = FixtureClock()
    let storage = FailingStorage(try fixtureStore(root.appendingPathComponent("composition")))
    var sounds: [SessionSoundIntent] = []
    var statuses: [ShellSessionStatus] = []
    let app = try SessionComposition(storage: storage, clock: clock, dark: false,
        sound: { sounds.append($0) }, shell: { statuses.append($0) })
    storage.fails = true
    do { try app.start(objective: "failed"); try checks.expect("Composition write must fail", false) }
    catch { try checks.expect("Failed persistence emits no sound or shell success", sounds.isEmpty && statuses.isEmpty) }
    storage.fails = false
    try app.start(objective: "Fixture")
    try app.audioControl.setAudioPaused(true)
    try checks.expect("Composition exposes restricted audio and calendar capabilities",
        app.sessions.snapshot().active?.audioPaused == true &&
        app.calendarMetadata.calendarMetadata(sessionID: "missing", segmentIndex: nil) == nil)
    clock.advance(8)
    try app.pause()
    try app.finish()
    try checks.expect("Composition connects sound intents after committed transitions", sounds.count == 4)
    try checks.expect("Shell receives derived status without mutable state", statuses.last?.phase == "ready" && app.sessions.records().first?.elapsedMs == 8000)
}
