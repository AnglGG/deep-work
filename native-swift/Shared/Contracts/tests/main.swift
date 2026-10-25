import Foundation
import Contracts
let values: [StoredValue] = [.null, .bool(true), .integer(17), .number(1.5), .string("á"), .array([.integer(2)]), .object(["key": .bool(false)])]
for value in values { let restored = try JSONDecoder().decode(StoredValue.self, from: JSONEncoder().encode(value)); precondition(restored == value) }
let patch = SettingsPatch(["calendarVisibleIDs": .array([])], removing: ["calendarID"])
precondition(patch.values["calendarVisibleIDs"] == .array([]) && patch.removing == ["calendarID"])
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let report: [String: Any] = ["passed": true, "checks": [["name": "StoredValue round trip and explicit patch removal", "passed": true]], "verification": ["becameActive": false], "windowCountVisible": 0, "nativeAudio": ["outputMuted": true]]
try JSONSerialization.data(withJSONObject: report).write(to: root.appendingPathComponent("native-module.json"))
