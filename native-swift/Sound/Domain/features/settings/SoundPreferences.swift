import Foundation

struct SoundPreferences: Equatable {
    var sound = SoundKind.white
    var trackID = ""
    var volume = 20.0
    var pauseSound = true
    var youtubeURL = "https://www.youtube.com/playlist?list=PLvTv1sBOFIoBibm2iAEN9dAg8erjl6FHe"
    var library: [YouTubeSource] = []
    var shuffle = true
    var index = 0
    var time = 0.0
    var queue = PlaybackQueue()
    init(_ values: [String: SoundValue]) {
        if case .string(let value) = values["sound"] { sound = SoundKind(rawValue: value) ?? .white }
        if case .string(let value) = values["trackID"] { trackID = value }
        if let value: Double = Self.decode(values["volume"]) { volume = min(100, max(0, value.isFinite ? value : 20)) }
        if case .bool(let value) = values["pauseSound"] { pauseSound = value }
        if case .string(let value) = values["youtubeURL"], let source = YouTubeSource.parse(value) { youtubeURL = source.url }
        if youtubeURL == "https://www.youtube.com/playlist?list=PLXEg1KA5o1XlTxYy2_rX72MiQcsJzqdHi" {
            youtubeURL = "https://www.youtube.com/playlist?list=PLvTv1sBOFIoBibm2iAEN9dAg8erjl6FHe"
        }
        if case .bool(let value) = values["youtubeShuffleEnabled"] { shuffle = value }
        index = max(0, Self.decode(values["youtubeIndex"]) ?? 0)
        time = max(0, Self.decode(values["youtubeTime"]) ?? 0)
        if let saved: [SoundValue] = Self.decode(values["youtubeLibrary"]) {
            for value in saved {
                guard case .object(let item) = value, case .string(let url) = item["url"],
                      var source = YouTubeSource.parse(url), !library.contains(where: { $0.id == source.id }) else { continue }
                if case .string(let title) = item["title"], !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    source.title = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
                }
                if case .string(let date) = item["date"], Self.validDate(date) { source.date = date }
                if case .bool(let renamed) = item["renamed"] { source.renamed = renamed }
                library.append(source)
            }
        } else if let source = YouTubeSource.parse(youtubeURL) { library = [source] }
        queue = Self.decode(values["youtubeShuffle"]) ?? PlaybackQueue()
        let selected = YouTubeSource.parse(youtubeURL)?.id.replacingOccurrences(of: "list:", with: "") ?? ""
        if !queue.playlistID.isEmpty && queue.playlistID != selected { queue = PlaybackQueue(); index = 0; time = 0 }
        queue.playlistID = selected
        if Set(queue.bag).count != queue.bag.count { queue.bag = []; queue.cursor = 0 }
    }
    static func validDate(_ date: String) -> Bool {
        let formatter = ISO8601DateFormatter()
        if formatter.date(from: date) != nil { return true }
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: date) != nil
    }
    static func decode<T: Decodable>(_ value: SoundValue?) -> T? {
        guard let value, let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
    static func value<T: Encodable>(_ value: T) throws -> SoundValue {
        try JSONDecoder().decode(SoundValue.self, from: JSONEncoder().encode(value))
    }
    func patch() throws -> SoundPatch {
        SoundPatch(["sound": .string(sound.rawValue), "trackID": .string(trackID), "volume": .number(volume),
                    "pauseSound": .bool(pauseSound), "youtubeURL": .string(youtubeURL),
                    "youtubeLibrary": try Self.value(library), "youtubeShuffleEnabled": .bool(shuffle),
                    "youtubeIndex": .integer(Int64(index)), "youtubeTime": .number(time),
                    "youtubeShuffle": try Self.value(queue)])
    }
}
