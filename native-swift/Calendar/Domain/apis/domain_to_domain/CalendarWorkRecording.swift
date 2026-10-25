import Foundation

public protocol CalendarWorkRecording: AnyObject {
    func register(id: String, start: String, end: String, kind: String, title: String, elapsedMs: Double) throws
}
extension CalendarController {
    public var canRegisterWork: Bool { recording != nil }
    public func registerWork(id: String, start: String, end: String, kind: String, title: String, elapsedMs: Double) throws {
        guard let recording else { throw CalendarFailure.unavailable("Registro de trabajo no disponible.") }
        try recording.register(id: id, start: start, end: end, kind: kind, title: title, elapsedMs: elapsedMs)
        undoReceipt = CalendarUndo(before: nil, after: nil, segment: true)
        if let date = CalendarDates.parse(start) { setRange(date,week:week) }
        refreshSchedule()
    }
}
