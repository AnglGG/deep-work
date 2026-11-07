import Foundation

extension SoundController {
    public func remove(_ sourceID: String) throws {
        guard let index = preferences.library.firstIndex(where: { $0.id == sourceID }) else { throw SoundFailure.missingItem }
        let item = preferences.library[index]
        try update { $0.library.remove(at: index) }
        undoItem = (item, index)
        undoExpires = now() + 8
        message = "Elemento eliminado."
        onChange?()
    }
}
