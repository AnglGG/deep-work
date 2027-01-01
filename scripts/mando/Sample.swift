import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import TasksDomain
import RoutinesDomain
import AppShell

/// The week the iPhone shows with `-datos ejemplo`, on the Mac: Monday 21 December 2026, 11:42.
@MainActor struct Sample {
    enum Kind: String { case ejemplo, vacio, lleno, largo }
    static let start: Date = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 11, minute: 42))!
    let kind: Kind, today = Calendar.current.startOfDay(for: Sample.start)

    func key(_ days: Int) -> String { RoutineDays.key(Calendar.current.date(byAdding: .day, value: days, to: today)!, .current) }
    func at(_ day: Int, _ hour: Double) -> Date { Calendar.current.date(byAdding: .day, value: day, to: today)!.addingTimeInterval(hour * 3600) }

    var tasks: [TaskItem] {
        var list: [TaskItem] = []
        func add(_ id: String, _ title: String, _ project: String, _ due: Int? = nil, priority: Int = 4, link: String = "") {
            var item = TaskItem(origin: .todoist, originID: id, title: title, project: project, priority: priority, due: due.map { TaskDue(date: key($0)) }, version: "1")
            if !link.isEmpty { item.notes = link }
            list.append(item)
        }
        guard kind != .vacio else { return [] }
        add("k1", "Webhook de Stripe", "CutMax"); list[0].completed = true; add("k2", "Página de planes", "CutMax"); add("k3", "Correo de bienvenida", "CutMax")
        add("a", "Entregar la práctica de Sistemas Operativos", "Universidad", 1); add("b", "Revisar PR de marketing", "CutMax", 0, link: "https://example.com/pr/214")
        add("c", "Preparar la presentación de Budky", "Budky", 3); add("d", "Pagar la cuota del gimnasio", "Personal", 4)
        add("f", "Mirar la factura de la luz", "Personal", -3); add("i", "Anonimizar los datos del TFG", "Universidad", 14)
        add("g", "Guías y bancos de frases", "Budky"); add("h", "Comprimir los vídeos antes de subirlos", "CutMax"); add("e", "Ideas para el blog", "Personal")
        if kind == .largo {
            add("l1", "Revisar con calma el contrato de colaboración con la agencia y apuntar cada duda sobre plazos, penalizaciones y derechos de imagen antes de la llamada", "CutMax", 0)
            add("l2", "Otorrinolaringología: pedir cita y llevar el informe de la última audiometría firmado", "Personal")
        }
        return list
    }

    func events(_ add: (CalendarEvent) -> Void) {
        func event(_ day: Int, _ title: String, _ from: Double, _ to: Double, own: Bool, join: String = "") {
            var value = CalendarEvent(eventID: "\(day)-\(from)", calendarID: "work", title: title, start: CalendarDates.text(at(day, from)), end: CalendarDates.text(at(day, to)))
            value.externalID = value.eventID; value.calendarTitle = "Trabajo"
            if !own { value.isOwn = false; value.editable = false; value.hasOtherAttendees = true; value.meetURL = join }
            add(value)
        }
        guard kind != .vacio else { return }
        event(0, "Repasar Bases de datos", 8, 9.25, own: true)
        event(0, "Daily de CutMax", 9.5, 10, own: false, join: "https://meet.google.com/abc-defg-hij")
        event(0, "Conectar pagos", 10, 13, own: true)
        event(0, "Comer", 14, 15, own: false); event(0, "Práctica 4 de Redes", 15.5, 17, own: true)
        event(0, "Llamar al gestor", 17.5, 18, own: true); event(0, "Fútbol", 19, 20.5, own: false)
        event(0, "Memoria del TFG", 21.25, 22.75, own: true)
        event(1, "Daily de CutMax", 9.5, 10, own: false); event(1, "Página de planes", 10, 13, own: true)
        event(1, "Clase de Redes", 16, 18, own: false); event(1, "Memoria del TFG", 18.5, 20.5, own: true)
        event(2, "Daily de CutMax", 9.5, 10, own: false); event(2, "Presentación de Budky", 10.5, 14, own: true); event(2, "Correos", 16, 17, own: true)
        event(3, "Presentación de Budky", 9, 11, own: true); event(3, "Cena de Nochebuena", 20.5, 24, own: false)
        event(4, "Navidad en familia", 13, 18, own: false); event(5, "Ideas para el blog", 11, 13, own: true); event(6, "Plan de la semana", 19, 20, own: true)
        if kind == .lleno {
            event(0, "Correos", 13, 13.5, own: true); event(0, "Revisar anuncios", 13.5, 14, own: true); event(0, "Factura de noviembre", 15, 15.25, own: true)
            event(0, "Llamada con Pablo", 15.75, 16.5, own: false); event(0, "Recados", 18, 19, own: true); event(0, "Cena", 20.5, 21.25, own: false)
        }
        if kind == .largo { event(0, "Preparar la reunión trimestral con el equipo de marketing y ventas de toda España", 13, 13.5, own: true) }
    }

    /// What was worked this morning, through the app's own commands: one block done and the one running with its steps.
    func work(_ fixture: OrganizerFixture) throws {
        guard kind != .vacio else { return }
        func own(_ title: String) -> CalendarEvent { fixture.service.events.first { $0.title == title }! }
        try fixture.finishedSession(from: own("Repasar Bases de datos"), at(0, 8), at(0, 9.25))
        let running = own("Conectar pagos"), saved = fixture.clock.now
        fixture.organizer.state.blockTasks[running.eventID] = ["k1", "k2", "k3"].map { BlockTask(taskID: fixture.taskID($0), minutes: 0, outcome: $0 == "k1" ? "complete" : nil) }
        fixture.organizer.saveState()
        fixture.clock.now = at(0, 10).timeIntervalSince1970 * 1000
        fixture.organizer.startBlock(running.eventID)
        fixture.clock.now = saved
        fixture.app.refresh()
    }
}
