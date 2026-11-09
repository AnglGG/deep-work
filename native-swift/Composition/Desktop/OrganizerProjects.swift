import AppKit
import TasksDomain
import TasksUI
import PlannerUI
import MotionSystem

/// The `projects` key of `organizer.json` (Proyectos, AjustesProyectos): Ángel's projects in his order, each with a
/// logo file read at runtime or a lucide icon name, and the lists he assigned by hand. Everything else is automatic.
struct ProjectSettings: Codable, Equatable {
    struct Project: Codable, Equatable {
        var name: String
        /// An image file (absolute or `~/…`), never bundled: a missing file falls back to the initial.
        var logo: String?
        /// A lucide name drawn in violet («fingerprint», «calendar-days», «server») when there is no image.
        var icon: String?
    }
    var list: [Project] = []
    /// List key (`ProjectCatalog.key`) → project name, chosen in Ajustes; "" keeps a list without a project.
    var lists: [String: String] = [:]
    init(list: [Project] = [], lists: [String: String] = [:]) { self.list = list; self.lists = lists }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        list = try values.decodeIfPresent([Project].self, forKey: .list) ?? []
        lists = try values.decodeIfPresent([String: String].self, forKey: .lists) ?? [:]
    }
}

/// Which project each list and task belongs to. A list is a Todoist project («todoist/Budgy»; sections after « / »
/// belong to it) or a Notion database («notion/budgy/<id>»). Automatic: a Notion database goes to the project named
/// like its workspace or database («Budgy tasks» → Budgy); a Todoist project to the project with the same name,
/// ignoring case and accents. A hand-made assignment wins.
struct ProjectCatalog: Equatable {
    var settings = ProjectSettings()
    /// "workspace/databaseID" → the database's name in `organizer.json` («Budgy tasks»).
    var notionNames: [String: String] = [:]

    enum How: Equatable { case automatic, sameName, chosen }

    static func key(_ item: TaskItem) -> String {
        switch item.origin {
        case .todoist: "todoist/" + todoistProject(item.project)
        case let .notion(workspace, database): "notion/\(workspace)/\(database)"
        }
    }
    static func todoistProject(_ project: String) -> String {
        project.components(separatedBy: " / ").first?.trimmingCharacters(in: .whitespaces) ?? project
    }
    static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_ES")).trimmingCharacters(in: .whitespaces)
    }
    /// «Notion · Budgy tasks», «Todoist · Bandeja de entrada».
    func listName(_ key: String) -> String {
        let parts = key.split(separator: "/", maxSplits: 2).map(String.init)
        if parts.first == "todoist" { let name = parts.count > 1 ? parts[1] : ""; return "Todoist · " + (name == "Inbox" ? "Bandeja de entrada" : name) }
        guard parts.count == 3 else { return key }
        return "Notion · " + (notionNames[parts[1] + "/" + parts[2]] ?? parts[1].prefix(1).uppercased() + parts[1].dropFirst())
    }
    /// The automatic project of a list and the rule that gave it.
    func automatic(_ key: String) -> (project: String, how: How)? {
        let parts = key.split(separator: "/", maxSplits: 2).map(String.init)
        let names = settings.list.map(\.name)
        if parts.first == "todoist", parts.count > 1 {
            return names.first { Self.normalized($0) == Self.normalized(parts[1]) }.map { ($0, .sameName) }
        }
        guard parts.first == "notion", parts.count == 3 else { return nil }
        let workspace = Self.normalized(parts[1]), database = Self.normalized(notionNames[parts[1] + "/" + parts[2]] ?? "")
        // The database's own name first («Universidad» in the personal workspace), then the workspace's.
        let byDatabase = names.first { name in
            let name = Self.normalized(name)
            return !database.isEmpty && (name == database || database.hasPrefix(name + " "))
        }
        return (byDatabase ?? names.first { Self.normalized($0) == workspace }).map { ($0, .automatic) }
    }
    /// The project of a list (nil: «Sin proyecto») and how it was decided.
    func project(list key: String) -> (project: String, how: How)? {
        if let chosen = settings.lists[key] {
            return chosen.isEmpty || !settings.list.contains(where: { $0.name == chosen }) ? nil : (chosen, .chosen)
        }
        return automatic(key)
    }
    func project(_ item: TaskItem) -> String? { project(list: Self.key(item))?.project }

    /// Task id → project, for the column.
    func assignments(_ items: [TaskItem]) -> [String: String] {
        var result: [String: String] = [:]
        var cache: [String: String?] = [:]
        for item in items {
            let key = Self.key(item)
            let project = cache[key] ?? project(list: key)?.project
            cache[key] = project
            if let project { result[item.id] = project }
        }
        return result
    }
    /// The lists seen in `items` with their task counts, by project («Sin proyecto»: key nil).
    func lists(_ items: [TaskItem]) -> [(key: String, project: String?, how: How?, count: Int)] {
        let counts = Dictionary(grouping: items.filter { $0.parentID == nil && !$0.completed }, by: Self.key).mapValues(\.count)
        // Lists whose tasks are all done, and lists assigned by hand, stay visible with their count.
        let keys = Set(items.map(Self.key)).union(settings.lists.keys)
        return keys.sorted { listName($0).localizedStandardCompare(listName($1)) == .orderedAscending }.map { key in
            let decided = project(list: key)
            return (key, decided?.project, decided?.how, counts[key] ?? 0)
        }
    }
}

