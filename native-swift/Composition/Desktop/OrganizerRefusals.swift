import CalendarDomain
import Foundation
import PlannerUI
import SyncDomain

/// What Google refused after the app was closed and opened again: whoever asked for it is no longer waiting, so it is told
/// here, with the notice any refusal has, or on the iPhone when the order was its own. It stays on disk until then.
extension DesktopOrganizer {
    /// `old`: the notice there was the last time, that has been read by now and can go.
    func tellRefusals(over old: String = "") {
        for refusal in runtime.calendar.refusals where refusal.orders != [""] { sendBack(refusal) }
        guard !tellingRefusal, let shell, shell.windowVisible, shell.applicationActive,
              let refusal = runtime.calendar.refusals.first(where: { $0.orders == [""] }) else { return }
        tellingRefusal = true
        let text = shell.notice.isEmpty || (shell.notice == old && !shell.offers) ? Self.words(refusal, when: sinceText) : nil
        if let text {
            if let retry = retry(refusal) {
                shell.offer(text, button: "Reintentar", seconds: refusalSeconds + 2) { [weak self] in
                    self?.runtime.calendar.keepRefusal(refusal.id, for: []); retry()
                }
            } else { shell.notify(text, expiresAfter: refusalSeconds + 2) }
        }
        let shown = shell.notice
        DispatchQueue.main.asyncAfter(deadline: .now() + refusalSeconds) { [weak self] in
            guard let self, let shell = self.shell else { return }
            tellingRefusal = false
            // Read: it was in front of Ángel all this time. Otherwise it is said again when he is back.
            if text != nil, shell.notice == text, shell.windowVisible, shell.applicationActive { runtime.calendar.keepRefusal(refusal.id, for: []); shell.notify("") }
            tellRefusals(over: shown)
        }
    }

    /// Its order goes back whole, and its iPhone says so; one of Claude's, or already forgotten, is told here.
    private func sendBack(_ refusal: CalendarRefusal) {
        guard stateLoaded, tasks.refreshedAt != nil else { return }
        let asked = refusal.orders.filter { !$0.isEmpty }, desk = try? orders().desk
        let here = asked.filter { (try? desk?.refuse($0, reason: refusal.reason)) != true }
        runtime.calendar.keepRefusal(refusal.id, for: here.isEmpty && !refusal.orders.contains("") ? [] : [""])
        if let sync { Task { await sync.desk.sync() } }
    }

    private static func moved(_ refusal: CalendarRefusal) -> Bool {
        guard refusal.change == .change, let before = refusal.before else { return false }
        return !same(before.start, refusal.event.start) || !same(before.end, refusal.event.end)
    }
    static func words(_ refusal: CalendarRefusal, when: (Date) -> String) -> String {
        let verb = switch refusal.change { case .create: "creó"; case .change: moved(refusal) ? "movió" : "cambió"; case .remove: "quitó" }
        let title = refusal.before?.title ?? refusal.event.title, hour = CalendarDates.parse(refusal.event.start).map { " (" + when($0) + ")" } ?? ""
        return "Google no \(verb) «\(title)»\(hour): \(refusal.reason)"
    }
    /// The same a refused move offers with the app open: the hours he asked for, over the block as Google has it now.
    private func retry(_ refusal: CalendarRefusal) -> (() -> Void)? {
        guard Self.moved(refusal), let before = refusal.before, !before.recurrent, let day = CalendarDates.parse(before.start),
              let start = CalendarDates.parse(refusal.event.start), let end = CalendarDates.parse(refusal.event.end) else { return nil }
        // Its day may not have been looked at since the app opened.
        let there = read(visibleRange(mode: .day, anchor: day))
        guard !there.stale, there.worked[before.eventID] == nil, knownEvents.contains(where: { $0.eventID == before.eventID && $0.ownedEditable }) else { return nil }
        return { [weak self] in self?.rearrange(PlannerRearrangement(block: .init(id: before.eventID, start: start, end: end))) }
    }
}
