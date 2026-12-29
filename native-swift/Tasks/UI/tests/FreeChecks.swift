import AppKit
import TasksDomain
@testable import TasksUI

private func nobodys(_ id: String, _ title: String, priority: Int = 4, backlog: Bool = false) -> TaskItem {
    var item = task(id, title, bazar, project: id.hasPrefix("t") ? "Tienda" : "Bazar", priority: priority, labels: backlog ? [TaskLabels.someday] : [])
    item.claim = .free; item.status = backlog ? "Backlog" : "Por hacer"; item.url = "https://example.com/" + id; return item
}
private let free = [
    nobodys("f1", "Investigar si podemos abrir la tienda en otro país con el mismo proveedor de siempre", priority: 1), nobodys("t2", "Preparar las fotos", priority: 1),
    nobodys("f3", "Ordenar el almacén", priority: 2), nobodys("t4", "Etiquetas nuevas", priority: 2), nobodys("t5", "Rediseñar el escaparate", priority: 3, backlog: true),
    nobodys("f6", "Probar otra pasarela", priority: 1, backlog: true),
]

/// «Sin asignar»: nobody's tasks beside his, never among them.
func freeChecks(_ root: URL, _ checks: Checks) throws {
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 320, height: 640), today: today, calendar: calendar)
    column.heading = "Lunes 9"; column.subheading = "noviembre"
    var projects = projectOf; for item in free { projects[item.id] = item.project }
    column.projects = TaskProjects(list: projectList, of: projects)
    var taken: [String] = [], opened: [String] = [], done: [String] = []
    column.onTake = { taken.append($0) }; column.onOpen = { opened.append($0) }; column.onComplete = { done.append($0) }
    let window = host(column); window.appearance = NSAppearance(named: .darkAqua)
    let his = [task("gestor", "Llamar al gestor", project: "Personal", due: "2026-11-09"), task("mail", "Responder correos", project: "Tienda", priority: 2)]
    func show(_ items: [TaskItem], _ free: [TaskItem]) { column.update(items: .read(items), today: today, free: free); column.layoutSubtreeIfNeeded() }

    show(his, [])
    try checks.check("free: with no shared board there is no sign of it", column.freeSwitch.isHidden && Set(column.rows.keys) == ["gestor", "mail"])
    show(his, free)
    try checks.check("free: his list is only his, and its foot says how many wait to be done, not the Backlog",
                     Set(column.rows.keys) == ["gestor", "mail"] && !column.freeSwitch.isHidden && column.freeSwitch.count == 4 && column.scroll.frame.maxY <= column.freeSwitch.frame.minY)
    try snapshot(column, root.appendingPathComponent("free-1-mias.png"))

    column.freeSwitch.performClick(nil); column.layoutSubtreeIfNeeded()
    try checks.check("free: opened, nobody's by priority with the Backlog folded, and the way back to his",
                     column.showsFree && column.orderedIDs == ["f1", "t2", "f3", "t4"] && column.freeSwitch.back && column.freeSwitch.count == 2
                     && column.listing.sections.compactMap(\.title) == ["P1", "P2", "Backlog · 2 ▸"])
    try snapshot(column, root.appendingPathComponent("free-2-sin-asignar.png"))
    let row = column.rows["f1"]!
    try checks.check("free: a row has no circle to complete, its whole title and «Asignarme»", row.checkbox.isHidden && row.titleLines.count == 3 && row.takeButton?.title == "Asignarme" && row.dateButton.isHidden)
    row.toggleComplete(); row.start()
    try checks.check("free: nothing marks it done", done.isEmpty)
    window.makeFirstResponder(row); row.takeButton!.performClick(nil)
    try checks.check("free: «Asignarme» asks for that one, once", taken == ["f1"])
    show(his + [{ var mine = free[0]; mine.claim = nil; return mine }()], Array(free.dropFirst()))
    try checks.check("free: taken, it is his and no longer there", column.orderedIDs == ["t2", "f3", "t4"] && column.freeSwitch.count == 3)

    column.parkedToggle.performClick(nil); column.layoutSubtreeIfNeeded()
    try checks.check("free: the Backlog opens under it", column.orderedIDs == ["t2", "f3", "t4", "f6", "t5"])
    column.showDetail("f6")
    try checks.check("free: its card only offers to take it or to open it there", column.detail?.checkbox == nil && column.detail?.edit.superview == nil && column.detail?.delete.superview == nil
                     && column.detail?.start?.title == "Asignarme" && column.detail?.whenText == "Backlog" && column.detail?.detailsText == "Prioridad 1")
    if let card = column.detail { try snapshot(card, root.appendingPathComponent("free-3-ficha.png")) }
    column.detail?.start?.performClick(nil); column.detail?.open?.performClick(nil)
    try checks.check("free: and does it from the card, that closes", taken == ["f1", "f6"] && column.detail == nil)
    column.projects.filter = ["Tienda"]
    try checks.check("free: the project filter also rules here", column.orderedIDs == ["t2", "t4", "t5"])
    column.projects.filter = []

    column.composing = TaskBlockComposition(start: today, end: today.addingTimeInterval(3600), limit: today.addingTimeInterval(7200))
    try checks.check("free: a block is made of his tasks", !column.showsFree && column.freeSwitch.isHidden && !column.orderedIDs.contains("t2"))
    column.composing = nil

    show([], free)
    try checks.check("free: with nothing of his left, his list offers the first three, never the Backlog", column.orderedIDs == ["f1", "t2", "f3"] && column.document.said?.title == "No te queda nada" && column.document.empty == nil)
    try snapshot(column, root.appendingPathComponent("free-4-nada-mio.png"))
    show([], free.filter { TaskListing.inBacklog($0) })
    try checks.check("free: with only the Backlog there is nothing to offer", column.orderedIDs.isEmpty && column.document.said == nil && column.document.empty != nil)
    column.showsFree = true; column.layoutSubtreeIfNeeded()
    try checks.check("free: and there it says that all has somebody", column.document.said?.title == "Todo tiene responsable" && column.listing.sections.contains { $0.title?.hasPrefix("Backlog · 2") == true })
    column.cancelOperation(nil)
    try checks.check("free: esc goes back to his", !column.showsFree)
    column.update(items: TaskList([], missing: .unknown), today: today, free: free)
    try checks.check("free: while his are not known, nothing is offered in their place", column.document.said == nil)
}
