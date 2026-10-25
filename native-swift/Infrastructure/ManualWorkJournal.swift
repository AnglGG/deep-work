import Foundation

extension CompatibleSessionStore: SessionManualWorkStorage {
    public func commitManual(_ archive: SessionsArchive, mutation: SessionHistoryMutation,
                             expectedArchive: SessionsArchive) throws {
        try document.transaction { next in
            let raw = next["sessions"] as? [[String: Any]] ?? []
            let active = try (next["active"] as? [String: Any]).map(SessionJSON.decode)
            guard raw.count == expectedArchive.records.count,
                  try Self.matches(active, expectedArchive.active) else { throw HistoryPersistenceFailure.staleRecord }
            let originals = Dictionary(raw.compactMap { value -> (String, [String: Any])? in
                (value["id"] as? String).map { ($0,value) }
            }, uniquingKeysWith: { a,_ in a })
            for record in expectedArchive.records {
                guard let original = originals[record.id], try Self.matches(SessionJSON.decode(original), record)
                else { throw HistoryPersistenceFailure.staleRecord }
            }
            let settings = next["settings"] as? [String: Any] ?? [:]
            let minutes = settings["minutes"] as? Int ?? 45
            let mode = settings["mode"] as? String == "stopwatch" ? "stopwatch":"timer"
            let kind = settings["kind"] as? String == "shallow" ? "shallow":"deep"
            guard expectedArchive.configuration == SessionConfiguration(minutes:(1...1440).contains(minutes) ? minutes:45,mode:mode,kind:kind)
            else { throw HistoryPersistenceFailure.staleRecord }
            try Self.applyHistory(archive, mutation: mutation, expectedBefore: nil, into: &next)
        }
    }
}
