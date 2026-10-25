import Foundation
import Sessions
import Progress

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let checks = Checks()
var failure: String?
do {
    let store = try FixtureStore(root), clock = Clock(), settings = Settings(root)
    let sessions = try makeSessions(storage: store, clock: clock)
    try seed(sessions, clock: clock)
    let date = { Date(timeIntervalSince1970: clock.now / 1000) }
    let progress = ProgressController(reading: sessions, storage: settings, exporter: store, now: date)
    let week = try progress.snapshot()
    try checks.expect("Seven days derive saved totals and both kinds", week.days.count == 7 && week.totalMs == 1200000 && week.days.last?.deepMs == 600000 && week.days.last?.shallowMs == 600000)
    try checks.expect("Objectives derive percentages without owning records", week.objectives.count == 2 && week.objectives.allSatisfy { $0.percent == 50 })
    try progress.changeGoal(by: 1000)
    try checks.expect("Goal clamps upper bound", try progress.snapshot().goalMinutes == 600)
    try progress.changeGoal(by: -1000)
    try progress.changePeriod("month")
    let restarted = ProgressController(reading: sessions, storage: Settings(root), now: date)
    try checks.expect("Settings restore from isolated storage", try restarted.snapshot().goalMinutes == 30 && restarted.snapshot().period == "month")
    settings.fails = true
    try checks.rejects("Failed settings save propagates", { try progress.changeGoal(by: 30) })
    settings.fails = false
    try checks.expect("Failed settings leave confirmed value", try progress.snapshot().goalMinutes == 30)
    try checks.rejects("Unknown period rejected", { try progress.changePeriod("year") })
    try progress.export(to: DirectoryProgressExport(directory: root))
    let export = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("deep-work.json"))) as! [String: Any]
    try checks.expect("Export writes existing version and all sessions", export["version"] as? Int == 1 && (export["sessions"] as? [Any])?.count == 2)
    let commands = try makeSessionHistory(reading: sessions)
    let deleted = try commands.delete(id: sessions.records()[0].id)
    try checks.expect("Deletion changes totals immediately", try progress.snapshot().totalMs == 600000)
    _ = try commands.undo(deleted)
    try checks.expect("Undo restores totals", try progress.snapshot().totalMs == 1200000)
    try sessions.start(objective: "Active")
    clock.now += 30000
    try checks.expect("Active time included only in seven-day chart", try progress.snapshot().totalMs == 1230000 && progress.snapshot().objectives.count == 2)
    try aggregationChecks(root, checks)
    try dateCompatibilityChecks(checks)
} catch { failure = String(describing: error) }
let report: [String: Any] = ["passed": failure == nil, "checks": checks.values, "error": failure ?? "",
    "verification": ["becameActive": false], "windowCountVisible": 0,
    "nativeAudio": ["outputMuted": true], "effects": "Foundation only; no AppKit or audio engine"]
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: root.appendingPathComponent("native-module.json"))
if let failure { fputs(failure + "\n", stderr); exit(1) }
