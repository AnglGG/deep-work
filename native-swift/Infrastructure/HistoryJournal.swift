import Foundation

extension CompatibleSessionStore: SessionHistoryStorage, SessionRecordExporting {
    public func exportSessionRecords(_ records: [SessionRecord]) throws -> Data {
        try JSONSerialization.data(withJSONObject: records.map { try SessionJSON.encode($0, previous: [:]) },
                                   options: [.sortedKeys])
    }
    static func matches(_ left: SessionRecord?, _ right: SessionRecord?) throws -> Bool {
        guard let left, let right else { return left == nil && right == nil }
        return try NSDictionary(dictionary: SessionJSON.encode(left, previous: [:]))
            .isEqual(to: SessionJSON.encode(right, previous: [:]))
    }
    public func commitHistory(_ archive: SessionsArchive, mutation: SessionHistoryMutation) throws {
        try document.transaction { next in
            var pending = try HistoryJournal.read(next)
            if let existing = pending.first(where: { $0.id == mutation.id }) {
                guard existing == mutation else { throw HistoryPersistenceFailure.conflictingMutationID }
                return
            }
            guard !mutation.id.isEmpty, let recordID = mutation.before?.id ?? mutation.after?.id,
                  mutation.before?.id == nil || mutation.after?.id == nil || mutation.before?.id == mutation.after?.id
            else { throw HistoryPersistenceFailure.invalidMutation }
            let raw = next["sessions"] as? [[String: Any]] ?? []
            let current = try raw.first { $0["id"] as? String == recordID }.map(SessionJSON.decode)
            guard try Self.matches(current, mutation.before) else { throw HistoryPersistenceFailure.staleRecord }
            guard archive.records.first(where: { $0.id == recordID }) == mutation.after,
                  mutation.before != mutation.after else { throw HistoryPersistenceFailure.invalidMutation }
            try Self.write(archive, into: &next)
            pending.append(mutation)
            try HistoryJournal.write(pending, into: &next)
        }
    }
}

enum HistoryJournal {
    static let key = "sessionHistoryJournal"
    static func read(_ envelope: [String: Any]) throws -> [SessionHistoryMutation] {
        guard let raw = envelope[key] else { return [] }
        return try JSONDecoder().decode([SessionHistoryMutation].self,
                                       from: JSONSerialization.data(withJSONObject: raw))
    }
    static func write(_ pending: [SessionHistoryMutation], into envelope: inout [String: Any]) throws {
        if pending.isEmpty { envelope.removeValue(forKey: key) }
        else { envelope[key] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(pending)) }
    }
}
