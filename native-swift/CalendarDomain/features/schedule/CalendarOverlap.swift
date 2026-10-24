import Foundation

extension CalendarController {
    // The UI asks for explicit confirmation before calling this command.
    public func moveFollowing(_ expected: CalendarEvent, to start: Date, confirmed: Bool) throws {
        guard confirmed else { throw CalendarFailure.invalid("Confirma mover solo esta ocurrencia.") }
        guard let original = CalendarDates.parse(expected.start), let end = CalendarDates.parse(expected.end) else {
            throw CalendarFailure.invalid("Intervalo no válido.")
        }
        let saved = try edit(expected, title: expected.title, start: CalendarDates.text(start),
            end: CalendarDates.text(start.addingTimeInterval(end.timeIntervalSince(original))))
        overlapUndo = CalendarUndo(before: expected, after: saved); overlapExpiry = clock().addingTimeInterval(8)
    }
    public var canUndoOverlap: Bool { overlapUndo != nil && (overlapExpiry ?? .distantPast) >= clock() }
    public func undoMoveFollowing() throws {
        guard canUndoOverlap, let receipt = overlapUndo else { throw CalendarFailure.invalid("El plazo para deshacer ha terminado.") }
        try applyUndo(receipt); overlapUndo = nil; overlapExpiry = nil; refresh()
    }
}
