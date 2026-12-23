import Foundation

/// The link a task carries: the page, the file or the message Ángel had in front when he wrote it down. It is kept in the
/// task's own notes, one plain line, where Todoist, Reminders and Notion already have room. The iPhone uses the same rules.
public enum TaskLink {
    static let schemes: Set<String> = ["http", "https", "file", "message"]
    /// Query and fragment values that open a session by themselves.
    static let secrets: Set<String> = ["password", "passwd", "pwd", "pass", "token", "auth", "access_token", "id_token", "refresh_token", "auth_token",
                                       "sid", "sessionid", "session_id", "api_key", "apikey", "secret", "client_secret"]
    private static let written = try? NSRegularExpression(pattern: "\\b(?:https?|file|message):/*[^\\s<>\"«»]+", options: .caseInsensitive)
    /// Longer than this is not a link anyone goes back to.
    static let longest = 2000

    /// What may be saved of a link, or nil: only pages, files and mail messages, and never a user, a password or a session in it.
    public static func clean(_ text: String) -> String? {
        guard var parts = parsed(text) else { return nil }
        parts.user = nil; parts.password = nil
        func isSecret(_ name: String) -> Bool { secrets.contains(name.lowercased()) }
        if let items = parts.percentEncodedQueryItems, items.contains(where: { isSecret($0.name) }) {
            let kept = items.filter { !isSecret($0.name) }
            parts.percentEncodedQueryItems = kept.isEmpty ? nil : kept
        }
        if let fragment = parts.percentEncodedFragment, fragment.split(separator: "&").contains(where: { isSecret(String($0.prefix { $0 != "=" }.split(separator: "?").last ?? "")) }) {
            parts.percentEncodedFragment = nil
        }
        return parts.string
    }

    /// The first link of a task's notes that can be opened, as it is written there.
    public static func first(in notes: String?) -> String? { all(in: notes).first }
    private static func all(in notes: String?) -> [String] {
        guard let notes, notes.contains(":"), let pattern = written else { return [] }
        var found: [String] = []
        for match in pattern.matches(in: notes, range: NSRange(notes.startIndex..., in: notes)) {
            guard let range = Range(match.range, in: notes) else { continue }
            var text = String(notes[range])
            // «(https://…).» and «[título](https://…)»: what closes the sentence is not the link's.
            while let last = text.last, ".,;:!?'*]".contains(last) || (last == ")" && text.filter { $0 == ")" }.count > text.filter { $0 == "(" }.count) { text.removeLast() }
            if parsed(text) != nil { found.append(text) }
        }
        return found
    }

    /// Notes with a link added below whatever they had.
    public static func adding(_ link: String?, to notes: String?) -> String? {
        guard let link else { return notes }
        guard let notes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return link }
        return all(in: notes).contains(link) ? notes : notes + "\n\n" + link
    }

    /// «github.com», «Contrato.pdf», «Correo»: what it opens, in a word.
    public static func name(_ link: String) -> String {
        guard let parts = parsed(link) else { return "Enlace" }
        switch parts.scheme?.lowercased() {
        case "file": return (parts.path as NSString).lastPathComponent
        case "message": return "Correo"
        default: return (parts.host ?? "").replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression)
        }
    }

    private static func parsed(_ text: String) -> URLComponents? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= longest, let parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(), schemes.contains(scheme) else { return nil }
        switch scheme {
        case "file": return ["", "localhost"].contains(parts.host ?? "") && parts.path.count > 1 ? parts : nil
        case "message": return text.count > "message:".count + 4 ? parts : nil
        default: return parts.host?.isEmpty == false ? parts : nil
        }
    }
}

extension TaskItem {
    /// The link to open from the list: the one kept apart (Notion's page body is not read with every sync) or the first of its notes.
    public var link: String? { keptLink ?? TaskLink.first(in: notes) }
}
