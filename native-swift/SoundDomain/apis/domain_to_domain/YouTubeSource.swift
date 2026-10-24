import Foundation

public struct YouTubeSource: Codable, Equatable, Sendable {
    public let id: String
    public let type: String
    public let url: String
    public internal(set) var title: String
    public internal(set) var date: String
    public internal(set) var renamed: Bool
    public static func parse(_ text: String) -> YouTubeSource? {
        guard var url = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https", url.user == nil, url.password == nil, url.port == nil else { return nil }
        if url.host == "music.youtube.com" { url.host = "www.youtube.com" }
        guard ["youtube.com", "www.youtube.com", "m.youtube.com", "youtu.be"].contains(url.host ?? "") else { return nil }
        let short = url.host == "youtu.be"
        let lists = url.queryItems?.filter { $0.name == "list" } ?? []
        if lists.count == 1, let id = lists.first?.value, valid(id, min: 10, max: 100),
           short ? url.path.range(of: "^/[A-Za-z0-9_-]+$", options: .regularExpression) != nil :
            ["/playlist", "/watch"].contains(url.path) {
            return source(id, type: "list", url: "https://www.youtube.com/playlist?list=" + id)
        }
        guard lists.isEmpty else { return nil }
        let videos = url.queryItems?.filter { $0.name == "v" } ?? []
        let id = short ? String(url.path.dropFirst()) : url.path == "/watch" && videos.count == 1 ?
            videos.first?.value ?? "" : url.path.hasPrefix("/shorts/") ? String(url.path.dropFirst(8)) : ""
        guard valid(id, min: 11, max: 11) else { return nil }
        return source(id, type: "video", url: "https://www.youtube.com/watch?v=" + id)
    }
    static func valid(_ id: String, min: Int, max: Int) -> Bool {
        (min...max).contains(id.count) && id.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil
    }
    static func source(_ id: String, type: String, url: String) -> YouTubeSource {
        YouTubeSource(id: type + ":" + id, type: type, url: url,
                      title: (type == "list" ? "Lista" : "Vídeo") + " · " + id,
                      date: "1970-01-01T00:00:00.000Z", renamed: false)
    }
}
