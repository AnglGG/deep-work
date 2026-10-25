import Foundation
import Sessions
import CalendarDomain

final class RuntimeSegmentEditing: CalendarSegmentEditing {
    let reading: any SessionsReading
    var history: (any SessionHistoryCommands)!
    var entries: () -> [CalendarSegmentEntry] = { [] }
    var receipt: HistoryReceipt?
    init(reading: any SessionsReading) { self.reading = reading }
    func current(_ id: String, _ index: Int, _ version: String) throws -> SessionRecord {
        guard entries().contains(where: { $0.sessionID == id && $0.index == index && $0.version == version }),
              let record = (reading.records() + (reading.snapshot().active.map { [$0] } ?? [])).first(where: { $0.id == id })
        else { throw HistoryFailure.conflict }
        return record
    }
    func edit(sessionID: String, index: Int, title: String, start: String, end: String, expectedVersion: String) throws {
        let record = try current(sessionID, index, expectedVersion)
        receipt = try history.editSegment(id: sessionID, index: index, expected: record, start: start, end: end, objective: title)
    }
    func delete(sessionID: String, index: Int, expectedVersion: String) throws {
        let record = try current(sessionID, index, expectedVersion)
        receipt = try history.deleteSegment(id: sessionID, index: index, expected: record)
    }
    func undo() throws {
        guard let receipt else { throw HistoryFailure.unavailable }
        _ = try history.undo(receipt)
        self.receipt = nil
    }
}
