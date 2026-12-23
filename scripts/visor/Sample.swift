import AppKit
@testable import AppShell
import CalendarDomain
import CalendarAdapter
@testable import DesktopComposition
import NativeApp
import RoutinesDomain
import Sessions
import TasksDomain

/// The wall clock, moved back only while the morning of the sample is written down.
final class SampleClock: SessionClock {
    var pinned: Date?
    var now: Double { (pinned ?? Date()).timeIntervalSince1970 * 1000 }
}
final class SampleNotch: ShellNotchPreferences { var notchEnabled = true }

/// The whole app over invented data (the only data here: the repository is public), composed as `DesktopProduction` does.
@MainActor final class Sample {
    let launch: DesktopLaunch, source: TaskSourceFake, calendar = CalendarServiceFake(), clock = SampleClock()
    private(set) var notch: SystemNotchSurface!
    var tabs: OrganizerNotch?
    let today = Calendar.current.startOfDay(for: Date())
    var organizer: DesktopOrganizer { launch.application.organizer }
    var runtime: NativeRuntime { launch.application.runtime }
    func at(_ hour: Double, day: Int = 0) -> Date { Calendar.current.date(byAdding: .day, value: day, to: today)!.addingTimeInterval(hour * 3600) }
    private func key(_ day: Int) -> String { RoutineDays.key(at(12, day: day), .current) }

    init(_ directory: URL, visible: Bool) throws {
        let day = Calendar.current.startOfDay(for: Date())
        func due(_ offset: Int, _ time: String? = nil) -> TaskDue { TaskDue(date: RoutineDays.key(Calendar.current.date(byAdding: .day, value: offset, to: day)!, .current), time: time) }
        func task(_ id: String, _ title: String, _ project: String, _ when: TaskDue? = nil, minutes: Int? = nil, priority: Int = 4, parent: String? = nil, done: Bool = false) -> TaskItem {
            TaskItem(origin: .todoist, originID: id, title: title, project: project, priority: priority, due: when, estimateMinutes: minutes, parentOriginID: parent, completed: done, version: "v1")
        }
        source = TaskSourceFake(items: [
            task("luz", "Mirar la factura de la luz", "Personal", due(-3), minutes: 10),
            task("pagos", "Conectar pagos", "Tienda", due(0, "10:00"), minutes: 180, priority: 1),
            task("webhook", "Webhook de cobros", "Tienda", parent: "pagos", done: true), task("planes", "Página de planes", "Tienda", parent: "pagos"),
            task("correo", "Correo de bienvenida", "Tienda", parent: "pagos"),
            task("pr", "Revisar la campaña de enero", "Tienda", due(0), minutes: 30, priority: 2),
            task("danza", "Práctica 4 de Danza", "Universidad", due(0, "15:30"), minutes: 90), task("gestor", "Llamar al gestor", "Personal", due(0, "17:30"), minutes: 30),
            task("so", "Entregar la práctica de Historia de la Moda", "Universidad", due(1), minutes: 120), task("demo", "Preparar la presentación", "Tienda", due(3), minutes: 60),
            task("gimnasio", "Pagar la cuota del gimnasio", "Personal", due(4)), task("arte", "Corregir la memoria de Danza", "Universidad", due(14)),
            task("frases", "Fotos y textos de la web", "Tienda"), task("videos", "Preparar los pedidos antes del viernes", "Tienda"), task("regalo", "Ideas para el regalo de Marta", "Personal"),
        ])
        let clock = clock
        let runtime = try NativeRuntime(directory: directory.appendingPathComponent("state"), clock: clock, service: calendar)
        try runtime.calendar.configure(enabled: true, destination: "work", visibleIDs: ["work"])
        let folder = directory.appendingPathComponent("Organizer")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var services = OrganizerServices(directory: folder, sources: [source], origins: [OrganizerOrigin(name: "Todoist", cursorKey: "todoist")], refreshInterval: 3600)
        services.createIn = OrganizerDestination(origin: .todoist, label: "Todoist"); services.destinations = [services.createIn!]
        let preferences = SampleNotch()
        var surface: SystemNotchSurface?
        let factories = ShellAdapterFactories(pulse: { ShellTimerPulse() }, surfaces: { action in
            surface = SystemNotchSurface(preferences: preferences, present: { if visible { $0.orderFrontRegardless() } }, watchesScreenCapture: false, action: action); return [surface!]
        })
        let application = try DesktopApplication(runtime: runtime, clock: clock, factories: factories, organizer: services)
        launch = DesktopLaunch(application: application, presentationAllowed: visible)
        launch.onLaunch = { [unowned self] in
            notch = surface!
            organizer.showWindow = { [weak self] in self?.launch.window.reopen() }
            tabs = OrganizerNotch(notch: notch, organizer: organizer, keepAwake: nil)
        }
        try fill()
    }

    private func fill() throws {
        func event(_ title: String, _ from: Double, _ to: Double, day: Int = 0, own: Bool = true, meet: Bool = false, account: String = "Trabajo") -> CalendarEvent {
            var event = CalendarEvent(eventID: UUID().uuidString, calendarID: "work", title: title, start: CalendarDates.text(at(from, day: day)), end: CalendarDates.text(at(to, day: day)))
            event.calendarTitle = account
            if !own { event.isOwn = false; event.editable = false; event.hasOtherAttendees = true }
            if meet { event.meetURL = "https://meet.google.com/abc-defg-hij"; event.hasOtherAttendees = true }
            return event
        }
        let mail = event("Correos de la tienda", 8, 9), payments = event("Conectar pagos", 10, 13)
        calendar.events = [mail, event("Reunión diaria", 9.5, 10, own: false, meet: true), payments, event("Comer", 14, 15, own: false), event("Práctica 4 de Danza", 15.5, 17),
            event("Llamar al gestor", 17.5, 18), event("Fútbol", 19, 20, own: false),
            event("Historia de la Moda", 9, 11, day: 1), event("Tutoría", 12, 13, day: 1, own: false), event("Presentación", 16, 17.5, day: 1),
            event("Clase de Danza", 9, 11, day: 2, own: false), event("Revisión de gastos", 11.5, 12.5, day: 2), event("Cena de Navidad", 21, 23, day: 3, own: false),
            event("Capítulo 4", 10, 11.5, day: 4), event("Planificar la semana", 18, 18.5, day: 6)]
        clock.pinned = at(8.05); try runtime.commands.startPrepared(runtime.calendar.preparedSession(mail))
        clock.pinned = at(8.9); try runtime.commands.finish(); if runtime.sessions.snapshot().active != nil { try runtime.commands.finish() }
        clock.pinned = nil
    }
}
