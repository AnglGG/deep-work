import AppKit
@testable import DesktopComposition
import TasksDomain
@testable import TasksUI
@testable import AppShell

/// Gestor's day list (`propuestas/dia-*.json`): strict decoding, the folder rules and the «Hoy» section of the column.
/// Temporary folders only; the fixture clock is Saturday 14:00.
@MainActor func organizerTodayChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try decodeChecks(root.appendingPathComponent("decode"), check)
    try columnChecks(root.appendingPathComponent("column"), check)
}

/// A day file as Gestor writes it; `extra` adds top-level keys, `items` replaces the list.
func gestorDayJSON(_ day: String, items: [[String: Any]], revision: Int = 3, extra: [String: Any] = [:]) -> Data {
    var object: [String: Any] = ["schema": "deep-work.day/1", "day": day, "revision": revision, "generatedAt": "2026-11-14T07:30:00+01:00", "items": items]
    for (key, value) in extra { object[key] = value }
    return try! JSONSerialization.data(withJSONObject: object)
}

func gestorItem(_ id: String, _ title: String, origin: String = "todoist", workspace: String? = nil, minutes: Int? = nil) -> [String: Any] {
    var task: [String: Any] = ["origin": origin, "originID": id]
    task["workspace"] = workspace
    var item: [String: Any] = ["task": task, "title": title]
    item["estimateMinutes"] = minutes
    return item
}

/// Writes `data` as `<folder>/propuestas/dia-<day>.json`.
func writeGestorDay(_ folder: URL, _ day: String, _ data: Data) throws {
    let propuestas = folder.appendingPathComponent("propuestas")
    try FileManager.default.createDirectory(at: propuestas, withIntermediateDirectories: true)
    try data.write(to: propuestas.appendingPathComponent("dia-\(day).json"))
}

