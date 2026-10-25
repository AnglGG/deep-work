import Foundation

extension IFramePlayback {
    // Same public playlist page as the existing adapter; no private API or extraction tool.
    func loadPlaylistTitle(_ source: String) {
        metadataTask?.cancel()
        guard let url = URL(string: source) else { return }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpShouldHandleCookies = false
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        metadataTask = URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            guard let data, data.count < 4_000_000, (response as? HTTPURLResponse)?.statusCode == 200,
                  let html = String(data: data, encoding: .utf8), let title = Self.playlistTitle(html) else { return }
            Task { @MainActor in
                guard let self else { return }
                if self.state.sourceURL == source { self.state.playlistTitle = title; self.onChange?() }
                else if self.pendingURL == source { self.pendingTitle = title }
            }
        }
        metadataTask?.resume()
    }
    nonisolated static func playlistTitle(_ html: String) -> String? {
        let pattern = #""playlistMetadataRenderer"\s*:\s*\{\s*"title"\s*:\s*("(?:[^"\\]|\\.)*")"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html),
              let data = String(html[range]).data(using: .utf8),
              let title = try? JSONDecoder().decode(String.self, from: data), !title.isEmpty else { return nil }
        return String(title.prefix(500))
    }
}
