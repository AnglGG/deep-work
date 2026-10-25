import Foundation

final class CalendarDeletionStore: CalendarDeletionStorage {
    let document: CompatibleDocument
    init(_ document: CompatibleDocument) { self.document = document }
    func loadDeletions() throws -> [StoredValue] {
        try document.read { envelope in
            let data = try JSONSerialization.data(withJSONObject: envelope["calendarDeletions"] ?? [])
            return try JSONDecoder().decode([StoredValue].self, from: data)
        }
    }
    func saveDeletions(_ values: [StoredValue]) throws {
        let data = try JSONEncoder().encode(values)
        let queue = try JSONSerialization.jsonObject(with: data)
        try document.transaction { $0["calendarDeletions"] = queue }
    }
}
