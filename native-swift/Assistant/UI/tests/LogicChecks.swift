import AppKit
import AssistantDomain
@testable import AssistantUI

func lines(_ item: String, in reply: AssistantReply, _ flow: AssistantFlow) -> [String] {
    let wording = ProposalWording(context: context(flow), places: places)
    return wording.targets(reply.proposal!.items.first { $0.id == item }!).map { $0.place + "  " + $0.text }
}

func wordingChecks(_ checks: Checks) throws {
    try checks.expect("fixture replies parse with their rejections",
                      tomorrowReply.proposal?.items.map(\.id) == ["p1", "p2", "p3", "p4"]
                        && tomorrowReply.proposal?.rejected.map(\.id) == ["p6", "p5"],
                      String(describing: tomorrowReply.proposal?.rejected))
    try checks.expect("move within the day names calendar, both times and the untouched origin",
                      lines("p1", in: tomorrowReply, .organizeTomorrow) == [
                        "Notion Budgy · Budgy  no cambia",
                        "Google · Budgy  mueve el bloque «Diseño» de 9:00–10:30 a 11:00–12:30"],
                      lines("p1", in: tomorrowReply, .organizeTomorrow).joined(separator: " | "))
    try checks.expect("create names the calendar that receives new blocks",
                      lines("p2", in: tomorrowReply, .organizeTomorrow) == [
                        "Notion · Universidad  no cambia", "Google · Deep Work  crea un bloque mañana 9:00–10:30"])
    try checks.expect("split creates two subtasks in the origin and two blocks in Google",
                      lines("p3", in: tomorrowReply, .organizeTomorrow) == [
                        "Notion · Universidad  crea 2 subtareas: «Práctica 4 · enunciado» y «Práctica 4 · código»",
                        "Google · Deep Work  crea 2 bloques (60 min y 60 min)"])
    try checks.expect("changing the day removes the task's own unstarted block of the old day",
                      lines("p4", in: replanReply, .replan) == [
                        "Todoist · Personal  día → mañana",
                        "Google · Personal  quita el bloque sin empezar de hoy 18:00–18:30"],
                      lines("p4", in: replanReply, .replan).joined(separator: " | "))
    try checks.expect("a day change without blocks leaves Google unchanged",
                      lines("p4", in: tomorrowReply, .organizeTomorrow) == [
                        "Todoist · Personal  día → mañana", "Google Calendar  no cambia"])
    try checks.expect("labels follow the origin: Todoist tag, Notion status",
                      lines("p3", in: closeReply, .closeDay) == [
                        "Todoist · Personal  pasa a Esperando (etiqueta esperando)", "Google Calendar  no cambia"]
                        && lines("p3", in: inboxReply, .inbox).first == "Notion · Personal  estado Algún día")
    try checks.expect("complete only changes the origin",
                      lines("p3", in: replanReply, .replan) == ["Todoist · Personal  marca la tarea como hecha", "Google Calendar  no cambia"])
    let removal = ProposalParser.parse("""
        {"items":[{"id":"d1","kind":"deleteOwnBlock","blockID":"b-correo","summary":"Quitar «Responder a Lucía»","destination":"Google"}]}
        """, context: context(.replan))
    try checks.expect("removing an own block says so and leaves the origin alone",
                      lines("d1", in: removal, .replan) == ["Todoist · Personal  no cambia",
                        "Google · Personal  quita el bloque «Responder a Lucía» de hoy 18:00–18:30 (creado por Deep Work)"],
                      lines("d1", in: removal, .replan).joined(separator: " | "))
    let wording = ProposalWording(context: context(.organizeTomorrow), places: places)
    try checks.expect("days far away use the Spanish short date", wording.day(text: "2026-11-12") == "jue 12 nov",
                      wording.day(text: "2026-11-12"))
    let parts = closingParts(closeText)
    try checks.expect("the Cierre keeps two sentences of summary and one open question",
                      parts.question == "¿Qué te frenó después de comer?"
                        && parts.summary == "Hoy tenías 3 h 30 de profundo previsto y has hecho 1 h 40. Avanzaste «Práctica 4», pero la tarde se fue en el iPhone.")
    try checks.expect("a reply without a question stays whole", closingParts("Buen día.").question == nil)
}

