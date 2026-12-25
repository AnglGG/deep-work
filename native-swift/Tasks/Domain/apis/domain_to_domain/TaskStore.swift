import Foundation

/// Local cache, incremental cursors and the write ledger, in one JSON file written atomically.
public final class TaskStore {
    public let fileURL: URL
    public internal(set) var items: [TaskItem] = []
    public internal(set) var cursors: [String: String] = [:]
    public internal(set) var units: [TaskWriteUnit] = []
    /// Last version Deep Work left on each task (by local id), after its own write or undo.
    public internal(set) var ownVersions: [String: String] = [:]

    /// How many times it has been looked at (`TaskSyncEngine.photo`).
    var photos = 0

    private struct Stored: Codable {
        var items: [TaskItem]
        var cursors: [String: String]
        var units: [TaskWriteUnit]
        var ownVersions: [String: String]
    }

    public init(directory: URL) {
        fileURL = directory.appendingPathComponent("tasks.json")
    }

    /// A missing file is an empty cache; a damaged one throws and a copy stays beside it: the next change writes over it, with what had not been sent.
    public func load() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        let stored: Stored
        do { stored = try JSONDecoder().decode(Stored.self, from: Data(contentsOf: fileURL)) } catch {
            try? FileManager.default.copyItem(at: fileURL, to: fileURL.deletingLastPathComponent().appendingPathComponent("tasks-ilegible-\(Int(Date().timeIntervalSince1970)).json"))
            throw error
        }
        items = stored.items; cursors = stored.cursors; units = stored.units; ownVersions = stored.ownVersions
    }

    public func save() throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(Stored(items: items, cursors: cursors, units: units, ownVersions: ownVersions)).write(to: fileURL, options: .atomic)
    }

    public func item(id: String) -> TaskItem? { items.first { $0.id == id } }

    /// Keeps the local id, counts a later due as a postponement and keeps known names a partial read lacks.
    /// `newID` (a create's own local id) wins over the id a pull gave the same task first.
    @discardableResult
    func merge(_ incoming: TaskItem, id newID: String? = nil) -> TaskItem {
        var item = incoming
        if let index = items.firstIndex(where: { $0.origin == incoming.origin && $0.originID == incoming.originID }) {
            let existing = items[index]
            item.id = existing.id
            if let newID, newID != existing.id, !items.contains(where: { $0.id == newID }) {
                item.id = newID; rekey(existing.id, to: newID)
            }
            item.postponedCount = existing.postponedCount + (TaskDates.isLater(incoming.due, than: existing.due) ? 1 : 0)
            if item.project.isEmpty { item.project = existing.project }
            if item.url.isEmpty { item.url = existing.url }
            if item.keptLink == nil { item.keptLink = existing.keptLink }
            items[index] = item
        } else {
            // Made here and first read back now (its answer was lost): the id and the link it was made with.
            let made = units.lazy.flatMap(\.writes).last { write in
                guard case let .create(_, _, origin, _, _, _, _) = write.change else { return false }
                return origin == incoming.origin && write.originID == incoming.originID
            }
            item.id = newID ?? made?.taskID ?? (incoming.id.isEmpty ? UUID().uuidString : incoming.id)
            if item.link == nil { item.keptLink = made?.link }
            items.append(item)
        }
        return item
    }

    /// Moves every reference to a local id (writes, create parents, own versions, parents) to another one.
    func rekey(_ old: String, to new: String) {
        for unit in units.indices {
            for index in units[unit].writes.indices {
                if units[unit].writes[index].taskID == old { units[unit].writes[index].taskID = new }
                if case let .create(title, due, origin, parent?, place, link, repeats) = units[unit].writes[index].change, parent == old {
                    units[unit].writes[index].change = .create(title: title, due: due, origin: origin, parent: new, place: place, link: link, repeats: repeats)
                }
            }
        }
        if let version = ownVersions.removeValue(forKey: old), ownVersions[new] == nil { ownVersions[new] = version }
        for index in items.indices where items[index].parentID == old { items[index].parentID = new }
    }

    func remove(originIDs: Set<String>, where handles: (TaskOrigin) -> Bool) {
        items.removeAll { handles($0.origin) && originIDs.contains($0.originID) }
    }

    func resolveParents() {
        var ids: [String: String] = [:]
        for item in items { ids[item.origin.key + "#" + item.originID] = item.id }
        for index in items.indices {
            items[index].parentID = items[index].parentOriginID.flatMap { ids[items[index].origin.key + "#" + $0] }
        }
    }
}
