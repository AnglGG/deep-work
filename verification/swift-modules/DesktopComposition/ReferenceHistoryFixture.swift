import Foundation

// Same fixed nine-record input as HistoryUI/reference and legacy simplify-appearance.
func seedReferenceHistory(_ directory: URL) throws {
    let now = Date(timeIntervalSince1970: 1792878609)
    let times = [8100000,4500000,1800000,1500000,1200000,900000,600000,300000,120000]
    let records: [[String: Any]] = times.enumerated().map { index, elapsed in
        let name = index == 0 ? "Una tarea larga que conserva su nombre completo al truncarse en el desglose por objetivo" : index == 1 ? "Calendario · Preparar la siguiente entrega" : index == 2 ? "" : "Proyecto \(index + 1)"
        let end = ISO8601DateFormatter().string(from: now.addingTimeInterval(index == 0 ? 0 : -86400))
        return ["id":"objective-visual-\(index)","kind":index % 2 == 0 ? "deep":"shallow", "objective":name,
            "elapsedMs":elapsed,"endedAt":end,"startedAt":end,"targetMs":elapsed,"mode":"timer",
            "phase":"finished","audioPaused":false]
    }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let state: [String: Any] = ["version":1, "settings":["sound":"silent"], "sessions":records, "active":NSNull()]
    try JSONSerialization.data(withJSONObject: state).write(to: directory.appendingPathComponent("state.json"))
}
