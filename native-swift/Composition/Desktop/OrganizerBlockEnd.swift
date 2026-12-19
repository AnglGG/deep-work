import Foundation
import AppShell
import CalendarDomain
import Sessions

/// The block in progress as the notch shows it: its checklist, what comes next today, «+15 min», and two quiet
/// notices in the notch: five minutes before its end («Quedan 5 min · +15 min») and when its time is up («Tiempo
/// cumplido · +15 min»). The session keeps counting past its target (overtime) until Ángel ends it.
extension DesktopOrganizer {
    static let warningSeconds: TimeInterval = 300, extendMinutes = 15, noticeSeconds: TimeInterval = 60

    /// The tasks of a block in its order: its list, or the task it was created for.
    func checklist(_ event: CalendarEvent) -> [String] {
        let list = state.blockTasks[event.eventID]?.map(\.taskID) ?? []
        return list.isEmpty ? OrganizerPlan.taskID(url: event.url).map { [$0] } ?? [] : list
    }

    /// Every event known now (the visible range and what Google gave for other ranges), once each.
    var knownEvents: [CalendarEvent] {
        var seen = Set<String>(), result: [CalendarEvent] = []
        for event in reading.events + googleCache where seen.insert(event.eventID).inserted { result.append(event) }
        return result
    }

    /// «16:00 · Escribir memoria»: the next timed event of today after the block in progress (or after now).
    func nextBlockText() -> String? {
        let now = now(), running = runningBlock
        let after = running.flatMap { CalendarDates.parse($0.end) } ?? now
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        let next = knownEvents.filter { !$0.allDay && $0.eventID != running?.eventID }
            .compactMap { event in CalendarDates.parse(event.start).map { (event, $0) } }
            .filter { $0.1 >= after && $0.1 < dayEnd }
            .min { $0.1 < $1.1 }
        guard let (event, start) = next else { return nil }
        let parts = calendar.dateComponents([.hour, .minute], from: start)
        let title = OrganizerPlan.taskID(url: event.url).flatMap { tasks.item(id: $0)?.title } ?? event.title
        return String(format: "%d:%02d", parts.hour ?? 0, parts.minute ?? 0) + " · " + (title.isEmpty ? "Sin título" : title)
    }

    /// Seconds left of the open timer (0 in overtime or with no session).
    func secondsLeft(_ record: SessionRecord) -> TimeInterval {
        guard record.mode == "timer" else { return 0 }
        let nowMs = now().timeIntervalSince1970 * 1000
        let running = record.phase == "running" ? max(0, min(nowMs, record.deadline ?? nowMs) - (record.since ?? nowMs)) : 0
        return max(0, record.targetMs - min(record.targetMs, record.elapsedMs + running)) / 1000
    }

    /// «+15 min»: the session gets a quarter of an hour more and its block in Google ends that much later.
    func extendRunningBlock(_ minutes: Int = DesktopOrganizer.extendMinutes) {
        guard openSession != nil else { return }
        let block = runningBlock
        do { try runtime.commands.addTime(minutes: minutes) } catch { shell?.notify("No se pudo alargar el bloque."); return }
        if let block, block.ownedEditable, !block.recurrent, let end = CalendarDates.parse(block.end) {
            var fields = block
            fields.end = CalendarDates.text(max(end, now()).addingTimeInterval(TimeInterval(minutes * 60)))
            _ = try? runtime.calendar.updateInBackground(block, to: fields) { [weak self] _ in self?.render() }
        }
        if shell?.notchNotice?.text == Self.warningText || shell?.notchNotice?.text == Self.doneText { shell?.showNotchNotice(nil) }
        scheduleEndWarning()
        render()
    }

    static let warningText = "Quedan 5 min", doneText = "Tiempo cumplido"

    /// After every session change: the five-minute notice waits for its moment; the end notice shows once per session
    /// when its timer turns into overtime.
    func scheduleEndWarning() {
        endWarning?.cancel(); endWarning = nil
        guard let open = openSession, runningBlock != nil else { return }
        if open.overtimeFromMs != nil, open.phase == "running" {
            if endNoticeShown != open.id { endNoticeShown = open.id; showEndNotice(Self.doneText) }
            return
        }
        guard open.phase == "running" else { return }
        let left = secondsLeft(open)
        guard left > Self.warningSeconds else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let open = self.openSession, open.phase == "running", self.secondsLeft(open) <= Self.warningSeconds + 5 else { return }
            self.showEndNotice(Self.warningText)
        }
        endWarning = work
        DispatchQueue.main.asyncAfter(deadline: .now() + left - Self.warningSeconds, execute: work)
    }

    private func showEndNotice(_ text: String) {
        guard let shell, shell.notchNotice == nil || shell.notchNotice?.text == Self.warningText else { return }
        shell.showNotchNotice(ShellNotchNotice(text: text, fold: "+\(Self.extendMinutes) min", overSession: true,
            onOpen: { [weak self] in self?.showWindow() },
            onFold: { [weak self] in self?.extendRunningBlock() }))
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.noticeSeconds) { [weak self] in
            guard let shell = self?.shell, shell.notchNotice?.text == text else { return }
            shell.showNotchNotice(nil)
        }
    }
}
