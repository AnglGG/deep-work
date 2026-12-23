import Foundation
import CalendarDomain
import Sessions
import PlannerUI

/// «Lo hice»: a past block with nothing measured is registered as worked at its planned hours, by the same manual work of
/// Historial (`source` "manual", said as «a mano» wherever it shows) and tied to the block. One «Deshacer» removes it.
extension DesktopOrganizer {
    func claimBlock(_ id: String) {
        guard let event = event(id), let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), end <= now() else { return }
        // Only the time no session already took.
        let parts = freeParts(start, end)
        guard !parts.isEmpty else { shell?.notify("Ese tramo ya está en otra sesión."); return }
        let kind = runtime.calendar.workKind(event) == "shallow" ? "shallow" : "deep", title = Self.blockName(event, tasks)
        var receipts: [HistoryReceipt] = []
        do {
            for (index, part) in parts.enumerated() {
                receipts.append(try runtime.history.register(ManualWork(id: UUID().uuidString, start: CalendarDates.text(part.start), end: CalendarDates.text(part.end),
                    kind: kind, objective: String(title.prefix(180)), elapsedMs: part.duration * 1000, calendar: try CalendarController.plan(event, separate: index > 0))))
            }
        } catch {
            for receipt in receipts.reversed() { _ = try? runtime.history.undo(receipt) }
            shell?.notify(error.localizedDescription); render(); return
        }
        for receipt in receipts { if let id = receipt.change.after?.id, let task = OrganizerPlan.taskID(url: event.url) { state.sessionTasks[id] = task } }
        saveState(); render(); scheduleLog()
        let minutes = Int((parts.reduce(0) { $0 + $1.duration } / 60).rounded())
        offerUndo("Apuntado a mano: «\(title)», \(OrganizerText.duration(minutes)).") { [weak self] in
            guard let self else { return }
            for receipt in receipts.reversed() { _ = try runtime.history.undo(receipt); if let id = receipt.change.after?.id { state.sessionTasks[id] = nil } }
            saveState(); render(); scheduleLog()
        }
    }
}
