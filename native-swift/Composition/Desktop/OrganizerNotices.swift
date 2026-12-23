import CalendarDomain
import DayDomain
import Foundation
import PlannerUI
import SyncDomain

/// The system's side of the notices (`BlockNoticeCenter`). Only the installed app has one: fixtures use a double, or none.
@MainActor protocol NoticeBoard: AnyObject {
    /// Seconds since Ángel touched the Mac; nil: locked, asleep, or its notices are off.
    var idle: TimeInterval? { get }
    /// Asks for permission, only the first time.
    func ask()
    /// `done(false)`: he would not see it, or the system refused it.
    func show(_ notice: HourNotice, done: @escaping @MainActor (Bool) -> Void)
    /// Takes away what was given, except these.
    func keep(_ ids: Set<String>)
    /// Takes all of it away before the app closes: nobody is left to answer them.
    func clear()
}

/// «Conectar pagos, 10:00 – 13:00» with «Empezar» and «En 15 min», or «Unirse» on a meeting.
struct HourNotice: Equatable {
    var id: String, event: String, start: Date, title: String, body: String, join: Bool, later: Bool
}

/// The hour of a block or a meeting with a link, on this Mac. Who speaks, it or the iPhone: `SyncAlertDuty`.
@MainActor final class OrganizerNotices {
    private unowned let organizer: DesktopOrganizer
    private let board: any NoticeBoard
    private(set) var duty = SyncAlertDuty()
    /// nil: what an earlier run left has not been looked at.
    private var given: Set<String>?
    private(set) var wake: Timer?
    /// Only while one is on screen and nobody has touched the Mac since: looks for his hands, without a render.
    private(set) var watch: Timer?
    init(_ organizer: DesktopOrganizer, board: any NoticeBoard) { self.organizer = organizer; self.board = board }

