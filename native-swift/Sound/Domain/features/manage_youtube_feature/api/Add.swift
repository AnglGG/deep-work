import Foundation

extension SoundController {
    @discardableResult public func add(_ text: String) throws -> String {
        var counts = (added: 0, duplicates: 0, invalid: 0)
        try update { next in counts = appendSources(text, to: &next) }
        message = importMessage(counts)
        onChange?()
        return message
    }

    private func appendSources(_ text: String, to preferences: inout SoundPreferences)
        -> (added: Int, duplicates: Int, invalid: Int) {
        var counts = (added: 0, duplicates: 0, invalid: 0)
        for token in text.split(whereSeparator: { $0.isWhitespace }) {
            guard var source = YouTubeSource.parse(String(token)) else {
                counts.invalid += 1
                continue
            }
            guard !preferences.library.contains(where: { $0.id == source.id }) else {
                counts.duplicates += 1
                continue
            }
            source.date = ISO8601DateFormatter().string(from: Date())
            preferences.library.append(source)
            counts.added += 1
        }
        return counts
    }

    private func importMessage(_ counts: (added: Int, duplicates: Int, invalid: Int)) -> String {
        let parts = [
            counts.added > 0 ? "\(counts.added) añadida\(counts.added == 1 ? "" : "s")" : "",
            counts.duplicates > 0 ? "\(counts.duplicates) ya guardada\(counts.duplicates == 1 ? "" : "s")" : "",
            counts.invalid > 0 ? "\(counts.invalid) no reconocida\(counts.invalid == 1 ? "" : "s")" : ""
        ]
        let result = parts.filter { !$0.isEmpty }.joined(separator: " · ")
        return result.isEmpty ? "Pega un enlace de YouTube." : result
    }
}
