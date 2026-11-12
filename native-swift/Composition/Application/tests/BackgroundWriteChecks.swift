import Foundation
import NativeApp
import Sessions
import CalendarDomain

/// Google-like service: writes are held until the test answers them, as a slow connection would.
final class HeldWrites: CalendarService {
    let inner: Service
    var onChange: (CalendarChange) -> Void = { _ in }
    var held: [(fields: CalendarEvent, expected: CalendarEvent?, completion: (Result<CalendarEvent, Error>) -> Void)] = []
    var sent = 0
    init(_ inner: Service) { self.inner = inner }
    var permission: CalendarPermission { inner.permission }
    var savesInBackground: Bool { true }
    func requestPermission(_ completion: @escaping (CalendarPermission) -> Void) { inner.requestPermission(completion) }
    func calendars() throws -> [CalendarOption] { try inner.calendars() }
    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent] { try inner.read(start: start, end: end, calendarIDs: calendarIDs) }
    func save(_ fields: CalendarEvent, replacing expected: CalendarEvent?) throws -> CalendarEvent { try inner.save(fields, replacing: expected) }
    func delete(_ expected: CalendarEvent) throws { try inner.delete(expected) }
    func saveInBackground(_ fields: CalendarEvent, replacing expected: CalendarEvent?, completion: @escaping (Result<CalendarEvent, Error>) -> Void) {
        sent += 1; held.append((fields, expected, completion))
    }
    func answer(failing error: Error? = nil) {
        let write = held.removeFirst()
        if let error { write.completion(.failure(error)) } else { write.completion(Result { try inner.save(write.fields, replacing: write.expected) }) }
    }
}

/// Session commands return before Google answers; the answer finishes through the runtime's own pass.
func backgroundRuntimeChecks(_ root: URL) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let clock = Clock(), inner = Service(root), held = HeldWrites(inner)
    let app = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: held)
    try app.calendar.configure(enabled: true, destination: "work", visibleIDs: ["work"])
    var errors: [Error] = [], changes = 0
    app.onError = { errors.append($0) }; app.onChange = { changes += 1 }
    func pending() -> Bool {
        (app.sessions.records() + (app.sessions.snapshot().active.map { [$0] } ?? [])).contains { $0.segments?.first?.calendarSync?.values["calendarPending"] == .bool(true) }
    }
    try app.commands.start(objective: "Sin esperar")
    try expect("Start returns with the session running and its Calendar write held", app.sessions.snapshot().active != nil && held.sent == 1 && inner.events.isEmpty && pending() && errors.isEmpty)
    clock.now += 65000
    try app.commands.pause(); try app.commands.finish()
    try expect("Pause and finish during the flight send nothing while it is open", held.sent == 1 && app.sessions.records().count == 1)
    let before = changes
    held.answer()
    try expect("The answer continues through the runtime pass with the finished content", held.sent == 2 && changes > before && pending())
    held.answer()
    try expect("One event ends settled with the finished session", inner.events.count == 1 && !pending() && errors.isEmpty
        && inner.events[0].notes.contains("Minutos efectivos") && held.held.isEmpty)
    clock.now += 1000; try app.commands.start(objective: "Falla")
    held.answer(failing: CalendarFailure.unavailable("Google no responde; queda pendiente."))
    try expect("A refused background write reaches the runtime error path and stays pending", errors.count == 1 && pending() && held.held.isEmpty)
    try app.replay()
    held.answer()
    try expect("The next pass settles it with no duplicates", !pending() && inner.events.count == 2)
}
