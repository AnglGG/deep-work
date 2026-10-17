import Foundation

struct YouTubeList {
    static func id(_ value: String) -> String? {
        guard let url = URLComponents(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
            url.scheme?.lowercased() == "https", url.user == nil, url.password == nil, (url.port == nil || url.port == 443),
            let host = url.host?.lowercased(), ["youtube.com", "www.youtube.com", "m.youtube.com", "youtu.be"].contains(host),
            host == "youtu.be" ? url.path.range(of: "^/[A-Za-z0-9_-]+$", options: .regularExpression) != nil : ["/playlist", "/watch"].contains(url.path)
        else { return nil }
        let ids = url.queryItems?.filter { $0.name == "list" } ?? []
        guard ids.count == 1, let id = ids.first?.value,
            id.range(of: "^[A-Za-z0-9_-]{10,100}$", options: .regularExpression) != nil else { return nil }
        return id
    }
    static func url(_ id: String) -> String { "https://www.youtube.com/playlist?list=\(id)" }
    static func title(in html: String) -> String? {
        let pattern = #""playlistMetadataRenderer"\s*:\s*\{\s*"title"\s*:\s*("(?:[^"\\]|\\.)*")"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
            let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
            let range = Range(match.range(at: 1), in: html),
            let data = String(html[range]).data(using: .utf8),
            let title = try? JSONDecoder().decode(String.self, from: data), !title.isEmpty else { return nil }
        return String(title.prefix(500))
    }
}
