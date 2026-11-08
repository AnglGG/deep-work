import Foundation
import TasksAdapter

/// `~/.config/deep-work/organizer.json`: Notion workspaces and their databases, and where Todoist creates tasks.
/// Mappings decode with `NotionDatabaseMapping`'s own defaults (status kind `status`, «Deep Work id»).
struct OrganizerConfiguration: Decodable, Equatable {
    struct Workspace: Decodable, Equatable {
        var workspace: String
        var databases: [NotionDatabaseMapping]
        enum CodingKeys: String, CodingKey { case workspace, databases }
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            workspace = try values.decode(String.self, forKey: .workspace)
            databases = try values.decode([Mapping].self, forKey: .databases).map(\.value)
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
        var value: NotionDatabaseMapping {
            NotionDatabaseMapping(databaseID: databaseID, titleProperty: titleProperty, dateProperty: dateProperty,
                statusProperty: statusProperty, statusKind: statusKind ?? .status, doneValue: doneValue, openValue: openValue,
                somedayValue: somedayValue, waitingValue: waitingValue, estimateProperty: estimateProperty,
                projectProperty: projectProperty, deepWorkIDProperty: deepWorkIDProperty ?? "Deep Work id")
        }
    }
    var notion: [Workspace] = []
    var todoist = Todoist()

    init(notion: [Workspace] = [], todoist: Todoist = Todoist()) { self.notion = notion; self.todoist = todoist }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        notion = try values.decodeIfPresent([Workspace].self, forKey: .notion) ?? []
        todoist = try values.decodeIfPresent(Todoist.self, forKey: .todoist) ?? Todoist()
    }
    enum CodingKeys: String, CodingKey { case notion, todoist }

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