@MainActor private func decodeChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let day = "2026-11-14"
    func decodes(_ data: Data, day expected: String = day) -> GestorDay? { try? GestorDay.decode(data, day: expected) }
    let valid = decodes(gestorDayJSON(day, items: [
        gestorItem("t3", "Llamar al gestor", minutes: 30),
        gestorItem("a1b2c3d4-0000-1111-2222-333344445555", "Memoria", origin: "notion", workspace: "personal"),
        gestorItem("t3", "Llamar al gestor otra vez", minutes: 10),
        gestorItem("t9", "  Con espacios  ", minutes: 720),
    ]))
    try check("A valid day list keeps its order, trims titles, keeps the first copy of a repeated task and an estimate of 720",
        valid?.revision == 3 && valid?.items.map(\.task.originID) == ["t3", "a1b2c3d4-0000-1111-2222-333344445555", "t9"]
            && valid?.items[0].estimateMinutes == 30 && valid?.items[1].estimateMinutes == nil && valid?.items[1].task.workspace == "personal"
            && valid?.items[2].title == "Con espacios" && valid?.items[2].estimateMinutes == 720)
    try check("A key the schema does not have is refused, at the top and inside an item",
        decodes(gestorDayJSON(day, items: [], extra: ["notes": "x"])) == nil
            && decodes(gestorDayJSON(day, items: [gestorItem("t1", "A").merging(["why": "x"]) { a, _ in a }])) == nil)
    try check("A list of another day is refused", decodes(gestorDayJSON("2026-11-13", items: [])) == nil)
    try check("More than 60 tasks are refused; 60 are not",
        decodes(gestorDayJSON(day, items: (0...60).map { gestorItem("t\($0)", "T\($0)") })) == nil
            && decodes(gestorDayJSON(day, items: (0..<60).map { gestorItem("t\($0)", "T\($0)") }))?.items.count == 60)
    try check("An estimate outside 1…720 minutes, or not whole, is refused",
        decodes(gestorDayJSON(day, items: [gestorItem("t1", "A", minutes: 0)])) == nil
            && decodes(gestorDayJSON(day, items: [gestorItem("t1", "A", minutes: 721)])) == nil
            && decodes(gestorDayJSON(day, items: [["task": ["origin": "todoist", "originID": "t1"], "title": "A", "estimateMinutes": 1.5]])) == nil)
    try check("Wrong schema, a time without offset, an empty or control-character title and an unknown origin are refused",
        decodes(gestorDayJSON(day, items: [], extra: ["schema": "deep-work.day/2"])) == nil
            && decodes(gestorDayJSON(day, items: [], extra: ["generatedAt": "2026-11-14T07:30:00"])) == nil
            && decodes(gestorDayJSON(day, items: [gestorItem("t1", "   ")])) == nil
            && decodes(gestorDayJSON(day, items: [gestorItem("t1", "A\u{7}B")])) == nil
            && decodes(gestorDayJSON(day, items: [gestorItem("t1", "A", origin: "jira")])) == nil
            && decodes(gestorDayJSON(day, items: [gestorItem("t1", "A", workspace: "x")])) == nil)
    let padded = gestorDayJSON(day, items: [gestorItem("t1", String(repeating: "a", count: 150))], extra: [:])
    var big = padded; big.append(Data(repeating: 0x20, count: GestorDay.maxBytes))
    try check("A file over 256 KB is refused", decodes(big) == nil && decodes(padded) != nil)

    // The folder: only the exact file, never through a symbolic link, never too big.
    let folder = GestorFolder(root: root.appendingPathComponent("omb"))
    try check("Without the folder there is no list", folder.list(day: day) == nil)
    try FileManager.default.createDirectory(at: folder.root.appendingPathComponent("propuestas"), withIntermediateDirectories: true)
    try gestorDayJSON(day, items: [gestorItem("t1", "A")]).write(to: folder.root.appendingPathComponent("propuestas/plan-\(day).json"))
    try check("The old plan-*.json is ignored", folder.list(day: day) == nil)
    let elsewhere = root.appendingPathComponent("elsewhere.json")
    try gestorDayJSON(day, items: [gestorItem("t1", "A")]).write(to: elsewhere)
    try FileManager.default.createSymbolicLink(at: folder.root.appendingPathComponent("propuestas/dia-\(day).json"), withDestinationURL: elsewhere)
    try check("A symbolic link in place of the file is refused", folder.read(day: day) == .refused("dia-\(day).json no es un archivo normal"))
    try FileManager.default.removeItem(at: folder.root.appendingPathComponent("propuestas/dia-\(day).json"))
    try big.write(to: folder.root.appendingPathComponent("propuestas/dia-\(day).json"))
    try check("A file over 256 KB is refused before reading it", folder.read(day: day) == .refused("dia-\(day).json es demasiado grande"))
    try writeGestorDay(folder.root, day, gestorDayJSON(day, items: [gestorItem("t1", "A")]))
    try check("The exact dia-<day>.json is read", (try? folder.list(day: day)?.get())?.items.count == 1)
    let linked = GestorFolder(root: root.appendingPathComponent("linked"))
    try FileManager.default.createDirectory(at: linked.root, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: linked.root.appendingPathComponent("propuestas"), withDestinationURL: folder.root.appendingPathComponent("propuestas"))
    let earlier = GestorFolder(root: root.appendingPathComponent("earlier"))
    try writeGestorDay(earlier.root, "2026-11-10", gestorDayJSON("2026-11-10", items: [gestorItem("t1", "A")]))
    try writeGestorDay(earlier.root, "2026-11-12", gestorDayJSON("2026-11-12", items: [gestorItem("t2", "B")]))
    try writeGestorDay(earlier.root, "2026-11-13", Data("{}".utf8))
    let back = ["2026-11-13", "2026-11-12", "2026-11-11", "2026-11-10"]
    try check("Without the day's list the newest valid earlier one is read; an invalid earlier one is skipped",
        (try? earlier.latest(day: "2026-11-14", before: back)?.get())?.day == "2026-11-12"
            && earlier.latest(day: "2026-11-14", before: ["2026-11-11"]) == nil)
    try writeGestorDay(earlier.root, "2026-11-14", Data("{}".utf8))
    try check("An invalid list of the day is reported, not replaced by an earlier one",
        { if case .failure? = earlier.latest(day: "2026-11-14", before: back) { return true }; return false }())
    try check("A propuestas/ that is a symbolic link is refused", folder.list(day: day) != nil && { if case .refused = linked.read(day: day) { return true }; return false }())
}

