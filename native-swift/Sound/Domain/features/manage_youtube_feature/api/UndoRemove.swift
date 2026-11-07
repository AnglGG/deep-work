import Foundation

extension SoundController {
    public func undoRemove() throws {
        guard let (item, index) = undoItem, now() < undoExpires else {
            undoItem = nil
            onChange?()
            return
        }
        try update { next in
            if !next.library.contains(where: { $0.id == item.id }) {
                next.library.insert(item, at: min(index, next.library.count))
            }
        }
        undoItem = nil
        message = ""
        onChange?()
    }
}
