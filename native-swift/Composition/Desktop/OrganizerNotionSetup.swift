import Foundation
import TasksAdapter

/// organizer.json could not be merged: it exists but is not a JSON object (or its `notion` is not a list). Nothing is written.
struct OrganizerFileInvalid: Error {}

extension OrganizerConfiguration {
    /// Keys of a database entry that «Conectar Notion» infers: they are replaced (or removed when not found). Every
    /// other key of an existing entry (`assignee`, `estimateProperty`…) and of the file stays as it was.
    static let inferredKeys = ["databaseID", "titleProperty", "dateProperty", "statusProperty", "statusKind", "doneValue", "openValue",
                               "somedayValue", "waitingValue", "closedValues", "priorityProperty", "projectProperty", "deepWorkIDProperty"]

    /// Adds (or updates) one Notion database under `workspace` in `organizer.json`, round-tripping the rest of the file
    /// as a dictionary so unknown keys and other workspaces survive. Creates the folder (0700) if missing and writes
    /// through a 0600 temporary file renamed over the original; a symlinked file is written where it points.
    static func saveNotion(workspace: String, mapping: NotionDatabaseMapping, name: String?, to file: URL) throws {
        let target = file.resolvingSymlinksInPath()
        var object: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: target.path) {
            guard let existing = (try? JSONSerialization.jsonObject(with: Data(contentsOf: target))) as? [String: Any] else { throw OrganizerFileInvalid() }
            object = existing
        }
        guard object["notion"] == nil || object["notion"] is [[String: Any]] else { throw OrganizerFileInvalid() }
        var workspaces = object["notion"] as? [[String: Any]] ?? []
        let index = workspaces.firstIndex { $0["workspace"] as? String == workspace } ?? {
            workspaces.append(["workspace": workspace, "databases": [[String: Any]]()]); return workspaces.count - 1
        }()
        var databases = workspaces[index]["databases"] as? [[String: Any]] ?? []
        let same = databases.firstIndex { ($0["databaseID"] as? String).map(normalizedID) == normalizedID(mapping.databaseID) }
        var entry = same.map { databases[$0] } ?? [:]
        let values: [String: Any?] = [
            "databaseID": mapping.databaseID, "titleProperty": mapping.titleProperty, "dateProperty": mapping.dateProperty,
            "statusProperty": mapping.statusProperty, "statusKind": mapping.statusKind.rawValue, "doneValue": mapping.doneValue,
            "openValue": mapping.openValue, "somedayValue": mapping.somedayValue, "waitingValue": mapping.waitingValue,
            "closedValues": mapping.closedValues, "priorityProperty": mapping.priorityProperty, "projectProperty": mapping.projectProperty,
            "deepWorkIDProperty": mapping.deepWorkIDProperty,
        ]
        for key in inferredKeys { entry[key] = values[key] ?? nil }
        // A name written by hand wins over the database's title.
        if entry["name"] == nil, let name, !name.isEmpty { entry["name"] = name }
        if let same { databases[same] = entry } else { databases.append(entry) }
        workspaces[index]["databases"] = databases
        object["notion"] = workspaces

        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        let folder = target.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let temporary = folder.appendingPathComponent(".\(target.lastPathComponent).\(UUID().uuidString).tmp")
        guard FileManager.default.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        guard rename(temporary.path, target.path) == 0 else {
            let code = errno; try? FileManager.default.removeItem(at: temporary)
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
    }

    static func normalizedID(_ id: String) -> String { id.replacingOccurrences(of: "-", with: "").lowercased() }
}

/// Ajustes › General › «Conectar Notion»: «Comprobar» reads the database's schema with the typed token, «Crear la
/// propiedad «Deep Work id»» adds it only on that press, and «Guardar» stores the token in the keychain and the
/// database in organizer.json. Nothing reaches Notion, the keychain or the file without one of those presses.
@MainActor final class OrganizerNotionSetup {
    /// What the panel shows after a step.
    struct Report: Equatable {
        var text: String
        var canSave = false
        var canCreate = false
        /// The connection was saved: the token field empties.
        var saved = false
        /// How each Notion property is read, behind «Ver propiedades» (nil when there is nothing to show).
        var details: String?
    }
    struct Checked {
        var workspace: String, token: String, databaseID: String
        var schema: NotionSchemaInference
    }

    /// nil (fixtures) means no network at all: «Comprobar» answers as if offline.
    var transport: TaskTransport?
    /// organizer.json; nil while the configuration is still being read at start.
    var file: () -> URL? = { nil }
    var saveToken: (OrganizerToken, String) throws -> Void = { _, _ in }
    /// Reads the configuration again so the new database is used at once; false when that is not possible here.
    var reload: () async -> Bool = { false }
    private(set) var checked: Checked?
    private(set) var busy = false

    static let hint = "Crea una integración interna en notion.so/my-integrations, comparte la base con ella (••• › Conexiones) y pulsa «Comprobar»."

