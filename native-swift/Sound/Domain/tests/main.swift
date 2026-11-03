import Foundation
import SoundDomain

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let checks = Checks()
var failure = ""
do {
    try MainActor.assumeIsolated {
    try selectionIntentChecks(checks)
    let storage = MemorySettings(), engine = Player(), session = SessionControl()
    let sound = try SoundController(storage: storage, engine: engine, audioControl: session, permute: { $0 })
    try libraryChecks(sound, storage, engine, checks)
    try playbackChecks(sound, storage, engine, session, checks)
    try queueChecks(checks)
    try queueReconciliationChecks(checks)
    try duplicatePlaylistChecks(checks)
    }
} catch { failure = String(describing: error) }
let report: [String: Any] = ["passed": failure.isEmpty, "checks": checks.values, "error": failure,
    "verification": ["becameActive": false, "observation": "Foundation-only; no AppKit or audio handles"],
    "windowCountVisible": 0, "nativeAudio": ["outputMuted": true, "engine": "offline fixture"]]
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
    .write(to: root.appendingPathComponent("native-module.json"))
if !failure.isEmpty { fputs(failure + "\n", stderr); exit(1) }
