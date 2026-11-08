import Foundation

/// Local cache, incremental cursors and the write ledger, in one JSON file written atomically.
public final class TaskStore {
    public let fileURL: URL
    public internal(set) var items: [TaskItem] = []
    public internal(set) var cursors: [String: String] = [:]
    public internal(set) var units: [TaskWriteUnit] = []
    /// Last version Deep Work left on each task (by local id), after its own write or undo.
    public internal(set) var ownVersions: [String: String] = [:]

    private struct Stored: Codable {
        var items: [TaskItem]
        var cursors: [String: String]
        var units: [TaskWriteUnit]
        var ownVersions: [String: String]
    }

    public init(directory: URL) {
        fileURL = directory.appendingPathComponent("tasks.json")
    }

    /// A missing file is an empty cache; a damaged one throws so it is never silently replaced.
    public func load() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        let stored = try JSONDecoder().decode(Stored.self, from: Data(contentsOf: fileURL))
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
    @discardableResult
    func merge(_ incoming: TaskItem, id newID: String? = nil) -> TaskItem {
        var item = incoming
        if let index = items.firstIndex(where: { $0.origin == incoming.origin && $0.originID == incoming.originID }) {
            let existing = items[index]
            item.id = existing.id
            item.postponedCount = existing.postponedCount + (TaskDates.isLater(incoming.due, than: existing.due) ? 1 : 0)
            if item.project.isEmpty { item.project = existing.project }
            if item.url.isEmpty { item.url = existing.url }
            items[index] = item
        } else {
            item.id = newID ?? (incoming.id.isEmpty ? UUID().uuidString : incoming.id)
            items.append(item)
        }
        return item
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
