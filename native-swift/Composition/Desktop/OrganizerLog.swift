import Foundation
import Sessions
import CalendarDomain
import PlannerUI
import ActivityDomain

/// Past time noted from the planner (activity strip or a free slot). Work done becomes registered sessions — only
/// over the minutes no session already covers — and time lost on an app becomes a Tomato event in Google Calendar,
/// marked `deepwork-waste:` so it can be counted later and never taken for a work block.
extension DesktopOrganizer {
    static let wasteMarker = "deepwork-waste:", wasteColor = "11"

    func connectLog() {
        screen.planner.onLog = { [weak self] start, end, what, log in
            switch log {
            case .work: self?.logWork(what, start: start, end: end)
            case .waste: self?.logWaste(what, start: start, end: end)
            }
        }
    }

    /// The parts of `start`–`end` that no session worked and no distraction took, a minute or longer: the gaps
    /// between the blue and the orange.
    func freeParts(_ start: Date, _ end: Date) -> [DateInterval] {
        guard start < end else { return [] }
        let distraction = ActivityTimeline.segments(reading.usage, in: DateInterval(start: start, end: end), distractions: reading.distractions)
            .filter { $0.category == .distraction }.map { DateInterval(start: $0.start, end: $0.end) }
        let worked = (OrganizerPlan.sessions(reading, now: now(), blockIDs: [:]).flatMap(\.worked) + distraction).sorted { $0.start < $1.start }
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
        shell?.offerUndo("Trabajo apuntado: «\(title)», \(minutes) min.") { [weak self] in
            guard let self else { return }
            for receipt in receipts.reversed() { _ = try runtime.history.undo(receipt) }
            render()
        }
    }

    func logWaste(_ app: String, start: Date, end: Date) {
        var fields = CalendarEvent(calendarID: runtime.calendar.settings.destination, title: "Pérdida de tiempo · " + app,
            start: CalendarDates.text(start), end: CalendarDates.text(min(end, now())))
        fields.colorID = Self.wasteColor; fields.notes = Self.wasteMarker + app
        do {
            try runtime.calendar.create(fields, kind: "personal"); render()
            shell?.offerUndo("Pérdida de tiempo apuntada en Google Calendar.") { [weak self] in try self?.runtime.calendar.undo(); self?.render() }
        } catch { shell?.notify(error.localizedDescription) }
    }
}
