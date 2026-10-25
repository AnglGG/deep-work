import Foundation
import Sessions

func referenceRecords() throws -> [SessionRecord] {
    let now = Date(timeIntervalSince1970: 1792878609)
    let times = [8100000, 4500000, 1800000, 1500000, 1200000, 900000, 600000, 300000, 120000]
    return try times.enumerated().map { index, elapsed in
        let name = index == 0 ? "Una tarea larga que conserva su nombre completo al truncarse en el desglose por objetivo" : index == 1 ? "Calendario · Preparar la siguiente entrega" : index == 2 ? "" : "Proyecto \(index + 1)"
        let end = ISO8601DateFormatter().string(from: now.addingTimeInterval(index == 0 ? 0 : -86400))
        let value: [String: Any] = ["id": "objective-visual-\(index)", "kind": index % 2 == 0 ? "deep" : "shallow",
            "objective": name, "elapsedMs": elapsed, "endedAt": end, "startedAt": end,
            "targetMs": elapsed, "mode": "timer", "phase": "finished", "audioPaused": false]
        return try JSONDecoder().decode(SessionRecord.self, from: JSONSerialization.data(withJSONObject: value))
    }
}
