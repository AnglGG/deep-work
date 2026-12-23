import CalendarDomain
import Foundation
import PlannerUI
import SyncDomain

/// What was refused with nobody waiting for the answer any more: Google's «no» after the app was closed and opened again, and the late one of an
/// order of the Mac itself (Claude's). It stays on disk until Ángel has read it here. An iPhone's goes to the iPhone, that says it.
extension DesktopOrganizer {
    /// `old`: the notice there was the last time, that has been read by now and can go.
    func tellRefusals(over old: String = "") {
        for refusal in runtime.calendar.refusals where refusal.orders != [""] { sendBack(refusal) }
        guard !tellingRefusal, let shell, shell.windowVisible, shell.applicationActive else { return }
        let late = sync?.desk.unheard, refusal = late == nil ? runtime.calendar.refusals.first(where: { $0.orders == [""] }) : nil
        guard let text = late.map({ Self.words(order: $0.order, title: $0.title, reason: $0.reason) }) ?? refusal.map({ Self.words($0, when: sinceText) }) else { return }
        tellingRefusal = true
        let free = shell.notice.isEmpty || shell.notice == text || shell.notice == old && !shell.offers
        if free, let refusal, retry(refusal) != nil {
            shell.offer(text, button: "Reintentar", seconds: refusalSeconds + 2) { [weak self] in self?.askAgain(refusal) }
        } else if free { shell.notify(text, expiresAfter: refusalSeconds + 2) }
        let shown = shell.notice
        DispatchQueue.main.asyncAfter(deadline: .now() + refusalSeconds) { [weak self] in
            guard let self, let shell = self.shell else { return }
            tellingRefusal = false
            // Read: it was in front of Ángel all this time. Otherwise it is said again when he is back.
            if free, shell.notice == text, shell.windowVisible, shell.applicationActive {
                if let late { sync?.desk.heard(late.order) } else if let refusal { runtime.calendar.keepRefusal(refusal.id, for: []) }
                shell.notify("")
            }
            tellRefusals(over: shown)
        }
    }

    /// Its order goes back whole and is told as any late refusal (`SyncDesk.refuse`); one nobody remembers is told here as a gesture of his.
    private func sendBack(_ refusal: CalendarRefusal) {
        guard stateLoaded, tasks.refreshedAt != nil else { return }
        let asked = refusal.orders.filter { !$0.isEmpty }, desk = try? orders().desk
        let unknown = asked.filter { (try? desk?.refuse($0, reason: refusal.reason)) != true }
        runtime.calendar.keepRefusal(refusal.id, for: unknown.isEmpty && !refusal.orders.contains("") ? [] : [""])
        if let sync { Task { await sync.desk.sync() } }
    }

    private static func moved(_ refusal: CalendarRefusal) -> Bool {
        // The hours a session gave its block were worked, not asked for.
        guard refusal.change == .change, !refusal.event.isSegment, let before = refusal.before else { return false }
        return !same(before.start, refusal.event.start) || !same(before.end, refusal.event.end)
    }
    static func words(_ refusal: CalendarRefusal, when: (Date) -> String) -> String {
        let verb = switch refusal.change { case .create: "creó"; case .change: moved(refusal) ? "movió" : "cambió"; case .remove: "quitó" }
        let title = refusal.before?.title ?? refusal.event.title, hour = CalendarDates.parse(refusal.event.start).map { " (" + when($0) + ")" } ?? ""
        return "Google no \(verb) «\(title)»\(hour): \(refusal.reason)"
    }
    static func words(order: String, title: String, reason: String) -> String {
        "\(order.contains("-u") ? "No se ha podido deshacer" : "No se ha guardado") «\(title.isEmpty ? "Sin título" : title)»: \(reason)" + (reason.hasSuffix(".") ? "" : ".")
    }
    /// The hours he asked for, while the block is still at the ones it had: moved since, here or in Google, the last ones stand.
    private func retry(_ refusal: CalendarRefusal) -> PlannerRearrangement? {
        guard Self.moved(refusal), let before = refusal.before, !before.recurrent, let day = CalendarDates.parse(before.start),
              let start = CalendarDates.parse(refusal.event.start), let end = CalendarDates.parse(refusal.event.end) else { return nil }
        // Its day may not have been looked at since the app opened.
        let there = read(visibleRange(mode: .day, anchor: day))
        guard !there.stale, there.worked[before.eventID] == nil, let block = there.events.first(where: { $0.eventID == before.eventID && $0.ownedEditable }),
              Self.same(block.start, before.start), Self.same(block.end, before.end) else { return nil }
        return PlannerRearrangement(block: .init(id: before.eventID, start: start, end: end))
    }
    /// «Reintentar»: looked at again, for the notice may have been there a while.
    private func askAgain(_ refusal: CalendarRefusal) {
        runtime.calendar.keepRefusal(refusal.id, for: [])
        if let move = retry(refusal) { rearrange(move) }
        else { shell?.notify("«\(refusal.before?.title ?? refusal.event.title)» ha cambiado después: se queda como está.", expiresAfter: 8) }
    }
}