    func check(workspace: String, token: String, link: String) async -> Report {
        checked = nil
        let workspace = workspace.trimmingCharacters(in: .whitespacesAndNewlines), token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if workspace.isEmpty { return Report(text: "Escribe un nombre corto para este espacio de Notion, p. ej. «Personal».") }
        if workspace.contains("/") { return Report(text: "El nombre del espacio no puede llevar «/».") }
        if token.isEmpty { return Report(text: "Pega el token de la integración de Notion.") }
        guard let id = NotionDatabaseLink.id(link) else {
            return Report(text: "No reconozco la base: pega su enlace de Notion (Compartir › Copiar enlace) o su id de 32 caracteres.")
        }
        guard let transport else { return Report(text: NotionSetupError.network.message) }
        busy = true; defer { busy = false }
        do {
            let schema = try await NotionSetupClient(token: token, transport: transport).database(id)
            checked = Checked(workspace: workspace, token: token, databaseID: id, schema: schema)
            return report(schema)
        } catch { return Report(text: (error as? NotionSetupError ?? .network).message) }
    }

    /// Only on «Crear la propiedad «Deep Work id»», after a «Comprobar» that found it missing — and only on the very
    /// database, token and name on screen now (a field changed since then means nothing is written).
    func createDeepWorkID(workspace: String, token: String, link: String) async -> Report {
        guard let current = checked, let transport else { return Report(text: "Pulsa «Comprobar» primero.") }
        guard matches(current, workspace: workspace, token: token, link: link) else {
            checked = nil
            return Report(text: "Cambiaste el nombre, el token o la base: vuelve a pulsar «Comprobar».")
        }
        busy = true; defer { busy = false }
        do {
            let schema = try await NotionSetupClient(token: current.token, transport: transport).addDeepWorkID(current.databaseID)
            checked?.schema = schema
            return report(schema, created: true)
        } catch {
            var failed = report(current.schema)
            failed.text = (error as? NotionSetupError ?? .network).message
            return failed
        }
    }

    func save(workspace: String, token: String, link: String) async -> Report {
        guard let current = checked, let mapping = current.schema.mapping else { return Report(text: "Pulsa «Comprobar» primero.") }
        guard matches(current, workspace: workspace, token: token, link: link) else {
            checked = nil
            return Report(text: "Cambiaste el nombre, el token o la base: vuelve a pulsar «Comprobar».")
        }
        guard let file = file() else { return Report(text: "Deep Work aún está leyendo la configuración; prueba en un momento.", canSave: true) }
        do { try saveToken(.notion(workspace: current.workspace), current.token) }
        catch { return Report(text: "No se pudo guardar el token de Notion en el llavero.", canSave: true) }
        let name = current.schema.name.isEmpty ? nil : current.schema.name
        do { try OrganizerConfiguration.saveNotion(workspace: current.workspace, mapping: mapping, name: name, to: file) }
        catch is OrganizerFileInvalid {
            return Report(text: "~/.config/deep-work/organizer.json no es JSON válido: arréglalo o muévelo y vuelve a pulsar «Guardar».", canSave: true)
        } catch { return Report(text: "No se pudo escribir ~/.config/deep-work/organizer.json.", canSave: true) }
        checked = nil
        let title = name.map { "«\($0)»" } ?? "la base"
        if await reload() { return Report(text: "Notion conectado: \(title) (\(current.workspace)) ya se lee en Deep Work.", saved: true) }
        return Report(text: "Notion conectado. Se usa al volver a abrir Deep Work.", saved: true)
    }

    func matches(_ current: Checked, workspace: String, token: String, link: String) -> Bool {
        current.workspace == workspace.trimmingCharacters(in: .whitespacesAndNewlines)
            && current.token == token.trimmingCharacters(in: .whitespacesAndNewlines) && NotionDatabaseLink.id(link) == current.databaseID
    }

    /// The text field changed after «Comprobar»: what was checked no longer applies.
    func invalidate() { checked = nil }

    func report(_ schema: NotionSchemaInference, created: Bool = false) -> Report {
        // First what was found and the one next step; the property mapping waits behind «Ver propiedades».
        let title = schema.name.isEmpty ? "Base encontrada." : "Base «\(schema.name)» encontrada."
        let blockers = schema.blockers
        let next: String
        if blockers.isEmpty { next = created ? "«Deep Work id» creada. Lista para guardar." : "Lista para guardar." }
        else if schema.needsDeepWorkID && blockers.count == 1 { next = "Falta la propiedad «Deep Work id» para añadir tareas: créala con el botón." }
        else { next = blockers[0] }
        return Report(text: title + " " + next, canSave: schema.mapping != nil, canCreate: schema.needsDeepWorkID, details: schema.summary)
    }
}

extension DesktopOrganizer {
    /// «Conectar Notion» with this organizer's services: the transport production gives, the keychain and organizer.json.
    func notionSetup() -> OrganizerNotionSetup {
        let setup = OrganizerNotionSetup()
        setup.transport = services.notionTransport
        setup.file = { [weak self] in self?.projectsFile }
        setup.saveToken = services.saveToken
        setup.reload = { [weak self] in
            guard let self, let load = services.configure else { return false }
            let value = await Task.detached { load() }.value
            configure(value)
            await refresh()
            return true
        }
        return setup
    }
}
