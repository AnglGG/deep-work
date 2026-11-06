import Foundation

extension SoundController {
    func confirmSource(_ status: SoundPlayback) throws {
        guard let source = pendingSource, status.sourceURL == source else { return }
        try update { next in
            guard next.youtubeURL != source else { return }
            next.youtubeURL = source
            next.queue = PlaybackQueue()
            next.queue.needsNext = true
            next.queue.playlistID = YouTubeSource.parse(source)?.id.replacingOccurrences(of: "list:", with: "") ?? ""
            next.time = 0
            next.index = 0
        }
        pendingSource = nil
        unavailableIDs = []
    }
}
