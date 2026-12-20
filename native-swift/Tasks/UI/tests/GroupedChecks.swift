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
        try checks.check("\(look): grouped fixture stays hidden", !window.isVisible && !NSApp.isActive)
        window.close()
    }
}
