// Reads (and optionally writes) a state.json with one build's Infrastructure, for scripts/state_roundtrip.py.
// `write N` leaves what a day leaves: minutes, a planned block, a setting of its own and a session paused, resumed and finished.
import Contracts
import Foundation
import Sessions
import Infrastructure

final class Clock: SessionClock { var now: Double; init(_ now: Double) { self.now = now } }

let arguments = CommandLine.arguments
let document = CompatibleDocument.open(directory: URL(fileURLWithPath: arguments[1]))
let sorted = JSONEncoder(); sorted.outputFormatting = [.sortedKeys]
var result: [String: Any]
do {
    let store = document.sessions(), calendar = document.calendarSettings()
    if arguments[2] == "write" {
        let n = Int(arguments[3])!, clock = Clock(1_792_872_000_000 + Double(n) * 3_600_000)
        try store.saveConfiguration(SessionConfiguration(minutes: n))
        var plans: [String: StoredValue] = [:]
        if case .object(let known)? = try calendar.load()["calendarPlans"] { plans = known }
        plans["día/\(n)"] = .object(["priority": .bool(true), "n": .integer(1), "título": .string("Año «\(n)»"), "nada": .null, "x": .number(0.5)])
        try calendar.apply(SettingsPatch(["calendarPlans": .object(plans), "calendarVisibleIDs": .array([.string("a/b"), .string("\(n)")])]))
        let sessions = try makeSessions(storage: store, clock: clock, identify: { "s\(n)" })
        try sessions.start(objective: "Año «\(n)»"); clock.now += 60_000
        try sessions.pause(); clock.now += 60_000
        try sessions.resume(); clock.now += 60_000
        try sessions.finish()
    }
    let archive = try store.load()
    func text(_ value: some Encodable) throws -> String { String(decoding: try sorted.encode(value), as: UTF8.self) }
    result = ["ok": true, "minutes": archive.configuration.minutes, "sessions": archive.records.map(\.id).sorted(), "active": archive.active != nil,
              "records": try archive.records.map { try text($0) }.sorted(), "settings": try text(calendar.load())]
} catch {
    result = ["ok": false, "error": error.localizedDescription]
}
print(String(decoding: try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]), as: UTF8.self))
