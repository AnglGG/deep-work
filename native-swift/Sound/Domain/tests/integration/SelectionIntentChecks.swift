import Foundation
import SoundDomain

@MainActor func selectionIntentChecks(_ c: Checks) throws {
    for action in ["playing", "paused", "cancelled", "session-paused"] {
        let engine = Player()
        let sound = try SoundController(storage: MemorySettings(), engine: engine, audioControl: SessionControl())
        try sound.add("https://youtube.com/playlist?list=PLabcdefghij")
        sound.setSession(id: "active", running: action != "paused", review: false)
        if action != "paused" { try sound.play() }
        // Source choice starts a connection before its acknowledgement can be processed.
        try sound.choose(.youtube)
        if action == "cancelled" { try sound.cancelConnection() }
        if action == "session-paused" { try sound.handle(.pause) }
        try sound.selectSource("list:PLabcdefghij")
        try c.expect("Direct YouTube selection preserves intent: " + action, engine.snapshot.playing == (action == "playing"))
        try c.expect("Direct selection commits the chosen source: " + action, sound.snapshot.youtubeURL.contains("PLabcdefghij"))
    }
}
