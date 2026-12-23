import Foundation

/// What a widget can say at one moment. «Nada más hoy» needs an agenda that was read and that the Mac has filled.
public enum Glance: Equatable, Sendable {
    /// It could not be read: the phone has just been switched on and is still locked.
    case unread
    /// Nothing from the Mac yet, nor anything written here for now.
    case alone
    case now(Block, next: Block?)
    case next(Block)
    case free(pending: Int)

    /// `agenda` is nil when it could not be read.
    public init(_ agenda: Agenda?, at now: Date, _ calendar: Calendar) {
        guard let agenda else { self = .unread; return }
        let today = agenda.blocks(on: Day(now, calendar), calendar), block = agenda.running(at: now) ?? today.first { $0.start <= now && $0.end > now }
        let next = today.first { $0.start >= max(now, block?.projectedEnd(at: now) ?? now) && $0.id != block?.id }
        if let block { self = .now(block, next: next) } else if let next { self = .next(next) } else { self = agenda.alone == true ? .alone : .free(pending: agenda.pending(at: now).count) }
    }
}
