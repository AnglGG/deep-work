// Standalone opt-in probe: no product modules, UI, input, or global audio writes.
import Foundation
import AVFoundation
import CoreAudio

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let rate = Double(CommandLine.arguments[2])!
let channels = Int(CommandLine.arguments[3])!
let mode = CommandLine.arguments[4]
guard !FileManager.default.fileExists(atPath: root.path) else { fatalError("Use a new output directory; preserve earlier reports") }
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
var report: [String: Any] = ["rate": rate, "channels": channels, "mode": mode,
    "pid": ProcessInfo.processInfo.processIdentifier, "globalAudioWrites": false]
report["os"] = ProcessInfo.processInfo.operatingSystemVersionString
report["deviceBefore"] = deviceObservation()
if mode == "hal" {
    report["outputUnit"] = try outputUnitProbe()
    report["passed"] = (report["outputUnit"] as! [String: Any])["passed"]
    try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        .write(to: root.appendingPathComponent("report.json"))
    exit(report["passed"] as! Bool ? 0 : 1)
}
let file = root.appendingPathComponent("silence.wav")
try silence(rate: Int(rate), channels: channels).write(to: file)
let player = try mode == "data" ? AVAudioPlayer(data: Data(contentsOf: file)) : AVAudioPlayer(contentsOf: file)
// Unity gain is safe only here: the locally generated file contains exclusively zero samples.
player.volume = mode == "silent-unity" ? 1 : 0
let prepared = player.prepareToPlay()
let start = ProcessInfo.processInfo.systemUptime
let played: Bool
if mode == "background" {
    let result = PlayResult()
    DispatchQueue.global().async { result.finish(player.play()) }
    while !result.done { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
    played = result.value
} else { played = player.play() }
let elapsed = ProcessInfo.processInfo.systemUptime - start
RunLoop.current.run(until: Date().addingTimeInterval(0.3))
report["player"] = ["prepared": prepared, "playReturned": played, "playCallSeconds": elapsed,
    "playing": player.isPlaying, "currentTime": player.currentTime, "duration": player.duration,
    "gain": player.volume, "format": player.format.description]
report["deviceAfter"] = deviceObservation()
player.stop()
let observation = report["player"] as! [String: Any]
report["passed"] = played && (observation["currentTime"] as! Double) > 0.1
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
    .write(to: root.appendingPathComponent("report.json"))
print(String(data: try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys]), encoding: .utf8)!)
exit(report["passed"] as! Bool ? 0 : 1)