func listChecks(_ checks: Checks) throws {
    let list = ProposalList(frame: NSRect(x: 0, y: 0, width: 380, height: 10))
    _ = host(list, dark: false)
    var saved: [[String]] = [], discarded = 0, undone = 0
    list.onSave = { saved.append($0.map(\.id)) }
    list.onDiscard = { discarded += 1 }
    list.onUndo = { undone += 1 }
    list.show(tomorrowReply.proposal, context: context(.organizeTomorrow), places: places)
    try checks.expect("every change starts ticked and can be saved", list.checked == ["p1", "p2", "p3", "p4"] && list.canSave)
    list.checks["p1"]!.performClick(nil)
    try checks.expect("unticking a requirement blocks what depends on it",
                      list.blocked == ["p2": "depende de «Mover «Diseño» a las 11:00»"], String(describing: list.blocked))
    try checks.expect("Guardar is disabled and says which change depends on which",
                      !list.buttons["save"]!.isEnabled && list.saveExplanation
                        == "Guardar desactivado — «Práctica 4» a primera hora: depende de «Mover «Diseño» a las 11:00»"
                        && list.texts.contains("depende de «Mover «Diseño» a las 11:00»"), list.saveExplanation ?? "nil")
    list.buttons["save"]!.performClick(nil); list.save()
    try checks.expect("a blocked list never reaches onSave", saved.isEmpty)
    list.checks["p2"]!.performClick(nil)
    try checks.expect("unticking the dependent too unblocks the rest", list.blocked.isEmpty && list.canSave)
    list.buttons["save"]!.performClick(nil)
    try checks.expect("Guardar hands over the ticked items in order", saved == [["p3", "p4"]], String(describing: saved))
    list.checks["p1"]!.performClick(nil); list.checks["p2"]!.performClick(nil)
    list.buttons["save"]!.performClick(nil)
    try checks.expect("all ticked again saves all four", saved.last == ["p1", "p2", "p3", "p4"])
    list.buttons["discard"]!.performClick(nil)
    try checks.expect("Descartar fires onDiscard", discarded == 1)
    try checks.expect("parser rejections stay visible in text",
                      list.texts.contains("p5: cae encima de un evento o una rutina")
                        && list.texts.contains("p6: la IA no borra ni archiva tareas"), list.texts.joined(separator: " | "))
    try checks.expect("origins are named in text next to their dot",
                      list.texts.contains("Notion Budgy · Budgy  no cambia") && list.texts.contains("Eventos y rutinas no cambian · Se puede deshacer"))
    list.saving = .saving
    try checks.expect("while saving nothing can be ticked or saved",
                      !list.canSave && !list.checks["p1"]!.isEnabled && list.buttons["save"]!.title == "Guardando…")

    // Guardado a medias, error per item and undo no longer possible.
    let replan = ProposalList(frame: NSRect(x: 0, y: 0, width: 380, height: 10))
    replan.onUndo = { undone += 1 }
    replan.show(replanReply.proposal, context: context(.replan), places: places)
    replan.saving = .saved(["p1": .failed("Google no responde (sin conexión)"), "p2": .waiting(on: "p1"),
                            "p3": .cannotUndo(origin: "Todoist"), "p4": .applied])
    try checks.expect("half-saved list reports counts, errors, waits and lost undo",
                      replan.texts.contains("Guardado a medias: 2 de 4") && replan.texts.contains("Error: Google no responde (sin conexión)")
                        && replan.texts.contains("En espera de «Adelantar «Práctica 4» a las 13:00»")
                        && replan.texts.contains("No se puede deshacer: cambió en Todoist"), replan.texts.joined(separator: " | "))
    replan.buttons["undo"]!.performClick(nil)
    try checks.expect("Deshacer fires onUndo", undone == 1)
    replan.saving = .saved(["p1": .applied, "p2": .applied, "p3": .applied, "p4": .applied])
    try checks.expect("a whole save says it can be undone", replan.texts.contains("Guardado · Se puede deshacer"))

    // Cierre: pending of today, overdue and due today never ticked by default.
    let close = ProposalList(frame: NSRect(x: 0, y: 0, width: 380, height: 10))
    var moved: [[String]] = []
    close.onMoveToTomorrow = { moved.append($0) }
    close.show(closeReply.proposal, context: context(.closeDay), places: places)
    let pending = close.pending
    try checks.expect("the Cierre lists every pending task of today with why",
                      pending.map { $0.id + ":" + $0.note } == ["t-practica:15:00–17:00", "t-factura:atrasada", "t-memoria:vence hoy",
                                                                "t-correo:18:00–18:30", "t-compra:sin hora"],
                      pending.map { $0.id + ":" + $0.note }.joined(separator: ","))
    try checks.expect("only what the AI moves is ticked, never the overdue one", close.pendingChecked == ["t-compra"])
    try checks.expect("moves to tomorrow fold into the pending list", close.visibleItems.map(\.id) == ["p3"])
    try checks.expect("the action counts the ticked tasks", close.buttons["tomorrow"]!.title == "Pasar 1 a mañana")
    close.checks["pending:t-correo"]!.performClick(nil)
    try checks.expect("ticking another updates the count", close.buttons["tomorrow"]!.title == "Pasar 2 a mañana")
    close.buttons["tomorrow"]!.performClick(nil)
    try checks.expect("Pasar a mañana hands over the ticked tasks", moved == [["t-correo", "t-compra"]], String(describing: moved))
    try checks.expect("the Cierre list has no table: only stacked rows", !hasTable(close))
}

func hasTable(_ view: NSView) -> Bool { view is NSTableView || view.subviews.contains(where: hasTable) }

func styleChecks(_ checks: Checks) throws {
    func luminance(_ color: NSColor) -> CGFloat {
        let value = color.usingColorSpace(.sRGB)!
        func channel(_ c: CGFloat) -> CGFloat { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(value.redComponent) + 0.7152 * channel(value.greenComponent) + 0.0722 * channel(value.blueComponent)
    }
    func ratio(_ a: NSColor, _ b: NSColor) -> CGFloat {
        let (x, y) = (luminance(a), luminance(b)); return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
    var worst: [String] = []
    for dark in [false, true] {
        func pick(_ name: String) -> NSColor { dark ? AssistantStyle.pairs[name]!.dark : AssistantStyle.pairs[name]!.light }
        for text in ["foreground", "muted", "error"] { for surface in ["background", "soft"] where ratio(pick(text), pick(surface)) < 4.5 {
            worst.append("\(dark) \(text)/\(surface) \(ratio(pick(text), pick(surface)))")
        } }
        for border in ["proposal", "todoist", "notion", "budgy", "google"] where ratio(pick(border), pick("background")) < 3 {
            worst.append("\(dark) \(border) \(ratio(pick(border), pick("background")))")
        }
        if ratio(pick("background"), pick("foreground")) < 4.5 { worst.append("primary button text") }
    }
    try checks.expect("text ≥ 4.5:1 and informative borders and dots ≥ 3:1 in both themes", worst.isEmpty, worst.joined(separator: ", "))
}
