import Foundation

extension SoundController {
    public func rename(_ sourceID: String, title: String) throws {
        let title = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
        guard !title.isEmpty else { throw SoundFailure.invalidTitle }
        try update { next in
            guard let index = next.library.firstIndex(where: { $0.id == sourceID }) else { throw SoundFailure.missingItem }
            next.library[index].title = title
            next.library[index].renamed = true
        }
    }
}
