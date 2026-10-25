import AppKit
import DesktopComposition
import NativeApp
import AppShell
import CalendarDomain
import CalendarAdapter

final class CalendarLatencyBackend: CalendarBackend {
    var onChange: () -> Void = {}
    var events: [CalendarEvent] = [], reads = 0, writes = 0
    func calendars() throws -> [CalendarOption] { [CalendarOption(id: "work", title: "Calendario sintético")] }
    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent] {
        reads += 1
        return events.filter { calendarIDs.contains($0.calendarID)
            && CalendarDates.parse($0.end)! > start && CalendarDates.parse($0.start)! < end }
    }
    func save(_ value: CalendarEvent, replacing expected: CalendarEvent?) throws -> CalendarEvent {
        writes += 1; return value
    }
    func delete(_ value: CalendarEvent) throws { writes += 1 }
}

@MainActor func calendarLatencyDesktop(_ directory: URL) throws -> (DesktopApplication, Clock, CalendarLatencyBackend) {
    try seedLatency(directory, count: 1000)
    let clock = Clock(), backend = CalendarLatencyBackend()
    backend.events = (0..<40).map { index in
        let start = Date(timeIntervalSince1970: clock.now / 1000 + Double(index * 600) - 300)
        return CalendarEvent(eventID: "synthetic-\(index)", calendarID: "work", title: "Bloque sintético \(index)",
            start: CalendarDates.text(start), end: CalendarDates.text(start.addingTimeInterval(1500)))
    }
    let service = EventKitCalendarService(authorization: { .fullAccess }, request: { $0(.fullAccess) }, makeBackend: { backend })
    let runtime = try NativeRuntime(directory: directory, clock: clock, service: service)
    try runtime.calendar.configure(enabled: true, destination: "work", visibleIDs: ["work"])
    for event in backend.events.prefix(20) { try runtime.calendar.updatePlan(event, priority: true, expectation: "Objetivo sintético") }
    let desktop = try DesktopApplication(runtime: runtime, clock: clock, engine: Engine(),
        factories: ShellAdapterFactories(pulse: { ShellTimerPulse() }))
    return (desktop, clock, backend)
}
