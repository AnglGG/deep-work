import CalendarDomain
import Foundation
import PlannerUI
import TasksDomain

/// «Sin asignar»: the tasks of the shared boards that nobody has, and taking one. They are not his until he does, so nothing else
/// in the app knows of them (`OrganizerTasks.free`).
extension DesktopOrganizer {
    func connectFree() {
        let column = screen.column
        column.onTake = { [weak self] id in self?.coalescingRenders { self?.takeTask(id) } }
        column.onShowFree = { [weak self] in self?.screen.needsLayout = true }
    }

    /// His from this moment: in his list at once, and its board is asked first whether somebody else took it meanwhile. `start`: with an
    /// hour of its own there, as dropped on the day; one «Deshacer» takes both back.
    func takeTask(_ id: String, at start: Date? = nil) {
        guard let item = tasks.freeItem(id: id) else { return }
        let unit = TaskWriteUnit(title: item.title, writes: [TaskWrite(.take, taskID: id)])
        // Out of the Backlog, as its board calls where it goes.
        let opened = item.labels.contains(TaskLabels.someday) ? source(item.origin)?.openStatus(item.origin).map { ", en «\($0)»" } ?? "" : ""
        let notice = "Asignada a ti" + opened + "."
        guard let start, canPlan else {
            write(unit, notice: notice) { [weak self] in self?.taken(item, $0) }
            render(); return
        }
        write(unit, notice: notice, after: { [weak self] in self?.taken(item, $0, placed: true) }, offer: false)
        let from = dropStart(start), end = dropEnd(from), clock = calendar.dateComponents([.hour, .minute], from: from)
        var fields = CalendarEvent(calendarID: runtime.calendar.settings.destination, title: BlockName.automatic([(item.title, catalog.project(item) ?? item.project)]), start: CalendarDates.text(from), end: CalendarDates.text(end))
        fields.url = OrganizerPlan.blockURL(taskID: id)
        let said = String(format: "Asignada a ti, a la%@ %d:%02d.", clock.hour == 1 ? "" : "s", clock.hour ?? 0, clock.minute ?? 0)
        let back: () -> Void = { [weak self] in self?.undoUnit(unit.id) {} }
        // Google refused the hour: it is his all the same.
        if !createNow(fields, kind: "deep", notice: said, tasks: [id], undone: back) { offerUndo(notice, action: back) }
        render()
    }

    /// What its board said. Queued with no connection it goes later, and a refusal then is told by `tellRefusals`.
    private func taken(_ item: TaskItem, _ unit: TaskWriteUnit?, placed: Bool = false) {
        guard let unit, !Self.reached(unit), !unit.writes.allSatisfy(OrganizerSync.asAsked),
              let reason = Self.refusal(unit, source: OrganizerText.source(item)) else { return }
        tasks.heard(unit.id)
        shell?.notify("\(Self.quoted(item.title)): \(reason.prefix(1).lowercased() + reason.dropFirst())." + (placed ? " Su bloque sigue en el calendario." : ""))
        render()
    }

    /// What the page of one that waits to be done says, for the phone, that cannot ask Notion: read once for each version of it, a few at a
    /// time, and only of those; the Backlog's are many and are opened in their board.
    func aboutFree(_ item: TaskItem) -> String? { freeNotes[item.id].flatMap { $0.version == item.version ? $0.text : nil } }
    func readFreeNotes() {
        let ids = Set(tasks.free.map(\.id)); freeNotes = freeNotes.filter { ids.contains($0.key) }
        guard !readingFreeNotes, sync != nil, tasks.refreshedAt != nil else { return }
        let new = tasks.free.filter { !$0.labels.contains(TaskLabels.someday) && freeNotes[$0.id]?.version != $0.version }.prefix(Self.freeNotesAtOnce)
        guard !new.isEmpty else { return }
        readingFreeNotes = true
        Task { [weak self] in
            for item in new {
                guard let self else { return }
                let text = await tasks.notes(item)
                freeNotes[item.id] = (item.version, text.map { $0.count > Self.freeNotesLength ? $0.prefix(Self.freeNotesLength) + "…" : $0 })
            }
            guard let self else { return }
            readingFreeNotes = false; sync?.changed()
        }
    }
    private static let freeNotesAtOnce = 10, freeNotesLength = 600
}
