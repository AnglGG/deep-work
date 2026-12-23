import Foundation
import NativeApp
import Sessions
import CalendarDomain

final class Clock: SessionClock { var now = 1792843200000.0 }
final class Service: CalendarService {
    let path: URL
    var onChange: (CalendarChange) -> Void = { _ in }
    var permission = CalendarPermission.fullAccess
    var effects = 0
    var afterEffect: () -> Void = {}
    init(_ root: URL) { path = root.appendingPathComponent("external.json") }
    var events: [CalendarEvent] {
        get { (try? JSONDecoder().decode([CalendarEvent].self, from: Data(contentsOf: path))) ?? [] }
        set { try! JSONEncoder().encode(newValue).write(to: path, options: .atomic) }
    }
    func requestPermission(_ completion: @escaping (CalendarPermission) -> Void) { completion(permission) }
    func calendars() throws -> [CalendarOption] { [CalendarOption(id: "work", title: "Trabajo")] }
    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent] {
        events.filter { calendarIDs.contains($0.calendarID) }
    }
    func save(_ fields: CalendarEvent, replacing expected: CalendarEvent?) throws -> CalendarEvent {
        var next = events, value = fields
        if let expected {
            guard let index = next.firstIndex(where: { $0.eventID == expected.eventID }), next[index] == expected
            else { throw CalendarFailure.conflict("Changed external record") }
            value.eventID = expected.eventID; value.originalStart = expected.originalStart; next[index] = value
        } else {
            value.eventID = UUID().uuidString; value.originalStart = value.start; next.append(value)
        }
        events = next; effects += 1; afterEffect(); return value
    }
    func delete(_ expected: CalendarEvent) throws {
        events = events.filter { $0.eventID != expected.eventID }; effects += 1; afterEffect()
    }
}
var observations: [[String: Any]] = []
func expect(_ name: String, _ condition: @autoclosure () throws -> Bool) throws {
    advanced(); let passed = try condition()
    observations.append(["name": name, "passed": passed])
    guard passed else { throw NSError(domain: name, code: 1) }
    print("PASS " + name)
}
func configured(_ root: URL, _ clock: Clock, _ service: Service) throws -> NativeRuntime {
    let runtime = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: service)
    try runtime.calendar.configure(enabled: true, destination: "work", visibleIDs: ["work"])
    return runtime
}
