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
        /// Other names a task's own product may carry («Budky» for Budgy, «Ambos»): a Notion task whose product
        /// property says one of them belongs here, whatever its board.
        var aliases: [String]?
        /// Projects whose logos share this one's square, side by side (CutMax + Budky), when it has no image or icon.
        var combines: [String]?
        /// Listed first in the column (CutMax, Budky): before other tasks of the same day and time.
        var first: Bool?
        init(name: String, logo: String? = nil, icon: String? = nil, aliases: [String]? = nil, combines: [String]? = nil, first: Bool? = nil) {
            self.name = name; self.logo = logo; self.icon = icon; self.aliases = aliases; self.combines = combines; self.first = first
        }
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
        case .reminders: "reminders"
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
    /// The project a Notion task names itself (its product property: «Budky», «Cutmax», «Ambos»), by name or
    /// alias; nil when it names none, and for Todoist, whose `project` is the list.
    func ownProject(_ item: TaskItem) -> String? {
        guard case .notion = item.origin, !item.project.isEmpty else { return nil }
        let wanted = Self.normalized(item.project)
        return settings.list.first { project in
            ([project.name] + (project.aliases ?? [])).contains { Self.normalized($0) == wanted }
        }?.name
    }
    /// A task's own product first, then its list's project.
    func project(_ item: TaskItem) -> String? { ownProject(item) ?? project(list: Self.key(item))?.project }

    /// Task id → project, for the column.
    func assignments(_ items: [TaskItem]) -> [String: String] {
        var result: [String: String] = [:]
        var cache: [String: String?] = [:]
        for item in items {
            if let own = ownProject(item) { result[item.id] = own; continue }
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

/// Logos read at runtime from Ángel's files (never bundled), downsampled to thumbnail size (64 px) so
/// multi-megapixel PNGs never sit decoded in ImageIO, lucide icons drawn in violet, and combined logos
/// rasterized once and cached by source so repeated renders never recreate NSImage instances or rebuild rows.
enum ProjectLogos {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: NSImage] = [:]
    /// lucide names T3 Code uses for projects without an image.
    static let lucide: [String: ThemeIcon] = ["fingerprint": .fingerprint, "calendar-days": .calendarDays, "server": .server]
    /// Maximum pixel dimension for project logos (drawn at 14–28 pt; 64 px covers @2x cleanly at ~16 KB each).
    static let maxThumbnailPixels = 64

    private static func loadThumbnail(at path: String) -> NSImage? {
        let url = URL(fileURLWithPath: path)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return NSImage(contentsOfFile: path)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxThumbnailPixels
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return NSImage(contentsOfFile: path)
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: max(1, CGFloat(cgImage.width) / 2), height: max(1, CGFloat(cgImage.height) / 2)))
    }

    private static func rasterize(width: Int, height: Int, _ draw: (NSRect) -> Void) -> NSImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        draw(NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        guard let cgImage = ctx.makeImage() else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: CGFloat(width) / 2, height: CGFloat(height) / 2))
    }

    static func image(_ project: ProjectSettings.Project, in list: [ProjectSettings.Project] = []) -> NSImage? {
        if let path = project.logo, !path.isEmpty {
            let expanded = (path as NSString).expandingTildeInPath
            if let cached = lock.withLock({ cache[expanded] }) { return cached }
            if let image = loadThumbnail(at: expanded) {
                lock.withLock { cache[expanded] = image }
                return image
            }
        }
        if let name = project.icon, let icon = lucide[name] {
            let key = "icon:" + name
            if let cached = lock.withLock({ cache[key] }) { return cached }
            // The lucide shape T3 Code shows, in the same violet, on a square canvas.
            let image = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
                icon.draw(in: rect.insetBy(dx: 2, dy: 2), color: Theme.projectViolet)
                return true
            }
            lock.withLock { cache[key] = image }
            return image
        }
        if let names = project.combines {
            // «Ambos»: each logo fills its half of the square (cover), a thin gap between them, rasterized and cached.
            let resolved = names.compactMap { name in list.first { $0.name == name && $0.combines == nil } }
            let key = "combines:" + resolved.map { $0.logo ?? $0.icon ?? $0.name }.joined(separator: "|")
            if let cached = lock.withLock({ cache[key] }) { return cached }
            let parts = resolved.compactMap { image($0) }
            guard parts.count > 1 else { return parts.first }
            guard let combined = rasterize(width: maxThumbnailPixels, height: maxThumbnailPixels, { rect in
                let width = rect.width / CGFloat(parts.count)
                for (index, part) in parts.enumerated() where part.size.width > 0 && part.size.height > 0 {
                    let slot = NSRect(x: CGFloat(index) * width, y: 0, width: width, height: rect.height).insetBy(dx: index == 0 ? 0 : 2, dy: 0)
                    let scale = max(slot.width / part.size.width, slot.height / part.size.height)
                    let size = NSSize(width: part.size.width * scale, height: part.size.height * scale)
                    NSGraphicsContext.saveGraphicsState()
                    NSBezierPath(rect: slot).addClip()
                    part.draw(in: NSRect(x: slot.midX - size.width / 2, y: slot.midY - size.height / 2, width: size.width, height: size.height))
                    NSGraphicsContext.restoreGraphicsState()
                }
            }) else { return parts.first }
            lock.withLock { cache[key] = combined }
            return combined
        }
        return nil
    }
    static func projects(_ settings: ProjectSettings) -> [TaskProject] {
        settings.list.map { TaskProject(name: $0.name, logo: image($0, in: settings.list)) }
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
enum OrganizerSettingsTab: Equatable, CaseIterable { case calendars, general, projects }

extension DesktopOrganizer {
    /// The remembered filter, keeping only projects that still exist (empty: «Todos los proyectos»).
    var projectFilter: Set<String> { Set(state.projectFilter).intersection(catalog.settings.list.map(\.name)) }
    /// «Budgy y Universidad» while the column is filtered; nil otherwise.
    var projectScope: String? { projectFilter.isEmpty ? nil : columnProjects().label }

    func columnProjects() -> TaskProjects {
        TaskProjects(list: ProjectLogos.projects(catalog.settings), of: catalog.assignments(tasks.items),
                     filter: projectFilter, grouped: state.groupByProject,
                     first: Set(catalog.settings.list.filter { $0.first == true }.map(\.name)))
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
        // Empty states: how to add a task, and «Abrir Ajustes» (General, where Todoist and Notion connect) with no origin.
        column.captureHint = "⌥Espacio para apuntar"
        column.onConnect = { [weak self] in
            guard let self else { return }
            settingsTab = .general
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
