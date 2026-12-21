// Reads (and optionally writes) a state.json with one build's Infrastructure, for scripts/state_roundtrip.py.
import Foundation
import Sessions
import Infrastructure

let arguments = CommandLine.arguments
let document = CompatibleDocument.open(directory: URL(fileURLWithPath: arguments[1]))
var result: [String: Any]
do {
    let store = document.sessions()
    if arguments[2] == "write" { try store.saveConfiguration(SessionConfiguration(minutes: Int(arguments[3])!)) }
    let archive = try store.load()
    result = ["ok": true, "minutes": archive.configuration.minutes, "sessions": archive.records.map(\.id)]
} catch {
    result = ["ok": false, "error": error.localizedDescription]
}
print(String(decoding: try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]), as: UTF8.self))
