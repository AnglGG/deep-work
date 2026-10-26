import Foundation

extension SoundController {
    @discardableResult public func add(_ text: String) throws -> String {
        var added = 0, duplicates = 0, invalid = 0
        try update { next in
            for text in text.split(whereSeparator: { $0.isWhitespace }) {
                guard var source = YouTubeSource.parse(String(text)) else { invalid += 1; continue }
                guard !next.library.contains(where: { $0.id == source.id }) else { duplicates += 1; continue }
                source.date = ISO8601DateFormatter().string(from: Date())
                next.library.append(source); added += 1
            }
        }
        message = [added > 0 ? "\(added) añadida\(added == 1 ? "" : "s")" : "",
                   duplicates > 0 ? "\(duplicates) ya guardada\(duplicates == 1 ? "" : "s")" : "",
                   invalid > 0 ? "\(invalid) no reconocida\(invalid == 1 ? "" : "s")" : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        if message.isEmpty { message = "Pega un enlace de YouTube." }
        onChange?()
        return message
    }
    public func rename(_ id: String, title: String) throws {
        let title = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
        guard !title.isEmpty else { throw SoundFailure.invalidTitle }
        try update { next in
            guard let index = next.library.firstIndex(where: { $0.id == id }) else { throw SoundFailure.missingItem }
            next.library[index].title = title; next.library[index].renamed = true
        }
    }
    public func remove(_ id: String) throws {
        guard let index = preferences.library.firstIndex(where: { $0.id == id }) else { throw SoundFailure.missingItem }
        let item = preferences.library[index]
        try update { $0.library.remove(at: index) }
        undoItem = (item, index); undoExpires = now() + 8; message = "Elemento eliminado."
        onChange?()
    }
    public func undoRemove() throws {
        guard let (item, index) = undoItem, now() < undoExpires else { undoItem = nil; onChange?(); return }
        try update { next in
            if !next.library.contains(where: { $0.id == item.id }) {
                next.library.insert(item, at: min(index, next.library.count))
            }
        }
        undoItem = nil; message = ""; onChange?()
    }
    public func selectSource(_ id: String) throws {
        guard let item = preferences.library.first(where: { $0.id == id }) else { throw SoundFailure.missingItem }
        connecting = engine.snapshot.playing || connecting
        resumePosition = nil
        pendingSource = item.url
        do { try engine.send(.connect(item.url)) }
        catch { pendingSource = nil; throw error }
        receivePlayback()
        onChange?()
    }
    public func setShuffle(_ enabled: Bool) throws {
        try update { next in
            if enabled && !next.shuffle {
                next.queue.bag = permute(next.queue.ids.filter { $0 != next.queue.currentID })
                next.queue.cursor = 0
            }
            next.shuffle = enabled
        }
    }
}
