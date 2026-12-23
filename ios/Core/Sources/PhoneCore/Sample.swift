import Foundation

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
        own(0, "bd", "Repasar Bases de datos", "Universidad", 8, 9.25)
        event(0, "daily", "Daily de CutMax", 9.5, 10, "https://meet.example.com/daily")
        own(0, "pagos", "Conectar pagos", "CutMax", 10, 13, [("k1", "Webhook de Stripe", true), ("k2", "Página de planes", false), ("k3", "Correo de bienvenida", false)])
        event(0, "comer", "Comer", 14, 15)
        own(0, "redes", "Práctica 4 de Redes", "Universidad", 15.5, 17)
        own(0, "gestor", "Llamar al gestor", "Personal", 17.5, 18)
        event(0, "futbol", "Fútbol", 19, 20.5)
        own(0, "tfg", "Memoria del TFG", "Universidad", 21.25, 22.75)
        event(1, "d1", "Daily de CutMax", 9.5, 10); own(1, "m1", "Página de planes", "CutMax", 10, 13); event(1, "m2", "Clase de Redes", 16, 18); own(1, "m3", "Memoria del TFG", "Universidad", 18.5, 20.5)
        event(2, "d2", "Daily de CutMax", 9.5, 10); own(2, "x1", "Presentación de Budky", "Budky", 10.5, 14); own(2, "x2", "Correos", "CutMax", 16, 17)
        own(3, "j1", "Presentación de Budky", "Budky", 9, 11); event(3, "j2", "Cena de Nochebuena", 20.5, 24)
        event(4, "v1", "Navidad en familia", 13, 18)
        own(5, "s1", "Ideas para el blog", "Personal", 11, 13)
        own(6, "g1", "Plan de la semana", "Personal", 19, 20)
        func task(_ id: String, _ title: String, _ project: String, _ due: Int? = nil, _ link: String? = nil) { tasks.append(TaskEntry(id: id, title: title, project: project, due: due.map { today.adding($0, calendar) }, link: link.flatMap(URL.init))) }
        task("a", "Entregar la práctica de Sistemas Operativos", "Universidad", 1); task("b", "Revisar PR de marketing", "CutMax", 0, "https://example.com/pr/214")
        task("c", "Preparar la presentación de Budky", "Budky", 3); task("d", "Pagar la cuota del gimnasio", "Personal", 4)
        task("f", "Mirar la factura de la luz", "Personal", -3); task("i", "Anonimizar los datos del TFG", "Universidad", 14)
        task("g", "Guías y bancos de frases", "Budky"); task("h", "Comprimir los vídeos antes de subirlos", "CutMax"); task("e", "Ideas para el blog", "Personal")
        return Agenda(tasks: tasks, blocks: blocks, reminders: [
            Reminder(id: "marta", title: "Cumpleaños de Marta", day: today.adding(3, calendar), yearly: true),
            Reminder(id: "practica", title: "Entrega de la Práctica 3", day: today, minutes: 23 * 60 + 59),
            Reminder(id: "seguro", title: "Renovar el seguro del coche", day: today.adding(14, calendar)),
        ])
    }
}
