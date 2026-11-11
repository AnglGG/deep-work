import Foundation
import TasksAdapter

/// `~/.config/deep-work/organizer.json`: Notion workspaces and their databases (each may carry its display `name`),
/// where Todoist creates tasks, and the projects (`ProjectSettings`). Mappings decode with `NotionDatabaseMapping`'s
/// own defaults (status kind `status`, «Deep Work id»). Every key is optional, so older files keep working.
struct OrganizerConfiguration: Decodable, Equatable {
    struct Workspace: Decodable, Equatable {
        var workspace: String
        var databases: [NotionDatabaseMapping]
        /// databaseID → its name («Budgy tasks»), when the file names it.
        var names: [String: String] = [:]
        enum CodingKeys: String, CodingKey { case workspace, databases }
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            workspace = try values.decode(String.self, forKey: .workspace)
            let mappings = try values.decode([Mapping].self, forKey: .databases)
            databases = mappings.map(\.value)
            names = Dictionary(mappings.compactMap { mapping in mapping.name.map { (mapping.databaseID, $0) } }, uniquingKeysWith: { a, _ in a })
        }
    }
    struct Todoist: Decodable, Equatable {
        var createProjectID: String?
        var createSectionID: String?
    }
    /// One database as written in the file; absent optional keys take the mapping's init defaults.
    struct Mapping: Decodable {
        var databaseID: String, titleProperty: String, dateProperty: String?, statusProperty: String
        var statusKind: NotionStatusKind?, doneValue: String, openValue: String, somedayValue: String?, waitingValue: String?
        var estimateProperty: String?, projectProperty: String?, deepWorkIDProperty: String?
        var assigneeProperty: String?, assignee: String?, priorityProperty: String?
        var name: String?
        var value: NotionDatabaseMapping {
            NotionDatabaseMapping(databaseID: databaseID, titleProperty: titleProperty, dateProperty: dateProperty,
                statusProperty: statusProperty, statusKind: statusKind ?? .status, doneValue: doneValue, openValue: openValue,
                somedayValue: somedayValue, waitingValue: waitingValue, estimateProperty: estimateProperty,
                projectProperty: projectProperty, deepWorkIDProperty: deepWorkIDProperty ?? "Deep Work id",
                assigneeProperty: assigneeProperty, assignee: assignee, priorityProperty: priorityProperty)
        }
    }
    /// What the free chat reads besides Deep Work's own data: Ángel's planning notes and his meetings' summaries.
    struct Assistant: Decodable, Equatable {
        struct Note: Decodable, Equatable { var scope: String, path: String }
        struct Meetings: Decodable, Equatable { var workspace: String, databaseID: String, dateProperty: String? }
        var notes: [Note] = []
        var meetings: Meetings?
    }
    var notion: [Workspace] = []
    var assistant = Assistant()
    var todoist = Todoist()
    var projects = ProjectSettings()

    init(notion: [Workspace] = [], todoist: Todoist = Todoist(), projects: ProjectSettings = ProjectSettings()) {
        self.notion = notion; self.todoist = todoist; self.projects = projects
    }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        notion = try values.decodeIfPresent([Workspace].self, forKey: .notion) ?? []
        todoist = try values.decodeIfPresent(Todoist.self, forKey: .todoist) ?? Todoist()
        projects = try values.decodeIfPresent(ProjectSettings.self, forKey: .projects) ?? ProjectSettings()
        assistant = try values.decodeIfPresent(Assistant.self, forKey: .assistant) ?? Assistant()
    }
    enum CodingKeys: String, CodingKey { case notion, todoist, projects, assistant }

    /// The projects with the Notion database names they match against.
    var catalog: ProjectCatalog {
        ProjectCatalog(settings: projects, notionNames: Dictionary(notion.flatMap { workspace in
            workspace.names.map { (workspace.workspace + "/" + $0.key, $0.value) } }, uniquingKeysWith: { a, _ in a }))
    }

    static let path = ".config/deep-work/organizer.json"

    enum Loaded: Equatable {
        case missing
        case invalid(String)
        case loaded(OrganizerConfiguration)
    }

    /// Reads the file if it exists. A missing file means Notion is off («sin configurar»), not an error.
    static func load(_ url: URL) -> Loaded {
        guard FileManager.default.fileExists(atPath: url.path) else { return .missing }
        do { return .loaded(try JSONDecoder().decode(OrganizerConfiguration.self, from: Data(contentsOf: url))) }
        catch let error as DecodingError { return .invalid(Self.describe(error)) }
        catch { return .invalid("no se pudo leer") }
    }

    static func describe(_ error: DecodingError) -> String {
        switch error {
        case let .keyNotFound(key, _): return "falta «\(key.stringValue)»"
        case let .typeMismatch(_, context), let .valueNotFound(_, context):
            return "valor no válido en «\(context.codingPath.map(\.stringValue).joined(separator: "."))»"
        case .dataCorrupted: return "no es JSON válido"
        @unknown default: return "no válido"
        }
    }
}
