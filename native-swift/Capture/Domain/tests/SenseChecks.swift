import Foundation
import CaptureDomain

/// What he says whole: when it is worth reading again, and what is taken of the answer.
func senseChecks(_ checks: Checks) throws {
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
    let now = ISO8601DateFormatter().date(from: "2027-01-02T19:00:00Z")!, bilbao = [CaptureSense.Plan(name: "Bilbao", day: "2027-01-07")]
    let long = "Tengo que pensar lo de Bilbao, porque me voy el 7 a la cena de las 21:00 y no sé todavía cómo ir"
    try checks.check("Worth reading: a long one, one with several days, and one that names a plan; not what the field understands",
        [long, "Ana viene del 4 al 6", "para lo de bilbao, el cargador"].allSatisfy { CaptureSense.isWorth($0, plans: ["Bilbao"]) }
        && !["Llamar a Marta mañana a las 10", "Comprar pan", "Bilbao", "Cumpleaños de Luis el 14 de marzo"].contains { CaptureSense.isWorth($0, plans: ["Bilbao"]) } && !CaptureSense.isWorth("el cargador para Bilbao", plans: []))
    let asked = String(decoding: try CaptureSense.question("hola", now: now, calendar: calendar, plans: bilbao), as: UTF8.self)
    try checks.check("It is asked with the day it is and what he has ahead", asked.contains("sábado 2027-01-02") && asked.contains("\"nombre\":\"Bilbao\""))
    func answer(_ text: String) -> CaptureSense? { CaptureSense.answer(Data(text.utf8), now: now, calendar: calendar, plans: bilbao) }
    let whole = answer("""
    {"planes":[{"nombre":"Vitoria","dia":"2027-01-05","hasta":null},{"nombre":"Ayer","dia":"2027-01-01","hasta":null},{"nombre":"Nada","dia":"2027-02-31","hasta":null}],
     "citas":[{"titulo":"Cena","dia":"2027-01-07","hora":"21:00","minutos":120,"plan":"bilbao"},{"titulo":"Médico","dia":"2026-12-01","hora":"10:00","minutos":60,"plan":null}],
     "tareas":[{"titulo":"Cómo ir","dia":null,"plan":"Bilbao"},{"titulo":"Pan","dia":"2026-01-01","plan":"Lisboa"}]}
    """)
    try checks.check("Only what can be: a day gone by or that does not exist is left out, and nothing he said is lost", whole?.plans.map(\.name) == ["Vitoria"] && whole?.events == [.init(title: "Cena", day: "2027-01-07", time: "21:00", minutes: 120, plan: "Bilbao")]
        && whole?.tasks == [.init(title: "Cómo ir", plan: "Bilbao"), .init(title: "Pan"), .init(title: "Médico")])
    try checks.check("What is no answer is none", answer("no sé") == nil && answer("{}") == nil && answer("{\"planes\":[],\"citas\":[],\"tareas\":[]}") == nil)
    try checks.check("Its key only goes where nobody reads it on the way", CaptureReader(url: "http://a.example/x", key: "k").request(Data()) == nil && CaptureReader(url: "https://a.example/x", key: "k").request(Data())?.value(forHTTPHeaderField: "Authorization") == "Bearer k")
}
