import AppKit
@testable import DesktopComposition
import TasksDomain
import TasksAdapter

/// Answers like Notion would; records every request. Never reaches the network.
private final class NotionFake: TaskTransport {
    var requests: [URLRequest] = []
    var handler: (URLRequest) -> (Int, Any) = { _ in (200, [String: Any]()) }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let (status, json) = handler(request)
        return (try JSONSerialization.data(withJSONObject: json), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock(); private var count = 0
    func add() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}

private func schema(deepWorkID: Bool) -> [String: Any] {
    func property(_ name: String, _ value: [String: Any]) -> (String, [String: Any]) {
        var value = value; value["name"] = name; value["id"] = name; return (name, value)
    }
    func options(_ names: [String]) -> [[String: Any]] { names.map { ["id": "o-" + $0, "name": $0, "color": "default"] } }
    var properties = Dictionary(uniqueKeysWithValues: [
        property("Nombre", ["type": "title", "title": [String: Any]()]),
        property("Fecha", ["type": "date", "date": [String: Any]()]),
        property("Estado", ["type": "status", "status": ["options": options(["Por hacer", "En curso", "Hecho"]), "groups": [
            ["id": "g1", "name": "To-do", "option_ids": ["o-Por hacer"]],
            ["id": "g2", "name": "In progress", "option_ids": ["o-En curso"]],
            ["id": "g3", "name": "Complete", "option_ids": ["o-Hecho"]]]]]),
        property("Prioridad", ["type": "select", "select": ["options": options(["P1", "P2", "P3", "P4"])]]),
    ])
    if deepWorkID { properties["Deep Work id"] = ["id": "dw", "name": "Deep Work id", "type": "rich_text", "rich_text": [String: Any]()] }
    return ["object": "database", "id": "0123abcd-0123-4567-89ab-0123456789ab", "title": [["plain_text": "Tareas"]], "properties": properties]
}

/// «Conectar Notion» in Ajustes › General, with fakes only: a Notion transport stub, the fixture's token recorder and
/// organizer.json in a temporary folder. Never the real file, keychain or API.
@MainActor func organizerNotionSetupChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try? FileManager.default.removeItem(at: root)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    func mode(_ url: URL) -> Int { ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions] as? NSNumber)?.intValue ?? -1 }
    func object(_ url: URL) -> [String: Any] { (try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any] ?? [:] }
    let id = "0123abcd-0123-4567-89ab-0123456789ab"
    let mapping = NotionDatabaseMapping(databaseID: id, titleProperty: "Nombre", dateProperty: "Fecha", statusProperty: "Estado",
                                        doneValue: "Hecho", openValue: "Por hacer", priorityProperty: "Prioridad")

    // organizer.json: a missing folder is created; the file is 0600 and reads back as the same mapping.
    let fresh = root.appendingPathComponent("fresh/.config/deep-work/organizer.json")
    try OrganizerConfiguration.saveNotion(workspace: "Personal", mapping: mapping, name: "Tareas", to: fresh)
    if case let .loaded(read) = OrganizerConfiguration.load(fresh) {
        try check("organizer.json is created with its folder, mode 0600, and reads back as the saved database",
                  mode(fresh) == 0o600 && read.notion.map(\.workspace) == ["Personal"] && read.notion[0].databases == [mapping]
                  && read.notion[0].names[id] == "Tareas")
    } else { try check("organizer.json is created and readable", false) }

    // Merge: other keys, other workspaces and keys written by hand in the same database stay.
    let merged = root.appendingPathComponent("merge/organizer.json")
    try FileManager.default.createDirectory(at: merged.deletingLastPathComponent(), withIntermediateDirectories: true)
    let original: [String: Any] = [
        "todoist": ["createProjectID": "inbox"], "futureKey": ["kept": true], "assistant": ["mcp": "old"],
        "projects": ["list": [["name": "Budgy"]]],
        "notion": [["workspace": "cutmax", "extra": 1, "databases": [[
            "databaseID": "ffffffffffffffffffffffffffffffff", "titleProperty": "Name", "statusProperty": "Status",
            "doneValue": "Done", "openValue": "To do", "name": "Board"]]],
                   ["workspace": "Personal", "databases": [[
            "databaseID": id.replacingOccurrences(of: "-", with: ""), "titleProperty": "Viejo", "statusProperty": "Viejo",
            "doneValue": "x", "openValue": "y", "estimateProperty": "Minutos", "assignee": "Ángel", "assigneeProperty": "Persona",
            "dateProperty": "Antigua", "name": "Mis tareas"]]]],
    ]
    try JSONSerialization.data(withJSONObject: original).write(to: merged)
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: merged.path)
    var noDate = mapping; noDate.dateProperty = nil
    try OrganizerConfiguration.saveNotion(workspace: "Personal", mapping: noDate, name: "Tareas", to: merged)
    try OrganizerConfiguration.saveNotion(workspace: "budgy", mapping: mapping, name: nil, to: merged)
    let after = object(merged)
    let workspaces = after["notion"] as? [[String: Any]] ?? []
    let personal = (workspaces.first { $0["workspace"] as? String == "Personal" }?["databases"] as? [[String: Any]]) ?? []
    try check("Merging keeps every other key of organizer.json, unknown ones included",
              (after["todoist"] as? [String: Any])?["createProjectID"] as? String == "inbox"
              && (after["futureKey"] as? [String: Any])?["kept"] as? Bool == true && after["assistant"] != nil && after["projects"] != nil)
    try check("Merging keeps other workspaces untouched and appends a new one",
              workspaces.map { $0["workspace"] as? String } == ["cutmax", "Personal", "budgy"]
              && NSDictionary(dictionary: workspaces[0]).isEqual(to: (original["notion"] as! [[String: Any]])[0]))
    try check("The same database (dashes or not) is updated in place: inferred keys replaced or removed, hand-written ones kept",
              personal.count == 1 && personal[0]["titleProperty"] as? String == "Nombre" && personal[0]["dateProperty"] == nil
              && personal[0]["assignee"] as? String == "Ángel" && personal[0]["estimateProperty"] as? String == "Minutos"
              && personal[0]["name"] as? String == "Mis tareas" && personal[0]["deepWorkIDProperty"] as? String == "Deep Work id"
              && personal[0]["statusKind"] as? String == "status")
    try check("A rewritten organizer.json is 0600 and leaves no temporary file",
              mode(merged) == 0o600 && (try FileManager.default.contentsOfDirectory(atPath: merged.deletingLastPathComponent().path)) == ["organizer.json"])
    let broken = root.appendingPathComponent("broken/organizer.json")
    try FileManager.default.createDirectory(at: broken.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("{ \"notion\": [ ".utf8).write(to: broken)
    var refused = false
    do { try OrganizerConfiguration.saveNotion(workspace: "Personal", mapping: mapping, name: nil, to: broken) } catch is OrganizerFileInvalid { refused = true }
    try check("An organizer.json that is not valid JSON is never overwritten",
              refused && (try String(contentsOf: broken, encoding: .utf8)) == "{ \"notion\": [ ")

    // Without a transport (fixtures) «Comprobar» answers as offline and sends nothing.
    let offline = OrganizerNotionSetup()
    final class Box { var report: OrganizerNotionSetup.Report? }
    let offlineReport = Box()
    Task { @MainActor in offlineReport.report = await offline.check(workspace: "Personal", token: "t", link: id) }
    try check("Without a transport, «Comprobar» says there is no connection", spin { offlineReport.report != nil }
              && offlineReport.report?.text.hasPrefix("Sin conexión con Notion") == true && offline.checked == nil)

    // The panel, end to end, in a composed organizer.
    let fixture = try OrganizerFixture(root.appendingPathComponent("app"))
    try check("Notion setup fixture starts", try fixture.start())
    let organizer = fixture.organizer
    let fake = NotionFake()
    var hasDeepWorkID = false
    fake.handler = { request in
        if request.httpMethod == "PATCH" { hasDeepWorkID = true }
        return (200, schema(deepWorkID: hasDeepWorkID))
    }
    organizer.services.notionTransport = fake
    let file = root.appendingPathComponent("app/config/organizer.json")
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONSerialization.data(withJSONObject: ["futureKey": 7, "todoist": ["createProjectID": "inbox"]]).write(to: file)
    organizer.projectsFile = file
    let reloads = Counter()
    var reloaded = OrganizerConfigured(sources: organizer.services.sources, origins: organizer.services.origins!,
                                       createIn: organizer.services.createIn, notionWorkspaces: ["Personal"])
    reloaded.projectsFile = file
    let reloadedValue = reloaded
    organizer.services.configure = { reloads.add(); return reloadedValue }

    let view = organizer.settingsView()
    func press(_ button: NSButton) -> Bool { button.performClick(nil); return spin { view.working == nil } }
    try check("«Conectar Notion» fields are labelled for VoiceOver and follow each other with Tab",
              view.notionName.accessibilityLabel() == "Nombre del espacio de Notion"
              && view.notionToken.accessibilityLabel() == "Token de la integración de Notion"
              && view.notionLink.accessibilityLabel() == "Enlace o id de la base de Notion"
              && view.notionCheck.accessibilityLabel() == "Comprobar la base de Notion"
              && view.notionName.nextKeyView === view.notionToken && view.notionToken.nextKeyView === view.notionLink
              && view.notionLink.nextKeyView === view.notionCheck && view.notionCheck.nextKeyView === view.notionMore && view.notionMore.nextKeyView === view.notionCreate
              && view.notionCreate.nextKeyView === view.notionSave && view.notion.isEmpty
              && !view.notionSave.isEnabled && view.notionCreate.isHidden)

    try check("«Comprobar» with nothing typed asks for the name and sends nothing",
              press(view.notionCheck) && view.notionResult.stringValue.hasPrefix("Escribe un nombre corto") && fake.requests.isEmpty)
    view.notionName.stringValue = "Personal"; view.notionToken.stringValue = "ntn_prueba"
    view.notionLink.stringValue = "https://www.notion.so/angel/Tareas-0123abcd0123456789ab0123456789ab?v=ffffffffffffffffffffffffffffffff"
    fake.handler = { _ in (401, ["object": "error", "status": 401, "code": "unauthorized", "message": "API token is invalid."]) }
    try check("A rejected token says so in Spanish and «Guardar» stays off",
              press(view.notionCheck) && view.notionResult.stringValue.hasPrefix("Notion rechazó el token") && !view.notionSave.isEnabled)
    fake.handler = { _ in (404, ["object": "error", "status": 404, "code": "object_not_found", "message": "Could not find database"]) }
    try check("A database not shared with the integration asks to share it",
              press(view.notionCheck) && view.notionResult.stringValue.contains("Comparte la base con la integración en Notion"))
    fake.handler = { request in
        if request.httpMethod == "PATCH" { hasDeepWorkID = true }
        return (200, schema(deepWorkID: hasDeepWorkID))
    }
    fake.requests = []
    try check("«Comprobar» reads the schema once and shows the mapping in plain Spanish",
              press(view.notionCheck) && fake.requests.count == 1 && fake.requests[0].httpMethod == "GET"
              && fake.requests[0].url?.path == "/v1/databases/\(id)"
              && fake.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer ntn_prueba"
              && view.notionResult.stringValue.hasPrefix("Base «Tareas» encontrada.") && !view.notionMore.isHidden
              && !view.notionResult.stringValue.contains("Título: Nombre"))
    view.notionMore.state = .on; view.toggleDetails()
    try check("«Ver propiedades» unfolds the mapping in plain Spanish (and folds it again)",
              view.notionResult.stringValue.contains("Título: Nombre · Fecha: Fecha · Estado: Estado (Hecho / Por hacer) · Prioridad: Prioridad · Proyecto: —"))
    view.notionMore.state = .off; view.toggleDetails()
    try check("A database without «Deep Work id» names it and offers to create it; nothing is changed in Notion yet",
              view.notionResult.stringValue.contains("Falta la propiedad «Deep Work id»") && !view.notionCreate.isHidden
              && !view.notionSave.isEnabled && !fake.requests.contains { $0.httpMethod == "PATCH" } && fixture.tokens.saved.isEmpty)

    // Look at it: the panel after «Comprobar», light and dark.
    for dark in [false, true] {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!, backdrop = NSView(frame: view.bounds)
        backdrop.appearance = appearance; backdrop.wantsLayer = true
        appearance.performAsCurrentDrawingAppearance { backdrop.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }
        backdrop.addSubview(view)
        let url = root.appendingPathComponent("ajustes-conectar-notion-\(dark ? "dark" : "light").png")
        try snapshot(backdrop, url)
        try check("Ajustes › «Conectar Notion» \(dark ? "dark" : "light") keeps every control inside the view",
                  view.subviews.allSatisfy { $0.isHidden || view.bounds.contains($0.frame) }
                  && view.notionCreate.superview.map { $0.bounds.contains(view.notionCreate.frame) } == true
                  && !view.notionMore.isHidden
                  && view.notionMore.superview.map { $0.bounds.contains(view.notionMore.frame) } == true
                  && FileManager.default.fileExists(atPath: url.path))
        view.removeFromSuperview()
    }

    try check("«Crear la propiedad «Deep Work id»» PATCHes the database only on that press and then allows «Guardar»",
              press(view.notionCreate) && fake.requests.filter { $0.httpMethod == "PATCH" }.count == 1
              && view.notionResult.stringValue.contains("Lista para guardar") && view.notionSave.isEnabled && view.notionCreate.isHidden)
    view.notionName.stringValue = "Otro"
    view.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: view.notionName))
    try check("Editing a field after «Comprobar» turns «Guardar» off until the next check",
              !view.notionSave.isEnabled && view.setup?.checked == nil && fixture.tokens.saved.isEmpty)
    view.notionName.stringValue = "Personal"
    try check("Checking again with the property in place is ready to save", press(view.notionCheck) && view.notionSave.isEnabled)
    try check("«Guardar» saves the token through saveToken, writes organizer.json and reloads the configuration",
              press(view.notionSave) && fixture.tokens.saved.count == 1 && fixture.tokens.saved[0].0 == .notion(workspace: "Personal")
              && fixture.tokens.saved[0].1 == "ntn_prueba" && reloads.value == 1 && organizer.services.notionWorkspaces == ["Personal"]
              && view.notionResult.stringValue.hasPrefix("Notion conectado") && view.notionToken.stringValue.isEmpty)
    let written = object(file)
    if case let .loaded(read) = OrganizerConfiguration.load(file) {
        try check("The saved organizer.json keeps its keys, is 0600 and maps the checked database",
                  written["futureKey"] as? Int == 7 && (written["todoist"] as? [String: Any])?["createProjectID"] as? String == "inbox"
                  && mode(file) == 0o600 && read.notion.map(\.workspace) == ["Personal"]
                  && read.notion[0].databases.first?.titleProperty == "Nombre" && read.notion[0].databases.first?.doneValue == "Hecho"
                  && read.notion[0].databases.first?.openValue == "Por hacer" && read.notion[0].databases.first?.priorityProperty == "Prioridad"
                  && read.notion[0].databases.first?.deepWorkIDProperty == "Deep Work id" && read.notion[0].names[id] == "Tareas")
    } else { try check("The saved organizer.json reads back", false) }
}
