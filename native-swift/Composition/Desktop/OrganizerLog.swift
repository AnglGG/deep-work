import Foundation
import Sessions
import CalendarDomain
import PlannerUI

/// Past work noted from a free slot of the planner: registered sessions, only over the minutes no session already covers.
extension DesktopOrganizer {
    /// Older events that noted time lost on an app: never taken for a work block.
    static let wasteMarker = "deepwork-waste:"

    func connectLog() {
        screen.planner.onLog = { [weak self] start, end, what in self?.logWork(what, start: start, end: end) }
    }

    /// The parts of `start`–`end` that no session worked, a minute or longer.
    func freeParts(_ start: Date, _ end: Date) -> [DateInterval] {
        guard start < end else { return [] }
        let worked = OrganizerPlan.sessions(reading, now: now(), blockIDs: [:]).flatMap(\.worked).sorted { $0.start < $1.start }
        var parts: [DateInterval] = [], cursor = start
        for span in worked where span.end > cursor && span.start < end {
            if span.start > cursor { parts.append(DateInterval(start: cursor, end: span.start)) }
            cursor = max(cursor, span.end)
        }
        if cursor < end { parts.append(DateInterval(start: cursor, end: end)) }
        return parts.filter { $0.duration >= 60 }
    }

    func logWork(_ title: String, start: Date, end: Date) {
        // Whole seconds, inside each gap (start up, end down): the stored stamps keep milliseconds and the declared
        // minutes must fit the stored span exactly, and never reach into the session or distraction around it.
        func second(_ date: Date, _ rule: FloatingPointRoundingRule) -> Date { Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(rule)) }
        let parts = freeParts(start, min(end, now())).compactMap { part -> DateInterval? in
            let a = second(part.start, .up), b = second(part.end, .down)
            return b.timeIntervalSince(a) >= 60 ? DateInterval(start: a, end: b) : nil
        }
        guard !parts.isEmpty else { shell?.notify("Ese tramo ya está en una sesión o fue distracción."); return }
        var receipts: [HistoryReceipt] = []
        do {
            for part in parts {
                receipts.append(try runtime.history.register(ManualWork(id: UUID().uuidString, start: CalendarDates.text(part.start),
                    end: CalendarDates.text(part.end), kind: "deep", objective: title, elapsedMs: part.duration * 1000)))
            }
        } catch {
            // All or nothing: the parts already written go back.
            for receipt in receipts.reversed() { _ = try? runtime.history.undo(receipt) }
            shell?.notify(error.localizedDescription); render(); return
        }
        render()
        let minutes = Int(parts.reduce(0) { $0 + $1.duration } / 60)
        offerUndo("Trabajo apuntado: «\(title)», \(minutes) min.") { [weak self] in
            guard let self else { return }
            for receipt in receipts.reversed() { _ = try runtime.history.undo(receipt) }
            render()
        }
    }
}