/// Logos read at runtime from Ángel's files (never bundled), lucide icons drawn in violet, cached by source.
enum ProjectLogos {
    nonisolated(unsafe) private static var cache: [String: NSImage] = [:]
    /// lucide name → SF Symbol drawn in the same violet.
    static let symbols = ["fingerprint": "touchid", "calendar-days": "calendar", "server": "server.rack"]

    static func image(_ project: ProjectSettings.Project) -> NSImage? {
        if let path = project.logo, !path.isEmpty {
            let expanded = (path as NSString).expandingTildeInPath
            if let cached = cache[expanded] { return cached }
            if let image = NSImage(contentsOfFile: expanded) { cache[expanded] = image; return image }
        }
        if let icon = project.icon, let symbol = symbols[icon] ?? (NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil ? icon : nil) {
            let key = "icon:" + symbol
            if let cached = cache[key] { return cached }
            guard let base = NSImage(systemSymbolName: symbol, accessibilityDescription: project.name)?
                .withSymbolConfiguration(.init(pointSize: 26, weight: .regular).applying(.init(paletteColors: [Theme.projectViolet]))) else { return nil }
            // A square canvas so «cover» drawing keeps the whole symbol.
            let image = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
                let scale = min(28 / base.size.width, 28 / base.size.height)
                let size = NSSize(width: base.size.width * scale, height: base.size.height * scale)
                base.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
                return true
            }
            cache[key] = image
            return image
        }
        return nil
    }
    static func projects(_ settings: ProjectSettings) -> [TaskProject] {
        settings.list.map { TaskProject(name: $0.name, logo: image($0)) }
    }
}

extension ProjectSettings {
    /// Writes only the `projects` key of `organizer.json`, keeping every other key, with mode 600.
    func save(to file: URL) throws {
        var object: [String: Any] = [:]
        if let data = try? Data(contentsOf: file), let existing = try JSONSerialization.jsonObject(with: data) as? [String: Any] { object = existing }
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(self))
        object["projects"] = encoded
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}

/// Which Ajustes tab the next opening shows: the column's «Editar proyectos…» opens «Proyectos».
enum OrganizerSettingsTab: Equatable { case general, projects }

extension DesktopOrganizer {
    /// The remembered filter, keeping only projects that still exist (empty: «Todos los proyectos»).
    var projectFilter: Set<String> { Set(state.projectFilter).intersection(catalog.settings.list.map(\.name)) }
    /// «Budgy y Universidad» while the column is filtered; nil otherwise.
    var projectScope: String? { projectFilter.isEmpty ? nil : columnProjects().label }

    func columnProjects() -> TaskProjects {
        TaskProjects(list: ProjectLogos.projects(catalog.settings), of: catalog.assignments(tasks.items),
                     filter: projectFilter, grouped: state.groupByProject)
    }

    /// Filtered: the blocks and sessions of other projects (and of no project) stay in their slot at 35 %.
    func dimOtherProjects(_ items: [PlannerItem]) -> [PlannerItem] {
        let filter = projectFilter
        guard !filter.isEmpty else { return items }
        let byID = Dictionary(tasks.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return items.map { item in
            guard item.kind == .block || item.kind == .session else { return item }
            var item = item
            item.dimmed = !(item.taskID.flatMap { byID[$0] }.flatMap(catalog.project).map(filter.contains) ?? false)
            return item
        }
    }

    func connectProjects() {
        let column = screen.column
        column.onFilterProjects = { [weak self] filter in
            guard let self else { return }
            state.projectFilter = filter.sorted(); saveState(); render()
        }
        column.onGroupByProject = { [weak self] grouped in
            guard let self else { return }
            state.groupByProject = grouped; saveState(); render()
        }
        column.onEditProjects = { [weak self] in
            guard let self else { return }
            settingsTab = .projects
            shell?.showCalendarSettings()
        }
    }

    /// Ajustes · Proyectos changed the list or an assignment: the column and calendar follow at once and the
    /// `projects` key of `organizer.json` is written (the other keys stay as they were).
    func changeProjects(_ settings: ProjectSettings) {
        catalog.settings = settings
        state.projectFilter = state.projectFilter.filter { name in settings.list.contains { $0.name == name } }
        if let file = projectsFile {
            do { try settings.save(to: file) } catch { shell?.notify("No se pudieron guardar los proyectos en organizer.json.") }
        }
        saveState(); render()
    }

    func projectSettingsView() -> ProjectSettingsView {
        let view = ProjectSettingsView(catalog: catalog, items: tasks.items)
        view.onChange = { [weak self] in self?.changeProjects($0) }
        view.chooseImage = projectImageChooser
        return view
    }
}