    private struct Entry {
        var event: CalendarEvent, start: Date, end: Date, moment: SyncAlertDuty.Moment
        var id: String { "bloque|\(event.eventID)|\(Int(start.timeIntervalSince1970))" }
    }
    /// What the day shows with «Empezar» and nobody has begun, and the meetings that can be joined. Other people's events say nothing.
    private func day() -> [Entry] {
        let organizer = organizer, open = organizer.openSession, running = open.flatMap(organizer.sessionBlock), ended = organizer.endedBlocks()
        return organizer.meetings.compactMap { event in
            guard !event.allDay, !event.isSegment, !event.cancelled, !event.declined, let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), end > max(start, organizer.now()) else { return nil }
            let id = event.eventID, call = CalendarMeeting.link(event) != nil
            guard call || OrganizerPlan.isBlock(event, kind: organizer.todayReading.kinds[id] ?? "deep"), running != id, !ended.contains(id), organizer.todayReading.worked[id] == nil else { return nil }
            return Entry(event: event, start: start, end: end, moment: .init(block: id, start: start, at: call ? start.addingTimeInterval(-60) : start, waits: !call && open?.phase == "running"))
        }
    }
    /// Something about the Mac changed (awake, permission): through the render, that also publishes.
    func refresh() { organizer.render() }
    /// After every render: gives what is due, takes away what is no longer so, and leaves one timer for the next moment.
    func follow() {
        wake?.invalidate(); wake = nil
        // A day that could not be read is not an empty one: what was given stays. The last one read does, while Google asks to sign in again.
        guard organizer.running, organizer.todayReading.ready || organizer.todayReading.stale && given != nil else { return }
        let now = organizer.now(), day = day(), moments = day.map(\.moment), idle = board.idle
        for moment in duty.look(moments, now: now, idle: idle) {
            guard let entry = day.first(where: { $0.moment == moment }) else { continue }
            board.show(notice(entry)) { [weak self] shown in
                guard let self else { return }
                duty.answered(moment, shown: shown, now: organizer.now()); if shown { given?.insert(entry.id) }
                follow(); organizer.sync?.changed()
            }
        }
        watchHim()
        let standing = day.filter { !$0.moment.waits }, ids = Set(standing.map(\.id))
        // What an earlier run gave is there too: it goes when its block begins or ends.
        if given.map({ !$0.isSubset(of: ids) }) ?? true { board.keep(ids); given = (given ?? ids).intersection(ids) }
        let over = standing.filter { given?.contains($0.id) == true }.map(\.end).min()
        guard let next = [duty.next(moments, after: now, idle: idle), over].compactMap({ $0 }).min() else { return }
        wake?.invalidate()
        wake = Timer.scheduledTimer(withTimeInterval: next.timeIntervalSince(now), repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.organizer.render() } }
    }
    private func watchHim() {
        guard duty.awaits(organizer.now()) else { watch?.invalidate(); watch = nil; return }
        guard watch == nil else { return }
        watch = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.glance() } }
        watch?.tolerance = 0.5
    }
    func glance() { if duty.confirm(now: organizer.now(), idle: board.idle) { tell() }; watchHim() }
    /// At once: the iPhone is about to speak.
    private func tell() { if let sync = organizer.sync { Task { await sync.desk.sync() } } }
    private func notice(_ entry: Entry) -> HourNotice {
        let event = entry.event, clock = { DesktopOrganizer.clock($0, self.organizer.calendar) }
        return HourNotice(id: entry.id, event: event.eventID, start: entry.start, title: DesktopOrganizer.blockName(event, organizer.tasks), body: clock(event.start) + " – " + clock(event.end),
                          join: CalendarMeeting.link(event) != nil, later: later(event, entry.start, now: entry.start) != nil)
    }
    /// A quarter of an hour later and nowhere else, pushing the next ones: from here he does not see where things end up. nil: it has guests or a room, there is a
    /// meeting in the way, or another would be left under it for want of room.
    private func later(_ event: CalendarEvent, _ start: Date, now: Date) -> PlannerRearrangement? {
        guard event.ownedWithoutGuests, !event.recurrent, !organizer.todayReading.stale else { return nil }
        let real = organizer.now(), hour = DayPush.later(than: start, now: now)
        return PlannerState(mode: .day, anchor: real, now: now, items: organizer.todayItems(real), calendar: organizer.calendar).pushed(event.eventID, to: hour)
            .flatMap { $0.overflow.isEmpty && abs($0.block.start.timeIntervalSince(hour)) < 1 ? $0 : nil }
    }

    /// He has just done something: with a notice still to come, it is the moment to ask for permission. Not while he works.
    func gesture() { if organizer.openSession?.phase != "running", day().contains(where: { $0.moment.at > organizer.now() }) { board.ask() } }

    enum Answer: String { case start = "empezar", later = "luego", join = "unirse", open, close }
    /// The buttons, perhaps pressed late: what the day has now decides, not the notice.
    func answer(_ answer: Answer, _ event: String, _ start: Date) {
        if duty.give(event, start) { tell(); watchHim() }
        guard answer != .close else { return }
        let now = organizer.now(), entry = day().first { $0.event.eventID == event && abs($0.start.timeIntervalSince(start)) < 1 }
        switch (answer, entry) {
        case let (.start, entry?):
            // As in the window, that asks before ending what is open.
            if organizer.openSession != nil { organizer.showWindow(); organizer.showSlot(entry.start) }
            organizer.startBlock(entry.event, focus: nil)
        case let (.later, entry?):
            if let plan = later(entry.event, entry.start, now: now) { organizer.rearrange(plan) } else {
                // The day filled up since it was offered.
                var again = notice(entry); again.body = organizer.todayReading.stale ? "Google pide volver a entrar." : "No cabe en 15 min."; again.later = false
                board.show(again) { [weak self] shown in
                    if shown { self?.given?.insert(again.id) } else { self?.organizer.showWindow(); self?.organizer.showSlot(entry.start) }
                }
            }
        case let (.join, entry?): if let url = CalendarMeeting.link(entry.event) { organizer.openURL(url) }
        // Also «Empezar» on what can no longer be begun.
        case (.open, _), (.start, nil):
            organizer.showWindow(); organizer.showSlot(organizer.knownEvents.first { $0.eventID == event }.flatMap { CalendarDates.parse($0.start) } ?? start)
        default: break
        }
        organizer.render()
    }

    /// It sleeps, is locked or closes: the iPhone's again, and it is told if there is time. Nobody waits for that: without its word, the iPhone speaks two minutes late.
    func leave() { if duty.leave() { tell() }; watchHim() }
    /// The app closes. Left on screen, a notice of a closed app could open it again only by being thrown away.
    func close() { leave(); board.clear() }
}
