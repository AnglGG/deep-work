import Foundation
import AppShell
import AssistantDomain
import RoutinesDomain

/// «Cerrar el día» as a pure state machine, persisted in `OrganizerState`. The day being closed is today, or
/// yesterday until today's schedule starts (8:00): that is when an unanswered close expires.
struct CloseDay: Codable, Equatable {
    enum Status: String, Codable { case waiting, pending, folded, done, skipped }
    /// Day being closed ("yyyy-MM-dd"); empty before the first evaluation.
    var day = ""
    var status: Status = .waiting
    /// Configured time in minutes after midnight; earlier than the schedule start means after midnight.
    var minutes = 20 * 60

    /// The close is offered: the notch notice while pending, a dot in the bar while pending or folded.
    var open: Bool { status == .pending || status == .folded }
    /// ⌘K still offers it after «Saltar hoy», until it expires.
    var available: Bool { open || status == .skipped }

    static func closingDay(at now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        // Wall-clock hours (by setting, not adding): days with a DST change have 23 or 25 hours.
        let start = calendar.date(bySettingHour: OrganizerCapacity.workStart, minute: 0, second: 0, of: today)!
        return now < start ? calendar.date(byAdding: .day, value: -1, to: today)! : today
    }

    func due(_ closing: Date, calendar: Calendar) -> Date {
        let day = minutes < OrganizerCapacity.workStart * 60 ? calendar.date(byAdding: .day, value: 1, to: closing)! : closing
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)!
    }

    /// Follows the clock: a new closing day starts waiting; once the configured time has passed and no session runs
    /// (a session running at that time is left to end first), the close becomes pending. Returns whether it changed.
    @discardableResult mutating func advance(now: Date, sessionActive: Bool, calendar: Calendar) -> Bool {
        let before = self
        let closing = Self.closingDay(at: now, calendar: calendar)
        let key = RoutineDays.key(closing, calendar)
        if key != day { day = key; status = .waiting }
        if status == .waiting, !sessionActive, now >= due(closing, calendar: calendar) { status = .pending }
        return self != before
    }

    static func time(_ minutes: Int) -> String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }
    static func minutes(_ text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return hour * 60 + minute
    }
}

extension DesktopOrganizer {
    /// Advances the close with the clock and shows it where it belongs: the notch notice while pending, and the bar.
    func advanceCloseDay() {
        guard stateLoaded else { return }
        var close = state.closeDay
        if close.advance(now: now(), sessionActive: runtime.sessions.snapshot().active.map { $0.phase != "finished" } ?? false, calendar: calendar) {
            state.closeDay = close; saveState()
        }
        presentCloseDay()
    }

    func presentCloseDay() {
        let close = state.closeDay
        screen.closeDayOpen = close.open
        capture.closeDayAvailable = close.available
        let pending = close.status == .pending
        guard (shell?.notchNotice != nil) != pending else { return }
        shell?.showNotchNotice(pending ? ShellNotchNotice(text: "¿Cerramos el día?", fold: "Más tarde",
            onOpen: { [weak self] in self?.showWindow(); self?.openCloseDay() },
            onFold: { [weak self] in self?.foldCloseDay() }) : nil)
    }

    /// «Cerrar el día» (bar, notch or ⌘K): opens the close flow of the AI panel. The notice folds; the close is
    /// answered only when its proposal list is saved or dismissed (`closeDayAnswered`).
    func openCloseDay() {
        if state.closeDay.status == .pending { setCloseDay(.folded) }
        shell?.navigate(.calendar)
        openFlow(.closeDay)
    }

    /// The close flow's list was saved or dismissed.
    func closeDayAnswered() {
        if aiContext?.flow == .closeDay, state.closeDay.available { setCloseDay(.done) }
    }

    /// «Más tarde» on the notch: the notice goes away and the bar keeps its dot until the close expires.
    func foldCloseDay() { if state.closeDay.status == .pending { setCloseDay(.folded) } }

    /// «Saltar hoy», with undo.
    func skipCloseDay() {
        let previous = state.closeDay.status, day = state.closeDay.day
        guard state.closeDay.open else { return }
        setCloseDay(.skipped)
        shell?.offerUndo("Cierre de hoy saltado.") { [weak self] in
            guard let self, state.closeDay.day == day, state.closeDay.status == .skipped else { return }
            setCloseDay(previous)
        }
    }

    func setCloseDay(_ status: CloseDay.Status) {
        state.closeDay.status = status; saveState(); presentCloseDay()
    }

    /// Ajustes: the close-day time («HH:mm»). A new time applies to the day being closed if it is still waiting.
    @discardableResult func setCloseDayTime(_ text: String) -> Bool {
        guard let minutes = CloseDay.minutes(text) else { return false }
        state.closeDay.minutes = minutes
        if state.closeDay.open { state.closeDay.status = .waiting }
        saveState(); advanceCloseDay()
        return true
    }

    /// A session linked to a task ended: offer to mark the task done in its origin (the write has its own undo).
    func sessionChanged() {
        consumePendingStart()
        let active = runtime.sessions.snapshot().active
        if let watched = watchedSession, active?.id != watched || active?.phase == "finished" {
            let finished = active?.id == watched && active?.phase == "finished"
                || runtime.sessions.records().contains { $0.id == watched && $0.phase == "finished" }
            if finished, let taskID = state.sessionTasks[watched], let item = tasks.item(id: taskID), !item.completed {
                shell?.offer("Sesión de «\(item.title)» terminada.", button: "Marcar hecha") { [weak self] in
                    guard self?.tasks.item(id: taskID)?.completed == false else { return }
                    self?.complete(taskID)
                }
            }
        }
        watchedSession = active?.phase == "finished" ? nil : active?.id
        advanceCloseDay()
    }
}
