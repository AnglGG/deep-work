import Foundation
import Infrastructure
import SoundDomain
import SoundAdapter

@MainActor func persistenceChecks(_ root: URL, _ c: Checks, restore: Bool) throws {
    let directory = root.appendingPathComponent("document")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    if !restore {
        let legacy: [String: Any] = ["version": 1, "settings": ["sound": "youtube", "youtubeURL": "https://www.youtube.com/playlist?list=PLabcdefghij",
            "foreign": "preserved", "youtubeTime": 17, "youtubeIndex": 1,
            "youtubeShuffle": ["playlistID": "PLabcdefghij", "bag": ["aaaaaaaaaaa", "bbbbbbbbbbb", "ccccccccccc"],
                "cursor": 1, "currentID": "bbbbbbbbbbb", "lastPlayedID": "bbbbbbbbbbb", "sessionID": "old", "history": ["bbbbbbbbbbb"], "needsNext": false]],
            "sessions": [["id": "retained", "unknown": ["nested": true]]], "active": NSNull(),
            "calendarDeletions": [["untouched": true]], "unknownEnvelope": 42]
        try JSONSerialization.data(withJSONObject: legacy).write(to: directory.appendingPathComponent("state.json"))
    }
    let document = CompatibleDocument.open(directory: directory)
    let engine = try NativeSoundEngine(directory: root.appendingPathComponent("settings-audio"), bundledDirectory: nil,
        outputMuted: true, youtube: OfflineYouTube())
    let sound = try SoundController(storage: document.soundSettings(), engine: engine, audioControl: SessionControl())
    if restore {
        try c.expect("Separate process restores confirmed preferences and rename", sound.snapshot.volume == 37 && sound.snapshot.library.first?.title == "Concentración")
    } else {
        try c.expect("Legacy URL becomes native library", sound.snapshot.library.first?.id == "list:PLabcdefghij")
        try sound.handle(.play)
        try c.expect("Legacy YouTube position restores into player", engine.snapshot.trackID == "bbbbbbbbbbb" && engine.snapshot.currentTime == 17)
        try sound.setVolume(37); try sound.rename("list:PLabcdefghij", title: "Concentración")
        try document.progressSettings().apply(SoundPatch(["dailyGoalMin": .integer(120)]))
        try sound.setPauseSound(false)
        try c.expect("One canonical document owner", document === CompatibleDocument.open(directory: directory))
    }
    let data = try Data(contentsOf: directory.appendingPathComponent("state.json"))
    let envelope = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    let settings = envelope["settings"] as! [String: Any]
    try c.expect("Sound writes mix with records and foreign settings", (envelope["sessions"] as? [[String: Any]])?.first?["id"] as? String == "retained" && settings["foreign"] as? String == "preserved" && envelope["unknownEnvelope"] as? Int == 42)
    try c.expect("Sound writes preserve deletion ledger", (envelope["calendarDeletions"] as? [[String: Bool]])?.first?["untouched"] == true)
}
