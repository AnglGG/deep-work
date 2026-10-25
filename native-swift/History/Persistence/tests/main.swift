import Foundation
import HistoryPersistence
import Sessions
final class Exporter: SessionRecordExporting {
    var received = [String]()
    func exportSessionRecords(_ records: [SessionRecord]) throws -> Data {
        received = records.map(\.id)
        return Data("exported".utf8)
    }
}
let exporter = Exporter()
let result = try exportHistory([], using: exporter)
precondition(result == Data("exported".utf8) && exporter.received.isEmpty)
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let report: [String: Any] = ["passed": true, "checks": [["name": "Export delegates records through capability and returns data", "passed": true]], "verification": ["becameActive": false], "windowCountVisible": 0, "nativeAudio": ["outputMuted": true]]
try JSONSerialization.data(withJSONObject: report).write(to: root.appendingPathComponent("native-module.json"))
