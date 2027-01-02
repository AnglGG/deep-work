import Foundation

/// What he answers to a notice, and in what order. What could not be written throws, and nothing else is done.
@MainActor public struct NoticeReply {
    private let store: any AgendaStore, now: () -> Date, calendar: Calendar, sync: () -> Task<Void, Never>
    /// `sync`: to the Mac and back. It goes on by itself, whoever waits for it or not.
    public init(_ store: any AgendaStore, now: @escaping () -> Date, _ calendar: Calendar, sync: @escaping () -> Task<Void, Never>) { self.store = store; self.now = now; self.calendar = calendar; self.sync = sync }

    /// The file began again from nothing and the Mac's day has not come back: of that block nothing is known, nor can it be moved.
    struct Unknown: Error {}
    /// «Empezar» opens the app: first, what the Mac may have done with it meanwhile, if it is known within two seconds.
    /// `saved` gets what it pushed, or came over, to say it there.
    public func start(_ notice: BlockNotice, saved: (String?) async -> Void) async throws {
        let first = sync(); var over = false
        Task { await first.value; over = true }
        for _ in 0..<20 where !over { try? await Task.sleep(for: .milliseconds(100)) }
        var before = Agenda()
        let agenda = try store.update { $0.settle(now: now(), calendar); before = $0; $0.start(notice, now: now(), calendar) }
        guard agenda.knows(notice.id) else { throw Unknown() }
        await saved(agenda.pushed(since: before, by: notice.id, calendar)); _ = sync()
    }
    /// «En 15 min» does not open it: he puts the phone away, and iOS may stop the app as soon as this ends, or before. So it is in the file before anything else,
    /// then its new notice, and the Mac is told without waiting for it. Gives the day back if the block, that still waits, did not fit later.
    public func later(_ notice: BlockNotice, saved: () async -> Void) async throws -> Agenda? {
        var fits = true
        let agenda = try store.update { fits = $0.postpone(notice, now: now(), calendar) }
        _ = sync(); guard agenda.knows(notice.id) else { throw Unknown() }
        await saved()
        return !fits && agenda.stands(notice, now: now()) ? agenda : nil
    }
    /// The buttons of a date still to come, that do not open it either.
    public func settle(_ offer: AheadOffer, _ button: AheadButton, saved: () async -> Void) async throws {
        _ = try store.update { $0.answer(offer, button, now: now(), calendar) }
        _ = sync(); await saved()
    }
    /// «Hecho» and «Luego», of what comes back by itself.
    public func settle(_ nudge: Nudge, _ answer: NudgeAnswer, saved: () async -> Void) async throws {
        _ = try store.update { $0.answer(nudge, answer, now: now(), calendar) }
        _ = sync(); await saved()
    }
    /// «Hecha» and «Mañana» do not open it either.
    public func settle(_ thing: DueThing, _ answer: DueAnswer, saved: () async -> Void) async throws {
        let agenda = try store.update { $0.answer(thing, answer, now: now(), calendar) }
        _ = sync(); guard agenda.knows(thing.id) else { throw Unknown() }
        await saved()
    }
}