@MainActor private func columnChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    let organizer = fixture.organizer, column = organizer.screen.column
    let plan = root.appendingPathComponent("omb"), day = OrganizerFixture.day(fixture.today)
    organizer.services.planFolder = plan
    _ = try fixture.start()
    let t1 = fixture.taskID("t1"), t2 = fixture.taskID("t2"), t3 = fixture.taskID("t3"), t5 = fixture.taskID("t5")
    try check("Without a list the column is as before", column.listing.sections.first?.title != "Hoy" && organizer.gestorToday == nil)

    func refresh() { Task { await organizer.refresh() }; spin { organizer.refreshing }; spin { !organizer.refreshing } }
    try writeGestorDay(plan, day, gestorDayJSON(day, items: [
        gestorItem("t3", "Llamar al gestor"), gestorItem("t5", "Ideas para el blog", minutes: 45), gestorItem("t1", "Práctica 4", minutes: 90),
        gestorItem("zz", "Tarea que no está cargada", minutes: 20), gestorItem("t2", "Revisar presupuesto"),
    ]))
    refresh()
    let missing = "gestor:todoist::zz"
    func hoy() -> [String] { column.listing.sections.prefix { TaskListing.isToday($0) }.flatMap(\.items).map(\.id) }
    try check("«Hoy» goes first, split by priority and in the list's order inside each part, with a not loaded task as a placeholder",
        column.listing.sections.prefix(2).map(\.title) == ["Hoy · P2", "Hoy · Sin prioridad"] && hoy() == [t2, t3, t5, t1, missing])
    let hoyItems = column.listing.sections.prefix { TaskListing.isToday($0) }.flatMap(\.items)
    let all = column.listing.sections.flatMap(\.items).map(\.id)
    try check("The list's tasks are not repeated in the other sections (overdue nor inbox)", all.count == Set(all).count)
    try check("A Hoy row shows the list's estimate, else the task's",
        hoyItems.first { $0.id == t1 }?.estimateMinutes == 90 && hoyItems.first { $0.id == t3 }?.estimateMinutes == 30)
    let placeholder = column.rows[missing]
    try check("The task that is not loaded is dimmed: no checkbox, no play, not editable",
        placeholder?.placeholder == true && placeholder?.actions.isEmpty == true && placeholder?.showsPlay == false
            && column.rows[t3]?.placeholder == false)
    let pending = 30 + 45 + 90 + 20 + 30
    let load = TaskText.load(column.context.capacities[.now]!)
    try check("The capacity reads «X en Hoy · Y libres» with X the pending estimates of the list",
        column.context.capacities[.now]?.todayMinutes == pending && load.left == TaskText.duration(pending, zero: true) + " en Hoy")

    organizer.complete(t1)
    spin { fixture.source.items["t1"]?.completed == true }
    spin { organizer.render(); return organizer.tasks.item(id: t1)?.completed == true && hoy().count == 4 }
    try check("A done task of the list leaves «Hoy» for «Hecho» and stops counting",
        hoy() == [t2, t3, t5, missing]
            && column.listing.sections.contains { ($0.title ?? "").hasPrefix("Hecho") && $0.items.contains { $0.id == t1 } }
            && column.context.capacities[.now]?.todayMinutes == pending - 90)

    try writeGestorDay(plan, day, gestorDayJSON(day, items: [gestorItem("t1", "A")], extra: ["extra": true]))
    refresh()
    try check("An invalid file shows no section and is noted only in the sync detail",
        organizer.gestorToday == nil && column.listing.sections.first?.title != "Hoy" && !organizer.screen.notice.title.contains("Gestor")
            && organizer.screen.detail.contains("Gestor: lista de hoy no válida: campo no admitido en lista: extra"))

    // A new day before Gestor's list: the last list stays, without its done tasks nor placeholders.
    let yesterday = OrganizerFixture.day(fixture.today, -1)
    try FileManager.default.removeItem(at: plan.appendingPathComponent("propuestas/dia-\(day).json"))
    try writeGestorDay(plan, yesterday, gestorDayJSON(yesterday, items: [
        gestorItem("t3", "Llamar al gestor"), gestorItem("t1", "Práctica 4"), gestorItem("zz", "Tarea que no está cargada"), gestorItem("t2", "Revisar presupuesto"),
    ]))
    refresh()
    try check("Without today's list the last one keeps «Hoy» by priority, without done tasks nor placeholders",
        organizer.gestorToday?.day == yesterday && column.listing.sections.prefix(2).map(\.title) == ["Hoy · P2", "Hoy · Sin prioridad"]
            && hoy() == [t2, t3] && column.rows[missing] == nil
            && organizer.screen.detail.contains("Gestor: sin lista de hoy; sigue la del \(yesterday)"))
    try writeGestorDay(plan, day, gestorDayJSON(day, items: [gestorItem("t5", "Ideas para el blog")]))
    refresh()
    try check("Today's list replaces the carried one as soon as it arrives",
        organizer.gestorToday?.day == day && hoy() == [t5] && !organizer.screen.detail.contains("sigue la del"))
    organizer.stop()
}
