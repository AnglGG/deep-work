import AppKit
import TasksDomain
@testable import TasksUI

/// «Agrupar por proyecto» on the bandeja única: «En curso» first, only the pending tasks regrouped by project (each by
/// priority), «Más adelante» with its fold control (folded and unfolded) and «Hecho» last, as without grouping; the
/// keyboard walks every section; the filter still applies. Renders the grouped bandeja light and dark.
func groupedBandejaChecks(_ root: URL, _ checks: Checks) throws {
    let list = ["Budgy", "CutMax", "Personal", "Universidad"].map { TaskProject(name: $0) }
    let of = ["invoice": "CutMax", "mail": "CutMax", "practice": "Universidad", "essay": "Universidad", "slides": "Universidad",
              "meeting": "Budgy", "roadmap": "Budgy", "quote": "Budgy", "gestor": "Personal", "gym": "Personal", "gift": "Personal", "rust": "Personal"]
    var context = TaskColumnContext(); context.running = ["meeting"]; context.runningLabel = "bloque de 14:00 a 15:00"
    func plain(open: Bool) -> [TaskSection] {
        TaskListing.unified(items: dayItems(), today: today, calendar: calendar, context: context, laterOpen: open, first: { _ in false }).sections
    }
    let pendingTitles = ["Budgy · 1", "CutMax · 1", "Personal · 2", "Universidad · 2", "Sin proyecto · 1"]
    let pendingIDs = [["roadmap"], ["invoice"], ["gestor", "gift"], ["essay", "practice"], ["article"]]

    for dark in [false, true] {
        let look = dark ? "dark" : "light"
        let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 320, height: 1180), today: today, calendar: calendar)
        column.unified = true; column.heading = "Tareas"
        let window = host(column)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        column.projects = TaskProjects(list: list, of: of, grouped: true)
        column.update(items: dayItems(), today: today, context: context)
        column.layoutSubtreeIfNeeded()

        // Folded.
        let ungrouped = plain(open: false)
        let folded = column.listing.sections
        try checks.check("\(look): grouped bandeja keeps «En curso» first, regroups only P1–P3 and Sin prioridad by project, «Más adelante ▸» and «Hecho» last (\(folded.map { $0.title ?? "" }))",
            ungrouped.map(\.title) == ["En curso · bloque de 14:00 a 15:00", "P1 · 1", "P2 · 1", "P3 · 1", "Sin prioridad · 4", "Más adelante · 5 ▸", "Hecho · 1"]
            && folded.map(\.title) == ["En curso · bloque de 14:00 a 15:00"] + pendingTitles + ["Más adelante · 5 ▸", "Hecho · 1"]
            && folded.first == ungrouped.first && Array(folded.suffix(2)) == Array(ungrouped.suffix(2))
            && Array(folded.dropFirst().prefix(5)).map(ids) == pendingIDs
            && Array(folded.dropFirst().prefix(5)).map { $0.project?.name } == ["Budgy", "CutMax", "Personal", "Universidad", nil])
        try checks.check("\(look): a project section lists its tasks by priority, then the bandeja's order (Universidad: P1 essay before practice)",
            folded.first { $0.project?.name == "Universidad" }.map(ids) == ["essay", "practice"])
        let later = column.laterToggle
        let lastPending = column.rows["article"]!.frame, done = column.rows["mail"]!.frame
        try checks.check("\(look): folded «Más adelante» keeps its fold control between the projects and «Hecho»",
            !later.isHidden && later.superview === column.document && later.frame.minY >= lastPending.maxY && later.frame.maxY <= done.minY
            && later.accessibilityLabel() == "Más adelante · 5, plegado"
            && folded.first(where: TaskListing.isLater)?.items.isEmpty == true)
        // Under its own project's header a row repeats neither the name nor the logo; «En curso» (no header) keeps both.
        let headedIDs = pendingIDs.prefix(4).flatMap { $0 }
        let headedMeta = headedIDs.map { id in "\(id): \(column.rows[id]?.meta ?? []) \(column.rows[id]?.project?.name ?? "-")" }
        try checks.check("\(look): under a project header the rows drop its name and logo, keeping origin and day (\(headedMeta))",
            headedIDs.allSatisfy { id in column.rows[id].map { $0.project == nil && !$0.meta.contains(of[id]!) && $0.metaIndent == 13 } ?? false }
            && column.rows["roadmap"]!.meta == ["Notion Budgy", "sin hora"] && column.rows["gestor"]!.meta.first == "Todoist"
            && column.rows["essay"]!.meta.first == "Todoist" && column.rows["practice"]!.meta.first == "Notion")
        try checks.check("\(look): VoiceOver, which does not read the header on a row, still says its project (\(column.rows["roadmap"]!.accessibilityLabel() ?? ""))",
            column.rows["roadmap"]!.accessibilityLabel()?.hasPrefix("Actualizar roadmap del trimestre. Budgy, Notion Budgy, sin hora") == true
            && column.rows["meeting"]!.accessibilityLabel()?.hasPrefix("Preparar reunión de producto. Budgy, Notion Budgy") == true)
        try checks.check("\(look): a row without its project's header keeps the logo and the name («En curso»: Budgy · Notion Budgy)",
            column.rows["meeting"]!.project?.name == "Budgy" && column.rows["meeting"]!.meta.prefix(2) == ["Budgy", "Notion Budgy"])
        if !dark { try snapshot(column, root.appendingPathComponent("tasks-grouped-light.png")) }
        else { try snapshot(column, root.appendingPathComponent("tasks-grouped-dark.png")) }

        // Unfolded through its control, still grouped (taller, so the render shows every row).
        window.setContentSize(NSSize(width: 320, height: 1700))
        later.handler()
        column.layoutSubtreeIfNeeded()
        let opened = column.listing.sections, ungroupedOpen = plain(open: true)
        let laterIDs = ungroupedOpen.first(where: TaskListing.isLater).map(ids) ?? []
        try checks.check("\(look): its control unfolds «Más adelante ▾» in place, with the same rows as ungrouped, and the projects stay grouped",
            column.laterOpen && opened.map(\.title) == ["En curso · bloque de 14:00 a 15:00"] + pendingTitles + ["Más adelante · 5 ▾", "Hecho · 1"]
            && Array(opened.suffix(2)) == Array(ungroupedOpen.suffix(2)) && Set(laterIDs) == ["slides", "later", "quote", "rust", "gym"]
            && laterIDs.allSatisfy { id in column.rows[id].map { $0.frame.minY >= later.frame.maxY && $0.frame.maxY <= column.rows["mail"]!.frame.minY } ?? false }
            && !later.isHidden && later.accessibilityLabel() == "Más adelante · 5, desplegado")
        try snapshot(column, root.appendingPathComponent("tasks-grouped-unfolded-\(look).png"))
        let ordered = column.orderedRows
        try checks.check("\(look): grouped rows stay inside the column without overlapping",
            zip(ordered, ordered.dropFirst()).allSatisfy { $0.frame.maxY <= $1.frame.minY }
            && ordered.allSatisfy { $0.frame.minX >= 0 && $0.frame.maxX <= column.bounds.width })

        // ↓ walks «En curso» → each project → «Más adelante» → «Hecho»; ↑ comes back across the same boundaries.
        let walk = ["meeting"] + pendingIDs.flatMap { $0 } + laterIDs + ["mail"]
        window.makeFirstResponder(column.rows["meeting"]!)
        var down: [String] = [(window.firstResponder as? TaskRowView)?.item.id ?? "?"]
        for _ in walk.dropFirst() {
            key(window.firstResponder as! NSView, 125, "\u{F701}")
            down.append((window.firstResponder as? TaskRowView)?.item.id ?? "?")
        }
        key(window.firstResponder as! NSView, 125, "\u{F701}")
        let stays = (window.firstResponder as? TaskRowView)?.item.id
        var up: [String] = []
        for _ in walk.dropFirst() {
            key(window.firstResponder as! NSView, 126, "\u{F700}")
            up.append((window.firstResponder as? TaskRowView)?.item.id ?? "?")
        }
        try checks.check("\(look): ↓ and ↑ cross every grouped section in the bandeja's order (\(down.joined(separator: " ")))",
            down == walk && stays == "mail" && up == Array(walk.reversed().dropFirst()))

        // Fold again: the control stays and the folded rows leave.
        later.handler()
        try checks.check("\(look): folding again hides those rows and keeps the control",
            !column.laterOpen && laterIDs.allSatisfy { column.rows[$0] == nil } && !later.isHidden
            && column.listing.sections.map(\.title) == folded.map(\.title))

        // The filter still applies before grouping: only the chosen projects, «En curso» and «Más adelante» included.
        later.handler()
        column.projects.filter = ["Budgy", "Personal"]
        let filtered = column.listing.sections
        try checks.check("\(look): with a filter the grouped bandeja shows only those projects, still framed by «En curso» and «Más adelante»",
            filtered.map(\.title) == ["En curso · bloque de 14:00 a 15:00", "Budgy · 1", "Personal · 2", "Más adelante · 3 ▾"]
            && filtered.flatMap(ids).allSatisfy { ["Budgy", "Personal"].contains(of[$0] ?? "") }
            && column.document.hiddenNote != nil && !column.showAll.isHidden)
        column.projects.filter = []
        column.projects.grouped = false
        try checks.check("\(look): ungrouping returns the plain bandeja", column.listing.sections == plain(open: true))
        try checks.check("\(look): ungrouped, each row names its project again with its logo",
            column.rows["roadmap"]!.project?.name == "Budgy" && column.rows["roadmap"]!.meta.prefix(2) == ["Budgy", "Notion Budgy"]
            && column.rows["gestor"]!.project?.name == "Personal" && column.rows["gestor"]!.meta.first == "Personal")
        try checks.check("\(look): grouped fixture stays hidden", !window.isVisible && !NSApp.isActive)
        window.close()
    }
}

