import Foundation

struct YouTubeList {
    static func id(_ value: String) -> String? {
        guard let url = URLComponents(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
            url.scheme?.lowercased() == "https", url.user == nil, url.password == nil, (url.port == nil || url.port == 443),
            let host = url.host?.lowercased(), ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be"].contains(host)
        else { return nil }
        let shorts = host != "youtu.be" && url.path.range(of: "^/shorts/[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil
        guard host == "youtu.be" ? url.path.range(of: "^/[A-Za-z0-9_-]+$", options: .regularExpression) != nil : ["/playlist", "/watch"].contains(url.path) || shorts
        else { return nil }
        let videos = url.queryItems?.filter { $0.name == "v" } ?? []
        if !(url.queryItems?.contains { $0.name == "list" } ?? false) {
            guard host == "youtu.be" || url.path == "/watch" || shorts else { return nil }
            let video = host == "youtu.be" ? String(url.path.dropFirst()) : shorts ? String(url.path.dropFirst(8)) : videos.count == 1 ? videos.first?.value : nil
            guard let video, video.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil else { return nil }
            return "video:" + video
        }
        guard !shorts else { return nil }
        let ids = url.queryItems?.filter { $0.name == "list" } ?? []
        guard ids.count == 1, let id = ids.first?.value,
            id.range(of: "^[A-Za-z0-9_-]{10,100}$", options: .regularExpression) != nil else { return nil }
        return id
    }
    // A video key travels through the existing selection/restore contract as a one-item queue.
    static func url(_ id: String) -> String {
        id.hasPrefix("video:") ? "https://www.youtube.com/watch?v=\(id.dropFirst(6))" : "https://www.youtube.com/playlist?list=\(id)"
    }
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
