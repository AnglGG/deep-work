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
    // S4: «Organizar mañana» only sends tomorrow's blocks; the list still learns today's from `places.blocks`.
    let tomorrowMove = ProposalParser.parse("""
        {"items":[{"id":"m1","kind":"setDue","taskID":"t-correo","due":"2026-11-09","summary":"Pasar «Responder a Lucía» a mañana","destination":"Todoist"}]}
        """, context: context(.organizeTomorrow))
    var allBlocks = places; allBlocks.blocks = fixtureInput().blocks
    let moveLines = ProposalWording(context: context(.organizeTomorrow), places: allBlocks)
        .targets(tomorrowMove.proposal!.items[0]).map { $0.place + "  " + $0.text }
    try checks.expect("moving a task to tomorrow names today's blocks it removes even when the context only has tomorrow's",
                      moveLines == ["Todoist · Personal  día → mañana", "Google · Personal  quita el bloque sin empezar de hoy 18:00–18:30"]
                        && lines("m1", in: tomorrowMove, .organizeTomorrow) == ["Todoist · Personal  día → mañana", "Google Calendar  no cambia"],
                      moveLines.joined(separator: " | "))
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
    try checks.expect("parser rejections stay visible, named by their change and never by an internal id",
                      list.texts.contains("«Responder a Lucía tras comer»: cae encima de un evento o una rutina")
                        && list.texts.contains("«Borrar «Comprar regalo»»: una tarea solo se borra si la pides borrar")
                        && !list.texts.contains { $0.hasPrefix("p5") || $0.contains("deleteTask") }, list.texts.joined(separator: " | "))
    try checks.expect("each row's right column is a type mark and the time or state, not the AI's summary",
                      list.texts.contains { $0.hasPrefix("＋ ") || $0.hasPrefix("→ ") || $0.hasPrefix("✕ ") }
                        && !list.texts.contains("Responder a Lucía tras comer"), list.texts.joined(separator: " | "))
    let edits = ProposalParser.parse("```json\n{\"items\":[" + #"{"id":"r","kind":"rename","taskID":"t-factura","title":"Pagar la luz","summary":"Renombrar","destination":"Todoist"},"#
        + #"{"id":"m","kind":"moveBlock","blockID":"b-diseno","start":"2026-11-09T11:00:00+01:00","end":"2026-11-09T13:00:00+01:00","summary":"Alargar","destination":"Google"}"#
        + "]}\n```", context: list.wording!.context).proposal
    let briefs = (edits?.items ?? []).map(list.wording!.brief)
    try checks.expect("a rename shows the new name and a move that changes length shows both spans",
                      briefs == ["✎ → «Pagar la luz»", "→ 9:00–10:30 → 11:00–13:00"], "\(briefs) \(edits?.rejected ?? [])")
    let event = ProposalParser.parse("```json\n{\"items\":[" + #"{"id":"v","kind":"createEvent","title":"Presentación","start":"2026-12-30T10:00:00+01:00","end":"2026-12-30T11:00:00+01:00","summary":"Apuntar","destination":"Google"}"#
        + "]}\n```", context: list.wording!.context).proposal?.items ?? []
    let eventBrief = event.map(list.wording!.brief).first ?? "", eventLine = list.wording!.destination(event)
    try checks.expect("a new event shows its day and hours and says it is created in the calendar",
                      eventBrief.hasPrefix("＋ evento ") && eventBrief.contains("10:00–11:00")
                        && eventLine == "Google «Deep Work»: se crea el evento «Presentación». Puedes deshacerlo justo después.",
                      eventBrief + " | " + eventLine)
    let destination = list.wording!.destination(list.saveBatch)
    try checks.expect("one line says what is written in each calendar and origin and what does not change",
                      destination == "Google «Budgy»: 1 movido. Google «Deep Work»: 3 bloques nuevos. Notion: 2 subtareas nuevas en «Práctica 4». "
                        + "Todoist: «Factura de la luz» pasa a mañana. Notion Budgy: sin cambios. Puedes deshacerlo justo después."
                        && list.texts.contains(destination), destination)
    try checks.expect("rows name the task, what changes and the dependency; VoiceOver hears every place",
                      list.texts.contains("Práctica 4") && list.texts.contains("＋ mañana 9:00–10:30") && list.texts.contains("→ 9:00 → 11:00")
                        && list.texts.contains("necesita mover «Diseño»") && list.buttons["save"]!.title == "Guardar 4 marcadas"
                        && (list.checks["p1"]!.accessibilityHelp() ?? "").contains("Google · Budgy: mueve el bloque «Diseño» de 9:00–10:30 a 11:00–12:30"),
                      list.texts.joined(separator: " | "))
    let dates = ProposalList(frame: NSRect(x: 0, y: 0, width: 380, height: 10))
    dates.show(foldedCloseReply.proposal, context: context(.closeDay), places: places)
    try checks.expect("only date changes say so in one sentence", dates.wording!.destination(dates.saveBatch)
                        == "Se cambia la fecha en Todoist. Puedes deshacerlo justo después.", dates.wording!.destination(dates.saveBatch))
    list.saving = .saving
    try checks.expect("while saving nothing can be ticked or saved",
                      !list.canSave && !list.checks["p1"]!.isEnabled && list.buttons["save"]!.title == "Guardando…")

    // Guardado a medias, error per item and undo no longer possible.
    let replan = ProposalList(frame: NSRect(x: 0, y: 0, width: 380, height: 10))
    replan.onUndo = { undone += 1 }
    replan.show(replanReply.proposal, context: context(.replan), places: places)
    replan.save()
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
    try checks.expect("each pending row says what keeps it and what moving it does",
                      pending.map { ($0.badge ?? "-") + "|" + $0.change } == ["-|→ mañana · quedan 20 min", "atrasada · del jueves|→ mañana",
                        "vence hoy|→ mañana: pasaría la fecha límite", "-|→ mañana · 18:00–18:30", "-|→ mañana, sin hora"],
                      pending.map { ($0.badge ?? "-") + "|" + $0.change }.joined(separator: ","))
    try checks.expect("moves to tomorrow fold into the pending list", close.visibleItems.map(\.id) == ["p3"])
    try checks.expect("the action counts the ticked tasks", close.buttons["tomorrow"]!.title == "Pasar 1 marcada")
    close.checks["pending:t-correo"]!.performClick(nil)
    try checks.expect("ticking another updates the count", close.buttons["tomorrow"]!.title == "Pasar 2 marcadas")
    close.buttons["tomorrow"]!.performClick(nil)
    try checks.expect("Pasar a mañana hands over the ticked tasks", moved == [["t-correo", "t-compra"]], String(describing: moved))
    try checks.expect("the Cierre list has no table: only stacked rows", !hasTable(close))

    // S1 + S3: folded moves keep their dependencies and say what they write.
    let chained = chainedCloseReply
    let chain = ProposalList(frame: NSRect(x: 0, y: 0, width: 380, height: 10))
    var chainMoved: [[String]] = [], chainSaved: [[String]] = []
    chain.onMoveToTomorrow = { chainMoved.append($0) }
    chain.onSave = { chainSaved.append($0.map(\.id)) }
    chain.show(chained.proposal, context: context(.closeDay), places: places)
    try checks.expect("a visible change whose requirement is ticked in the pending list can be saved",
                      chain.visibleItems.map(\.id) == ["p3"] && chain.blocked.isEmpty && chain.canSave
                        && chain.buttons["tomorrow"]!.isEnabled, String(describing: chain.blocked))
    try checks.expect("a ticked folded move says what it writes in its origin and in Google",
                      chain.texts.contains { $0.contains("Google «Personal»: se quita el bloque de «Responder a Lucía».") && $0.contains("Todoist: «Responder a Lucía» pasa a mañana") }
                        && (chain.checks["pending:t-correo"]!.accessibilityHelp() ?? "").contains("Google · Personal: quita el bloque sin empezar de hoy 18:00–18:30"),
                      chain.texts.joined(separator: " | "))
    chain.checks["pending:t-compra"]!.performClick(nil)
    chain.buttons["tomorrow"]!.performClick(nil); chain.moveToTomorrow()
    try checks.expect("Pasar a mañana validates folded and visible changes together",
                      chainMoved.isEmpty && !chain.buttons["tomorrow"]!.isEnabled && !chain.canSave
                        && chain.texts.contains("Pasar a mañana desactivado — Pasar «Responder a Lucía» a mañana: depende de «Pasar «Comprar regalo» a mañana»"),
                      chain.texts.joined(separator: " | "))
    chain.checks["pending:t-compra"]!.performClick(nil)
    chain.buttons["tomorrow"]!.performClick(nil); chain.buttons["save"]!.performClick(nil)
    try checks.expect("once the requirement is ticked again both actions go through",
                      chainMoved == [["t-correo", "t-compra"]] && chainSaved.count == 1 && chainSaved[0].first == "p3"
                        && Set(chainSaved[0]).isSuperset(of: chain.foldedItems.values.map(\.id)), String(describing: chainSaved))

    let independent = ProposalList(frame: NSRect(x: 0, y: 0, width: 380, height: 10))
    independent.show(independentCloseReply.proposal, context: context(.closeDay), places: places)
    independent.setPending("t-correo", true); independent.setPending("t-compra", false)
    var independentSaved = 0; independent.onSave = { _ in independentSaved += 1 }; independent.save()
    try checks.expect("«Guardar» is blocked when a folded change in its batch misses its requirement",
                      !independent.canSave && independentSaved == 0, String(describing: independent.blocked))
    let unfolded = ProposalList(frame: NSRect(x: 0, y: 0, width: 380, height: 10))
    unfolded.show(closeReply.proposal, context: context(.closeDay), places: places)
    unfolded.setPending("t-memoria", true); unfolded.save()
    try checks.expect("a ticked pending task with no folded change is not reported as sent by «Guardar»",
                      !unfolded.sent.contains("t-memoria"), String(describing: unfolded.sent))
    // «Guardar» sends a change with the folded requirements it was validated with; results cover only what was sent.
    let sentOnly = ProposalList(frame: NSRect(x: 0, y: 0, width: 380, height: 10))
    sentOnly.show(closeReply.proposal, context: context(.closeDay), places: places)
    sentOnly.moveToTomorrow()
    sentOnly.saving = .saved(["t-compra": .failed("error")])
    try checks.expect("after only «Pasar a mañana» the visible changes are not reported as saved",
                      sentOnly.texts.contains("No se guarda") && !sentOnly.texts.contains("Guardado")
                        && sentOnly.texts.contains { $0.hasPrefix("Guardado a medias: ") && $0.hasSuffix(" de \(sentOnly.pending.filter { sentOnly.sent.contains($0.id) }.count)") },
                      sentOnly.texts.joined(separator: " | "))

    // S2: a Cierre with only folded changes still locks, reports and undoes.
    let only = ProposalList(frame: NSRect(x: 0, y: 0, width: 380, height: 10))
    var onlyMoved = 0, onlyUndone = 0
    only.onMoveToTomorrow = { _ in onlyMoved += 1 }
    only.onUndo = { onlyUndone += 1 }
    only.show(foldedCloseReply.proposal, context: context(.closeDay), places: places)
    try checks.expect("only folded changes still offer Descartar", only.visibleItems.isEmpty && only.buttons["discard"] != nil
                        && only.buttons["save"] == nil)
    only.saving = .saving
    only.checks["pending:t-correo"]!.performClick(nil); only.setPending("t-correo", true)
    only.buttons["tomorrow"]!.performClick(nil); only.moveToTomorrow()
    try checks.expect("while saving the pending list cannot be ticked or sent again",
                      onlyMoved == 0 && only.pendingChecked == ["t-compra"] && !only.checks["pending:t-compra"]!.isEnabled
                        && !only.buttons["tomorrow"]!.isEnabled)
    only.saving = .editing; only.moveToTomorrow()
    only.saving = .saved(["t-compra": .failed("Todoist no responde")])
    only.buttons["tomorrow"]?.performClick(nil)
    only.buttons["undo"]?.performClick(nil)
    try checks.expect("after saving only folded changes the list reports the error and offers Deshacer",
                      onlyMoved == 1 && onlyUndone == 1 && only.texts.contains("Guardado a medias: 0 de 1")
                        && only.texts.contains("Error: Todoist no responde"), only.texts.joined(separator: " | "))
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
    // Both themes: every token resolves in the appearance it is drawn in.
    for appearance in [NSAppearance(named: .aqua)!, NSAppearance(named: .darkAqua)!] {
        appearance.performAsCurrentDrawingAppearance {
            let theme = appearance.name == .darkAqua ? "dark " : ""
            let texts = ["foreground": AssistantStyle.foreground, "muted": AssistantStyle.muted, "error": AssistantStyle.error,
                         "badge": AssistantStyle.badge, "chip": AssistantStyle.chip]
            let surfaces = ["background": AssistantStyle.background, "white": AssistantStyle.white, "soft": AssistantStyle.soft,
                            "surface": AssistantStyle.surface]
            for (text, color) in texts { for (surface, fill) in surfaces where ratio(color, fill) < 4.5 { worst.append("\(theme)\(text)/\(surface) \(ratio(color, fill))") } }
            let borders = ["proposal": AssistantStyle.proposal, "todoist": AssistantStyle.origin("Todoist"), "notion": AssistantStyle.origin("Notion"),
                           "budgy": AssistantStyle.origin("Notion Budgy"), "google": AssistantStyle.google]
            for (name, color) in borders where ratio(color, AssistantStyle.white) < 3 || ratio(color, AssistantStyle.background) < 3 { worst.append(theme + name) }
            if ratio(AssistantStyle.onPrimary, AssistantStyle.primary) < 4.5 { worst.append(theme + "primary button text") }
            if ratio(AssistantStyle.placeholder, AssistantStyle.white) < 3 { worst.append(theme + "placeholder") }
        }
    }
    try checks.expect("text ≥ 4.5:1 and informative borders and dots ≥ 3:1", worst.isEmpty, worst.joined(separator: ", "))
}
