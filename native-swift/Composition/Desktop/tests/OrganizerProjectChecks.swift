import AppKit
@testable import DesktopComposition
import TasksDomain
@testable import TasksUI
@testable import PlannerUI
@testable import AppShell

// Proyectos: organizer.json's `projects`, the automatic and hand-made mapping, the remembered filter, the calendar at
// 35 % and Ajustes · Proyectos writing only its own key.
@MainActor func organizerProjectChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let configURL = root.appendingPathComponent("organizer.json")
    try Data("""
    {"notion": [{"workspace": "bazar", "databases": [{"databaseID": "db-b", "name": "Bazar tasks", "titleProperty": "Nombre", "statusProperty": "Estado",
      "doneValue": "Hecho", "openValue": "Pendiente"}]}],
     "todoist": {"createProjectID": "p1", "createSectionID": null},
     "projects": {"list": [{"name": "Bazar", "logo": "~/nowhere/bazar.png"}, {"name": "Tienda"}, {"name": "Universidad"},
                           {"name": "Personal", "icon": "fingerprint"}],
                  "lists": {"todoist/Inbox": "Personal", "todoist/Compras": ""}}}
    """.utf8).write(to: configURL)
    guard case let .loaded(config) = OrganizerConfiguration.load(configURL) else { try check("organizer.json with projects decodes", false); return }
    let catalog = config.catalog
    try check("organizer.json with projects decodes the list, icons, logos and hand-made lists", catalog.settings.list.map(\.name) == ["Bazar", "Tienda", "Universidad", "Personal"]
        && catalog.settings.list[3].icon == "fingerprint" && catalog.settings.lists["todoist/Inbox"] == "Personal" && catalog.notionNames == ["bazar/db-b": "Bazar tasks"])
    try Data(#"{"todoist": {"createProjectID": null, "createSectionID": null}}"#.utf8).write(to: root.appendingPathComponent("old.json"))
    if case let .loaded(old) = OrganizerConfiguration.load(root.appendingPathComponent("old.json")) {
        try check("An organizer.json without projects still loads, with no projects", old.projects == ProjectSettings())
    } else { try check("An organizer.json without projects still loads, with no projects", false) }

    func item(_ id: String, _ origin: TaskOrigin = .todoist, project: String) -> TaskItem {
        TaskItem(origin: origin, originID: id, title: id, project: project, version: "v1")
    }
    let notion = item("n1", .notion(workspace: "bazar", database: "db-b"), project: "Marketing")
    let bazar = item("b1", project: "Bazar / 🔥 Esta semana"), tienda = item("c1", project: "tienda")
    let uni = item("u1", project: "Universidad 2"), inbox = item("i1", project: "Inbox"), shopping = item("s1", project: "Compras")
    let universidad = item("u2", project: "UNIVERSIDAD")
    try check("Notion «Bazar tasks» → Bazar, automatically", catalog.project(notion) == "Bazar" && catalog.project(list: ProjectCatalog.key(notion))?.how == .automatic)
    try check("A Todoist project goes to the project with its name, sections included, ignoring case and accents",
        catalog.project(bazar) == "Bazar" && catalog.project(tienda) == "Tienda" && catalog.project(universidad) == "Universidad"
        && catalog.project(list: "todoist/Bazar")?.how == .sameName)
    try check("A list with no match has no project; a hand-made choice wins, also «none»", catalog.project(uni) == nil
        && catalog.project(inbox) == "Personal" && catalog.project(list: "todoist/Inbox")?.how == .chosen && catalog.project(shopping) == nil)
    try check("Lists are named as Ajustes shows them", catalog.listName("notion/bazar/db-b") == "Notion · Bazar tasks"
        && catalog.listName("todoist/Inbox") == "Todoist · Bandeja de entrada" && catalog.listName("todoist/Tienda") == "Todoist · Tienda")
    let lists = catalog.lists([notion, bazar, tienda, uni, inbox])
    try check("Ajustes lists every list with its project and open tasks; hand-made lists stay with no task",
        lists.first { $0.key == "todoist/Universidad 2" }.map { $0.project == nil && $0.count == 1 } == true
        && lists.contains { $0.key == "todoist/Compras" && $0.count == 0 })
    try check("A missing logo file has no image (the initial); an icon draws", ProjectLogos.image(catalog.settings.list[0]) == nil
        && ProjectLogos.image(catalog.settings.list[3]) != nil)

    // A Notion task's own product (Producto: Estudio / TIENDA / Ambos) wins over its board; none keeps the board's.
    let logos = root.appendingPathComponent("logos")
    try FileManager.default.createDirectory(at: logos, withIntermediateDirectories: true)
    for (name, color) in [("c", NSColor.black), ("b", NSColor.yellow)] {
        let image = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in color.setFill(); rect.fill(); return true }
        let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
        try bitmap.representation(using: .png, properties: [:])!.write(to: logos.appendingPathComponent(name + ".png"))
    }
    let work = ProjectCatalog(settings: ProjectSettings(list: [
        .init(name: "Bazar", logo: logos.appendingPathComponent("b.png").path, aliases: ["Estudio"], first: true),
        .init(name: "Tienda", logo: logos.appendingPathComponent("c.png").path, first: true),
        .init(name: "Tienda + Estudio", aliases: ["Ambos"], combines: ["Tienda", "Bazar"], first: true), .init(name: "Personal")],
        lists: ["notion/tienda/db-t": ""]))
    let board = TaskOrigin.notion(workspace: "tienda", database: "db-t")
    let estudio = item("nb", board, project: "Estudio"), cut = item("nc", board, project: "TIENDA"), both = item("na", board, project: "Ambos")
    let general = item("ng", board, project: "")
    let tagged = [estudio, cut, both, general].map { task -> TaskItem in var task = task; task.id = task.originID; return task }
    try check("Notion tasks take their own product: Estudio → Bazar, TIENDA → Tienda, Ambos → Tienda + Estudio; none → the board's (none)",
        work.project(estudio) == "Bazar" && work.project(cut) == "Tienda" && work.project(both) == "Tienda + Estudio" && work.project(general) == nil
        && work.assignments(tagged) == ["nb": "Bazar", "nc": "Tienda", "na": "Tienda + Estudio"])
    try check("A Todoist task named like a product still goes by its list", work.project(item("tb", project: "Estudio")) == nil)
    let images = ProjectLogos.projects(work.settings)
    let imagesAgain = ProjectLogos.projects(work.settings)
    try check("Bazar, Tienda and «Ambos» each have their own logo; «Ambos» combines both and is cached across renders", images[0].logo != nil && images[1].logo != nil
        && images[2].logo.map { $0.size.width > 0 && $0.tiffRepresentation != images[0].logo?.tiffRepresentation
            && $0.tiffRepresentation != images[1].logo?.tiffRepresentation } == true
        && images[2].logo === imagesAgain[2].logo && images == imagesAgain)
    let bigPath = logos.appendingPathComponent("big.png")
    if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 512, pixelsHigh: 512, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0),
       let png = rep.representation(using: .png, properties: [:]) {
        try png.write(to: bigPath)
        let thumb = ProjectLogos.image(.init(name: "Big", logo: bigPath.path))
        let cg = thumb?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        try check("Large project PNG logos are downsampled to thumbnail size instead of kept full-res",
            cg != nil && max(cg!.width, cg!.height) <= ProjectLogos.maxThumbnailPixels)
    }

    // The column with the work board: each task with its product's logo, the three of them listed first.
    var personal = item("tp", project: "Inbox"); personal.id = "tp"; personal.priority = 1
    let workColumn = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 320, height: 560), today: Date())
    workColumn.appearance = NSAppearance(named: .aqua)
    workColumn.projects = TaskProjects(list: images, of: work.assignments(tagged + [personal]).merging([personal.id: "Personal"]) { a, _ in a },
                                       first: Set(work.settings.list.filter { $0.first == true }.map(\.name)))
    workColumn.update(items: tagged + [personal], today: Date())
    let order = workColumn.orderedIDs
    try check("Undated: the P1 first, then Tienda, Estudio and Ambos before other projects of the same priority",
        order.first == "tp" && Set(order.dropFirst().prefix(3)) == ["nb", "nc", "na"])
    workColumn.layoutSubtreeIfNeeded(); workColumn.displayIfNeeded()
    if let bitmap = workColumn.bitmapImageRepForCachingDisplay(in: workColumn.bounds) {
        workColumn.cacheDisplay(in: workColumn.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: root.appendingPathComponent("proyectos-producto.png"))
    }

    // Saving writes only `projects`, keeps the other keys, mode 600.
    var changed = catalog.settings
    changed.lists["todoist/Universidad 2"] = "Universidad"
    try changed.save(to: configURL)
    let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: configURL)) as? [String: Any]
    let mode = (try FileManager.default.attributesOfItem(atPath: configURL.path)[.posixPermissions] as? NSNumber)?.intValue
    if case let .loaded(reloaded) = OrganizerConfiguration.load(configURL) {
        try check("Ajustes saves only `projects` in organizer.json, keeping Notion and Todoist, mode 600", reloaded.projects == changed
            && reloaded.notion == config.notion && (saved?["todoist"] as? [String: Any])?["createProjectID"] as? String == "p1" && mode == 0o600)
    } else { try check("Ajustes saves only `projects` in organizer.json, keeping Notion and Todoist, mode 600", false) }

    // The organizer: the filter is remembered, applies to the column and dims other projects' blocks.
    let fixture = try OrganizerFixture(root.appendingPathComponent("organizer"))
    try check("Projects fixture starts", try fixture.start())
    let organizer = fixture.organizer, column = organizer.screen.column
    organizer.catalog = ProjectCatalog(settings: ProjectSettings(list: [.init(name: "Tienda"), .init(name: "Universidad"), .init(name: "Personal")]))
    organizer.render()
    try check("With projects the column shows «Todo» and each task's project", !column.filterButton.isHidden
        && column.projects.label == "Todo" && column.projects.of[fixture.taskID("t2")] == "Tienda")
    column.onFilterProjects(["Tienda"])
    let stored = try JSONDecoder().decode(OrganizerState.self, from: Data(contentsOf: fixture.directory.appendingPathComponent("organizer-state.json")))
    try check("Choosing Tienda filters the column and is remembered in organizer-state.json", organizer.projectFilter == ["Tienda"]
        && column.projects.filter == ["Tienda"] && stored.projectFilter == ["Tienda"] && organizer.projectScope == "Tienda")
    let outside = fixture.taskID("t1")
    organizer.screen.planner.onOpenTask(outside)
    try check("An exact task outside the project filter is visible without changing the saved filter",
        column.rows[outside] != nil && column.projects.filter == ["Tienda"] && organizer.screen.planner.relatedTask == outside)
    try check("Returning hides the exception and preserves the project",
        column.onReturnFromResult() && column.rows[outside] == nil && organizer.projectFilter == ["Tienda"])
    let at = Date()
    let items = [PlannerItem(id: "a", kind: .block, title: "A", start: at, end: at.addingTimeInterval(1800), taskID: fixture.taskID("t2")),
                 PlannerItem(id: "b", kind: .block, title: "B", start: at, end: at.addingTimeInterval(1800), taskID: fixture.taskID("t1")),
                 PlannerItem(id: "c", kind: .block, title: "C", start: at, end: at.addingTimeInterval(1800)),
                 PlannerItem(id: "e", kind: .event, title: "E", start: at, end: at.addingTimeInterval(1800))]
    let dimmed = organizer.dimOtherProjects(items).map(\.dimmed)
    try check("Other projects' blocks (and blocks with no task) drop to 35 %; Tienda's and events stay", dimmed == [false, true, true, false])
    column.onFilterProjects([])
    try check("«Todos los proyectos» clears the filter and nothing is dimmed", organizer.projectFilter.isEmpty && organizer.dimOtherProjects(items).allSatisfy { !$0.dimmed })

    // Ajustes · Proyectos: «Editar proyectos…» opens on the tab; a change reaches the column and the file.
    organizer.projectsFile = configURL
    column.onEditProjects()
    let panel = fixture.app.shell!.calendarPopover?.contentViewController?.view as? OrganizerSettingsPanel
    fixture.app.shell!.calendarPopover?.close()
    try check("«Editar proyectos en Ajustes…» opens Ajustes on «Proyectos»", panel?.tab == .projects && panel?.projects.isHidden == false)
    let t2 = organizer.tasks.items.first { $0.originID == "t2" }!
    let view = organizer.projectSettingsView()
    view.select("Personal")
    view.assign("todoist/Tienda", to: "Personal")
    try check("Choosing a list's project in Ajustes reassigns its tasks at once and saves organizer.json",
        organizer.catalog.project(t2) == "Personal" && column.projects.of[fixture.taskID("t2")] == "Personal"
        && (try? Data(contentsOf: configURL)).map { String(decoding: $0, as: UTF8.self).contains("\"todoist/Tienda\" : \"Personal\"") } == true)
    view.select("Tienda"); view.resetSelected()
    try check("«Restablecer automático» gives Tienda its list back", organizer.catalog.project(t2) == "Tienda")
    view.rename("Tienda", to: "La Tienda")
    try check("Renaming keeps the project's hand-made lists and the filter", organizer.catalog.settings.list.contains { $0.name == "La Tienda" }
        && view.selected == "La Tienda")
    view.newProject()
    try check("«+» adds «Proyecto nuevo» and selects it", view.selected == "Proyecto nuevo" && organizer.catalog.settings.list.count == 4)
    view.removeSelected()
    try check("«−» removes it", organizer.catalog.settings.list.count == 3)
    try check("Projects fixtures stay hidden", !fixture.window.window.isVisible)
}
