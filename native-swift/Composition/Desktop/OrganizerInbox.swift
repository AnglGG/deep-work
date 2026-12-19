import Foundation
import TasksDomain

/// Bandeja móvil (decisión del 19/12/2026: Atajo → iCloud Drive): an iPhone Shortcut saves what Ángel dictates as a
/// file in `<planFolder>/bandeja/` — a `.txt` (its first line is the title) or a `.json` `deep-work.capture/1`
/// (`{"schema": "deep-work.capture/1", "id": "<UUID>", "title": "…", "day": "AAAA-MM-DD"}`). After each refresh Deep
/// Work reads the folder off the main thread and creates each capture in the default origin (Todoist or Notion) with
/// the capture's UUID as the write's operation id, so a retry is never a second task; the id is remembered in the
/// organizer state before the file moves to `bandeja/importadas/`. Untrusted input: no symbolic links, ≤ 50 files,
/// ≤ 64 KB each, a title of 1–300 characters; anything else stays where it is and is named in the sync detail.
struct InboxCapture: Equatable, Sendable {
    let id: String, title: String, day: String?, file: URL
}

enum OrganizerInbox {
    static let schema = "deep-work.capture/1", maxFiles = 50, maxBytes = 64 * 1024, maxTitle = 300

    static func folder(_ root: URL) -> URL { root.appendingPathComponent("bandeja", isDirectory: true) }

    /// The captures waiting in the folder, oldest first, and how many files were refused.
    static func pending(root: URL) -> (captures: [InboxCapture], refused: Int) {
        let folder = folder(root), manager = FileManager.default
        guard let names = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey, .fileSizeKey, .isRegularFileKey, .creationDateKey]) else {
            return ([], 0)
        }
        var captures: [(Date, InboxCapture)] = [], refused = 0
        for url in names where ["txt", "json"].contains(url.pathExtension.lowercased()) {
            guard captures.count < maxFiles else { refused += 1; continue }
            let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .fileSizeKey, .isRegularFileKey, .creationDateKey])
            guard values?.isSymbolicLink != true, values?.isRegularFile == true, (values?.fileSize ?? .max) <= maxBytes,
                  let data = try? Data(contentsOf: url), let capture = parse(data, file: url) else { refused += 1; continue }
            captures.append((values?.creationDate ?? .distantPast, capture))
        }
        return (captures.sorted { ($0.0, $0.1.file.lastPathComponent) < ($1.0, $1.1.file.lastPathComponent) }.map(\.1), refused)
    }

    static func parse(_ data: Data, file: URL) -> InboxCapture? {
        if file.pathExtension.lowercased() == "json" {
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], object["schema"] as? String == schema,
                  let raw = object["id"] as? String, let id = UUID(uuidString: raw), let title = clean(object["title"] as? String) else { return nil }
            var day = object["day"] as? String
            if let value = day, !isDay(value) { day = nil }
            return InboxCapture(id: id.uuidString, title: title, day: day, file: file)
        }
        guard let text = String(data: data, encoding: .utf8),
              let title = clean(text.split(whereSeparator: \.isNewline).first.map(String.init)) else { return nil }
        // A text file has no id: one is derived from its name and content, the same on every read.
        let digest = fnv128(Array((file.lastPathComponent + "\n" + text).utf8))
        let id = UUID(uuid: (digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6] & 0x0F | 0x50, digest[7],
                             digest[8] & 0x3F | 0x80, digest[9], digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]))
        return InboxCapture(id: id.uuidString, title: title, day: nil, file: file)
    }

    /// Two FNV-1a 64-bit passes with different offsets: a stable 16-byte digest (not for security, only identity).
    static func fnv128(_ bytes: [UInt8]) -> [UInt8] {
        func fnv(_ seed: UInt64) -> UInt64 { bytes.reduce(seed) { ($0 ^ UInt64($1)) &* 0x100000001B3 } }
        let parts = [fnv(0xCBF29CE484222325), fnv(0x84222325CBF29CE4 ^ UInt64(bytes.count))]
        return parts.flatMap { value in (0..<8).map { UInt8(truncatingIfNeeded: value >> (56 - 8 * $0)) } }
    }

    static func clean(_ text: String?) -> String? {
        guard let text else { return nil }
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        return title.isEmpty || title.count > maxTitle ? nil : title
    }
    static func isDay(_ text: String) -> Bool { text.count == 10 && text.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil }

    /// Moves an imported capture out of the way (kept, never deleted: `bandeja/importadas/`).
    static func archive(_ capture: InboxCapture, root: URL) {
        let done = folder(root).appendingPathComponent("importadas", isDirectory: true)
        try? FileManager.default.createDirectory(at: done, withIntermediateDirectories: true)
        var target = done.appendingPathComponent(capture.file.lastPathComponent)
        if FileManager.default.fileExists(atPath: target.path) {
            target = done.appendingPathComponent(capture.id + "-" + capture.file.lastPathComponent)
        }
        try? FileManager.default.moveItem(at: capture.file, to: target)
    }
}

extension DesktopOrganizer {
    /// Imports the mobile captures (after `readToday`); one at a time, each with its own operation id.
    func importInbox() async {
        guard let root = services.planFolder else { inboxNote = nil; return }
        let (captures, refused) = await Task.detached { OrganizerInbox.pending(root: root) }.value
        let waiting = captures.filter { !state.importedCaptures.contains($0.id) }
        // Already imported (the move failed last time): only the file is moved now.
        for capture in captures where state.importedCaptures.contains(capture.id) {
            await Task.detached { OrganizerInbox.archive(capture, root: root) }.value
        }
        guard let destination = services.createIn else {
            inboxNote = waiting.isEmpty ? nil : "Bandeja móvil: \(waiting.count) sin importar · conecta Todoist o Notion"
            return
        }
        var failed = 0
        for capture in waiting {
            var create = TaskWrite(.create(title: capture.title, due: capture.day.map { TaskDue(date: $0) }, origin: destination.origin, parent: nil))
            create.operationID = capture.id
            let (result, _) = await confirm(TaskWriteUnit(title: capture.title, writes: [create]), source: OrganizerText.source(origin: destination.origin))
            guard result == .applied else { failed += 1; continue }
            state.importedCaptures.append(capture.id)
            if state.importedCaptures.count > 500 { state.importedCaptures.removeFirst(state.importedCaptures.count - 500) }
            saveState()
            await Task.detached { OrganizerInbox.archive(capture, root: root) }.value
        }
        let imported = waiting.count - failed
        if imported > 0 { shell?.notify(imported == 1 ? "1 tarea del móvil en la bandeja." : "\(imported) tareas del móvil en la bandeja.") }
        let parts = [failed > 0 ? "\(failed) sin importar (se reintentará)" : nil, refused > 0 ? "\(refused) archivo(s) no válidos" : nil].compactMap { $0 }
        inboxNote = parts.isEmpty ? nil : "Bandeja móvil: " + parts.joined(separator: " · ")
        render()
    }
}