/// Locating a task in the bandeja única only scrolls to it, focuses and marks it: the composition's old `select(tab)`
/// changes no hidden tab, so «+ Añadir tarea» keeps creating for today (and says so) whatever was located before.
/// Renders the grouped bandeja after locating a task of tomorrow, with the field open, light and dark.
func unifiedLocateChecks(_ root: URL, _ checks: Checks) throws {
    let list = ["Budgy", "CutMax", "Personal", "Universidad"].map { TaskProject(name: $0) }
    let of = ["invoice": "CutMax", "mail": "CutMax", "practice": "Universidad", "essay": "Universidad", "slides": "Universidad",
              "meeting": "Budgy", "roadmap": "Budgy", "quote": "Budgy", "gestor": "Personal", "gym": "Personal", "gift": "Personal", "rust": "Personal"]
    let todayDue = TaskDue(date: "2026-11-09")
    for dark in [false, true] {
        let look = dark ? "dark" : "light"
        let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 320, height: 1320), today: today, calendar: calendar)
        column.unified = true; column.heading = "Tareas"; column.createIn = "Todoist"
        var created: [(String, TaskDue?)] = [], tabs: [TaskTab] = [], focused: [String?] = []
        column.onCreate = { created.append(($0, $1)) }
        column.onSelectTab = { tabs.append($0) }
        column.onFocusTask = { focused.append($0) }
        let window = host(column)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        column.projects = TaskProjects(list: list, of: of, grouped: true)
        column.update(items: dayItems(), today: today)
        column.layoutSubtreeIfNeeded()
        let before = column.listing.sections.map(\.title)

        // What the composition does for a search result of tomorrow (OrganizerCapture.locateTask): select(.later), reveal.
        column.select(.later)
        let revealed = column.reveal("slides")
        column.layoutSubtreeIfNeeded()
        let sections = column.listing.sections
        try checks.check("\(look): locating a task of tomorrow changes no tab: no tab reported, the bandeja stays as it was plus the result on top",
            revealed && column.tab == .now && tabs.isEmpty && column.tabButtons.values.allSatisfy(\.isHidden)
            && sections.first?.title == "Resultado · Esc para volver" && sections.first.map(ids) == ["slides"]
            && Array(sections.dropFirst()).map(\.title) == before)
        try checks.check("\(look): the located row is focused and scrolled into view, reported once",
            window.firstResponder === column.rows["slides"] && focused.last == "slides"
            && column.rows["slides"]!.frame.minY >= column.position && column.rows["slides"]!.frame.maxY <= column.position + column.scroll.contentSize.height)
        try checks.check("\(look): the located row, outside its project header, keeps its logo and project name",
            column.rows["slides"]!.project?.name == "Universidad" && column.rows["slides"]!.meta.first == "Universidad")

        column.beginAdding()
        try checks.check("\(look): after locating it «+ Añadir tarea» still gives today, and its hint says so",
            column.createDue == todayDue && column.addRow.defaultDay == "hoy" && column.addRow.isOpen)
        type(column.addRow.field!, "Llamar a la gestoría")
        column.addRow.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        try snapshot(column, root.appendingPathComponent("tasks-grouped-located-add-\(look).png"))
        command(column.addRow.field!, #selector(NSResponder.insertNewline(_:)))
        try checks.check("\(look): Intro creates it for today, not for the located task's day",
            created.last?.0 == "Llamar a la gestoría" && created.last?.1 == todayDue)
        type(column.addRow.field!, "Revisar contrato viernes")
        column.addRow.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        try checks.check("\(look): a written date still wins and the hint shows it instead of «hoy»",
            column.createPreview("Revisar contrato viernes") == "13 nov" && column.createPreview("Comprar pan") == nil)
        command(column.addRow.field!, #selector(NSResponder.insertNewline(_:)))
        try checks.check("\(look): …and creates for that day", created.last?.1 == TaskDue(date: "2026-11-13"))
        command(column.addRow.field!, #selector(NSResponder.cancelOperation(_:)))

        // An undated task (the composition selects .inbox) and the way back (clearResult + select(saved tab)).
        column.select(.inbox)
        let undated = column.reveal("gift")
        column.beginAdding(); type(column.addRow.field!, "Comprar pilas")
        command(column.addRow.field!, #selector(NSResponder.insertNewline(_:)))
        try checks.check("\(look): locating an undated task keeps today too, and moves the mark to it",
            undated && column.tab == .now && created.last?.1 == todayDue && tabs.isEmpty
            && column.listing.sections.first?.title != "Resultado · Esc para volver"
            && !column.listing.sections.flatMap(ids).contains("slides") && column.rows["gift"] != nil)
        command(column.addRow.field!, #selector(NSResponder.cancelOperation(_:)))
        column.clearResult(); column.select(.now)
        try checks.check("\(look): coming back from the search leaves the plain grouped bandeja and no tab",
            column.listing.sections.map(\.title) == before && column.tab == .now && tabs.isEmpty && focused.last == .some(nil))
        try checks.check("\(look): locate fixture stays hidden", !window.isVisible && !NSApp.isActive)
        window.close()
    }

    // With tabs (not unified) selecting still works as before: Todavía no creates for tomorrow.
    let tabbed = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 320, height: 760), today: today, calendar: calendar)
    tabbed.update(items: dayItems(), today: today)
    tabbed.select(.later)
    try checks.check("With tabs, selecting Todavía no still changes the tab and its day (tomorrow), without the «para hoy» hint",
        tabbed.tab == .later && tabbed.createDue == TaskDue(date: "2026-11-10") && tabbed.addRow.defaultDay == nil)
}
