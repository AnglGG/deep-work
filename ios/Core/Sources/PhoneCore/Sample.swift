import Foundation
import TasksDomain

extension Agenda {
    /// The prototype's week, on the week of `now`.
    public static func sample(now: Date, _ calendar: Calendar) -> Agenda {
        let today = Day(now, calendar), monday = today.monday(calendar), offset = today.weekday(calendar) - 1
        var tasks: [TaskEntry] = [], blocks: [Block] = []
        // Whole days start at today and wrap, so today always has the prototype's Monday.
        func date(_ d: Int, _ h: Double) -> Date { monday.adding((d + offset) % 7, calendar).at(minutes: Int((h * 60).rounded()), calendar) }
        func own(_ d: Int, _ id: String, _ title: String, _ project: String, _ s: Double, _ e: Double, _ steps: [(String, String, Bool)] = []) {
            let start = date(d, s), end = date(d, e)
            tasks += steps.map { TaskEntry(id: $0.0, title: $0.1, project: project, done: $0.2) }
            blocks.append(Block(id: id, title: title, project: project, start: start, end: end, tasks: steps.map(\.0),
                                work: end <= now ? Work(start: start, end: end) : start <= now ? Work(start: start) : nil))
        }
        func event(_ d: Int, _ id: String, _ title: String, _ s: Double, _ e: Double, _ join: String? = nil) {
            blocks.append(Block(id: id, title: title, start: date(d, s), end: e == 24 ? Day(date(d, s), calendar).end(calendar) : date(d, e), isEvent: true, join: join.flatMap(URL.init)))
        }
        own(0, "bd", "Repasar Obra de teatro", "Universidad", 8, 9.25)
        event(0, "daily", "Daily de Tienda", 9.5, 10, "https://meet.example.com/daily")
        own(0, "pagos", "Conectar pagos", "Tienda", 10, 13, [("k1", "Webhook de Stripe", true), ("k2", "Página de planes", false), ("k3", "Correo de bienvenida", false)])
        event(0, "comer", "Comer", 14, 15)
        own(0, "danza", "Práctica 4 de Danza", "Universidad", 15.5, 17)
        own(0, "gestor", "Llamar al gestor", "Personal", 17.5, 18)
        event(0, "futbol", "Fútbol", 19, 20.5)
        own(0, "arte", "Trabajo de Arte", "Universidad", 21.25, 22.75)
        event(1, "daily_20261222", "Daily de Tienda", 9.5, 10); own(1, "m1", "Página de planes", "Tienda", 10, 13); event(1, "m2", "Clase de Danza", 16, 18); own(1, "m3", "Trabajo de Arte", "Universidad", 18.5, 20.5)
        event(2, "daily_20261223", "Daily de Tienda", 9.5, 10); own(2, "x1", "Presentación de Estudio", "Estudio", 10.5, 14); own(2, "x2", "Correos", "Tienda", 16, 17)
        own(3, "j1", "Presentación de Estudio", "Estudio", 9, 11); event(3, "j2", "Cena de Nochebuena", 20.5, 24)
        event(4, "v1", "Navidad en familia", 13, 18)
        own(5, "s1", "Ideas para el blog", "Personal", 11, 13)
        own(6, "g1", "Plan de la semana", "Personal", 19, 20)
        func task(_ id: String, _ title: String, _ project: String, _ due: Int? = nil, _ link: String? = nil, _ origin: String? = "todoist") { tasks.append(TaskEntry(id: id, title: title, project: project, due: due.map { today.adding($0, calendar) }, link: link.flatMap(URL.init), origin: origin)) }
        task("a", "Entregar la práctica de Historia de la Moda", "Universidad", 1); task("b", "Revisar fotos del otoño", "Tienda", 0, "https://example.com/pr/214", "notion")
        task("c", "Preparar la presentación de Estudio", "Estudio", 3, nil, "notion"); task("d", "Pagar la cuota del gimnasio", "Personal", 4)
        task("f", "Mirar la factura de la luz", "Personal", -3, nil, "reminders"); task("i", "Corregir la memoria de Danza", "Universidad", 14)
        task("g", "Fotos y textos de la web", "Estudio", nil, nil, "notion"); task("h", "Preparar los pedidos antes del viernes", "Tienda"); task("e", "Ideas para el blog", "Personal")
        for (id, priority, bucket, worked) in [("b", 1, TaskBucket?.none, Int?.none), ("g", 2, .doing, 50), ("e", nil, .someday, nil), ("h", nil, .waiting, nil)] as [(String, Int?, TaskBucket?, Int?)] {
            guard let i = tasks.firstIndex(where: { $0.id == id }) else { continue }
            tasks[i].priority = priority; tasks[i].bucket = bucket; tasks[i].worked = worked
        }
        var agenda = Agenda(tasks: tasks, blocks: blocks, reminders: [
            Reminder(id: "marta", title: "Cumpleaños de Marta", day: today.adding(3, calendar), yearly: true),
            Reminder(id: "practica", title: "Entrega de la Práctica 3", day: today, minutes: 23 * 60 + 59),
            Reminder(id: "seguro", title: "Renovar el seguro del coche", day: today.adding(14, calendar)),
        ])
        func free(_ id: String, _ title: String, _ project: String, _ priority: Int?, _ backlog: Bool = false, _ about: String? = nil) -> FreeTask {
            FreeTask(task: TaskEntry(id: id, title: title, project: project, priority: priority, origin: "notion"), backlog: backlog, about: about, page: URL(string: "https://example.com/\(id)"))
        }
        agenda.free = [free("n1", "Investigar si podemos enviar a otro país con el mismo transportista", "Tienda", 1, false, "Pedir precio a tres transportistas y comparar plazos.\n• Portugal\n• Francia"),
                       free("n2", "Fotos del catálogo de primavera", "Tienda", 1), free("n3", "Ordenar las plantillas de correo", "Estudio", 2), free("n4", "Rediseñar la página de inicio", "Tienda", 2, true),
                       free("n5", "Probar otra pasarela de pago", "Tienda", 3, true), free("n6", "Ideas para el escaparate", "Estudio", nil, true)]
        return agenda
    }
}
