import Foundation

extension SoundController {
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
