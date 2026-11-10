import AppKit
import AssistantDomain
@testable import AssistantUI

func composerChecks(_ checks: Checks) throws {
    let composer = AIComposer(frame: NSRect(x: 0, y: 0, width: 400, height: 720))
    _ = host(composer, dark: false)
    var sent: [(AssistantFlow, AssistantFlow, [AssistantMessage])] = [], cancelled = 0, hidden = 0, chosen: [AssistantFlow] = []
    composer.onSend = { sent.append(($0, $1.flow, $2)) }
    composer.onCancel = { cancelled += 1 }
    composer.onHide = { hidden += 1 }
    composer.onChooseFlow = { chosen.append($0) }
    var asked: [String] = [], fresh = 0, reopened: [AIConversation] = []
    composer.onAsk = { asked.append($0) }; composer.onNewConversation = { fresh += 1 }; composer.onReopen = { reopened.append($0) }
    composer.starters = [AssistantStarter("Cerrar el día", dot: true, action: .flow(.closeDay)),
                         AssistantStarter("Ordenar bandeja · 6", action: .flow(.inbox)),
                         AssistantStarter("¿Qué hago ahora?", action: .ask("¿Qué hago ahora?"))]
    composer.layoutSubtreeIfNeeded()
    try checks.expect("before a conversation the panel shows «Pregúntale lo que quieras» and its chips",
                      !composer.canSend && composer.buttons["send"]?.isEnabled == false && composer.showsEmpty
                        && composer.emptyState?.chips.count == 3 && composer.emptyState?.chips[0].dot == true && composer.scroll.isHidden)
    composer.buttons["starter:1"]!.performClick(nil)
    composer.buttons["starter:2"]!.performClick(nil)
    try checks.expect("a flow chip opens its flow; a question chip asks for a free conversation",
                      chosen == [.inbox] && asked == ["¿Qué hago ahora?"] && hidden == 0)
    composer.header.compose.performClick(nil)
    try checks.expect("«Nueva conversación» asks the host for a fresh chat", fresh == 1)
    try checks.expect("the header names its icon buttons", composer.header.history.accessibilityLabel() == "Conversaciones anteriores"
                        && composer.header.compose.accessibilityLabel() == "Nueva conversación" && composer.header.frame.height == PanelHeader.height)

    composer.begin(flow: .chat, context: context(.chat), places: places)
    composer.window?.layoutIfNeeded()
    let action = composer.inputBox.action
    try checks.expect("«Enviar» sits inside the field, at its right edge, after the panel rebuilds",
                      action.map { composer.inputBox.bounds.contains($0.frame) && $0.frame.maxX == composer.inputBox.bounds.width - 11
                        && composer.field.frame.maxX < $0.frame.minX } == true)
    try checks.expect("the free chat waits for Ángel's words with the empty state", sent.isEmpty && composer.canSend && composer.showsEmpty
                        && (composer.field.placeholderAttributedString?.string ?? "") == "Pregúntale lo que quieras")
    composer.buttons["starter:2"]!.performClick(nil)
    try checks.expect("in the free chat a question chip is sent as typed", sent.count == 1 && sent[0].0 == .chat
                        && sent[0].2 == [AssistantMessage(role: .user, text: "¿Qué hago ahora?")] && !composer.showsEmpty)
    composer.receive(token: "Mirado: hoy y mañana, 9 tareas")
    composer.receive(token: " y tu actividad\nEmpieza por la Práctica 4.")
    let looking = composer.scroll.documentView!.subviews.compactMap { $0 as? ToolLine }
    try checks.expect("a streamed «Mirado:» line becomes «Ha mirado …»", looking.map(\.text) == ["Ha mirado hoy y mañana, 9 tareas y tu actividad"])
    composer.finish(AssistantReply(text: "Mirado: hoy y mañana, 9 tareas y tu actividad\nEmpieza por la Práctica 4.", proposal: nil))
    let shown = composer.scroll.documentView!.subviews
    try checks.expect("the reply shows its tool line, then the text", shown.compactMap { $0 as? ToolLine }.count == 1
                        && shown.contains { ($0 as? ReplyView)?.text == "Empieza por la Práctica 4." }
                        && !shown.contains { ($0 as? ReplyView)?.text.hasPrefix("Mirado") == true }
                        && (composer.field.placeholderAttributedString?.string ?? "") == "Pide un cambio o pregunta otra cosa")
    let replyView = shown.compactMap { $0 as? ReplyView }.last!
    try checks.expect("the reply is selectable text, never editable, with Copiar and Citar on the last reply",
                      replyView.body.isSelectable && !replyView.body.isEditable && replyView.pinned
                        && !replyView.copyButton.isHidden && !replyView.quoteButton.isHidden)
    replyView.body.setSelectedRange(NSRange(location: 12, length: 13))
    try checks.expect("selecting words shows «Citar» over them", replyView.body.selectedText == "la Práctica 4"
                        && composer.buttons["quoteSelection"]?.superview === composer.scroll.documentView)
    composer.buttons["quoteSelection"]!.performClick(nil)
    try checks.expect("«Citar» puts the selection over the field", composer.quotes == ["la Práctica 4"]
                        && composer.subviews.contains { ($0 as? QuoteStrip)?.quote == "la Práctica 4" }
                        && composer.selectionQuote == nil)
    replyView.quoteButton.performClick(nil)
    try checks.expect("«Citar» under a reply with nothing selected quotes all of it", composer.quotes == ["la Práctica 4", "Empieza por la Práctica 4."])
    (composer.subviews.compactMap { $0 as? QuoteStrip }.last!).remove.performClick(nil)
    try checks.expect("«×» drops a quote", composer.quotes == ["la Práctica 4"])
    composer.field.stringValue = "¿Por qué esa?"
    try checks.expect("Qué recibe Claude includes the quote", composer.request?.contains("> la Práctica 4\n\n¿Por qué esa?") == true)
    composer.submit()
    try checks.expect("the quote leaves with the message as `> ` lines", sent.last?.2.last?.text == "> la Práctica 4\n\n¿Por qué esa?"
                        && composer.quotes.isEmpty && !composer.subviews.contains { $0 is QuoteStrip })
    let quotedGroup = composer.scroll.documentView!.subviews.last { $0.subviews.contains { $0 is Bubble } }
    try checks.expect("the sent bubble shows its quote above it", (quotedGroup?.subviews.first as? MessageText)?.string == "la Práctica 4"
                        && (quotedGroup?.subviews.last as? Bubble)?.text == "¿Por qué esa?")
    composer.finish(AssistantReply(text: "- Es la más urgente\n- Cabe en **una hora**", proposal: nil))
    let listReply = composer.scroll.documentView!.subviews.compactMap { $0 as? ReplyView }.last!
    try checks.expect("lists and bold read as text, without their marks", listReply.body.string == "•\tEs la más urgente\n•\tCabe en una hora" && listReply.pinned)
    composer.quote("de la anterior")
    composer.begin(flow: .chat, context: context(.chat), places: places)
    try checks.expect("a new conversation puts the last one in «Conversaciones anteriores»",
                      composer.quotes.isEmpty && composer.archive.count == 1 && composer.archive[0].title == "¿Qué hago ahora?" && composer.messages.isEmpty
                        && composer.historyMenu().items.map(\.title) == ["¿Qué hago ahora?"])
    let menu = composer.historyMenu()
    composer.reopen(menu.items[0])
    try checks.expect("choosing it asks the host to reopen that conversation", reopened.count == 1 && reopened[0].flow == .chat)
    composer.resume(reopened[0])
    try checks.expect("a reopened conversation goes on where it was", composer.archive.isEmpty && composer.messages.count == 4)
    sent = []

    composer.begin(flow: .organizeTomorrow, context: context(.organizeTomorrow), places: places)
    try checks.expect("a flow opens by sending its name with that flow's context",
                      sent.count == 1 && sent[0].0 == .organizeTomorrow && sent[0].1 == .organizeTomorrow
                        && sent[0].2 == [AssistantMessage(role: .user, text: "Organizar mañana")])
    try checks.expect("while waiting it shows loading and offers Cancelar",
                      composer.phase == .loading && composer.buttons["cancel"] != nil && composer.field.isEnabled)
    composer.field.stringValue = "Y deja libre el viernes"
    composer.submit()
    try checks.expect("writing while Claude answers queues the message over the field", composer.queued == ["Y deja libre el viernes"]
                        && composer.field.stringValue.isEmpty && sent.count == 1
                        && composer.subviews.contains { ($0 as? QuoteStrip)?.label == "En cola" })
    (composer.subviews.compactMap { $0 as? QuoteStrip }.first!).remove.performClick(nil)
    try checks.expect("«×» drops a queued message", composer.queued.isEmpty && !composer.subviews.contains { $0 is QuoteStrip })
    composer.receive(token: "Te propongo ")
    composer.receive(token: "empezar con «Práctica 4».")
    try checks.expect("streamed tokens build the draft", composer.phase == .streaming && composer.draft == "Te propongo empezar con «Práctica 4».")
    composer.buttons["cancel"]!.performClick(nil)
    try checks.expect("Cancelar stops the turn and keeps nothing", cancelled == 1 && composer.phase == .idle && composer.draft.isEmpty)
    composer.receive(token: "tarde")
    try checks.expect("tokens after cancelling are ignored", composer.draft.isEmpty)

    composer.field.stringValue = "Deja libre la tarde"
    composer.disclosureExpanded = true
    let expected = AssistantPrompt.user(context: context(.organizeTomorrow), messages: [
        AssistantMessage(role: .user, text: "Organizar mañana"), AssistantMessage(role: .user, text: "Deja libre la tarde")])
    try checks.expect("Qué recibe Claude shows exactly the next request, typed text included", composer.request == expected)
    try checks.expect("the request carries no notes or window titles",
                      !(composer.request ?? "").contains("SECRETA") && !(composer.request ?? "").contains("windowTitle"))
    composer.buttons["send"]!.performClick(nil)
    try checks.expect("Enviar sends the typed message", sent.count == 2 && sent[1].2.last?.text == "Deja libre la tarde" && composer.field.stringValue.isEmpty)
    composer.receive(token: "Te propongo")
    composer.finish(tomorrowReply)
    try checks.expect("the reply joins the chat and its proposals appear",
                      composer.messages.last?.role == .assistant && composer.phase == .idle && composer.proposals.visibleItems.count == 4
                        && composer.proposals.superview != nil && composer.proposalAnchor == composer.messages.count)
    func command(_ key: String) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: composer.window?.windowNumber ?? 0,
                         context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 1)!
    }
    var shortcutSaves = 0
    let savedBefore = composer.proposals.onSave
    composer.proposals.onSave = { _ in shortcutSaves += 1 }
    let other = composer.performKeyEquivalent(with: command("x"))
    try checks.expect("⌘S applies the ticked changes of the list, as «Guardar» does; another key does not",
                      !other && shortcutSaves == 0 && composer.proposals.canSave && composer.performKeyEquivalent(with: command("s")) && shortcutSaves == 1
                        && composer.proposals.buttons["save"]?.toolTip == "⌘S")
    composer.proposals.saving = .saving
    try checks.expect("⌘S does nothing while the list is being saved", !composer.performKeyEquivalent(with: command("s")) && shortcutSaves == 1)
    composer.proposals.onSave = savedBefore; composer.proposals.saving = .editing
    let bubbles = composer.scroll.documentView!.subviews.compactMap { $0 as? Bubble ?? ($0 as? EditableBubble)?.subviews.first as? Bubble }
    try checks.expect("Ángel's messages are dark bubbles on the right", bubbles.count == 2
                      && bubbles.allSatisfy { abs($0.frame.maxX - composer.scroll.documentView!.frame.width) < 0.5 && $0.frame.width <= 300 })
    let after = ProposalParser.parse("Te propongo esto.\n\n```json\n{\"items\":[{\"id\":\"p1\",\"kind\":\"setDue\",\"taskID\":\"t-correo\",\"due\":\"2026-11-09\",\"summary\":\"pasa a mañana\",\"destination\":\"Todoist\"}],\"message\":\"Así cabe todo.\"}\n```",
                                     context: context(.organizeTomorrow))
    composer.send("Otra vez"); composer.finish(after)
    let blocks = composer.scroll.documentView!.subviews
    let listIndex = blocks.firstIndex { $0 === composer.proposals }, trailing = blocks.firstIndex { ($0 as? MessageText)?.string == "Así cabe todo." }
    let before = blocks.firstIndex { ($0 as? ReplyView)?.text == "Te propongo esto." }
    try checks.expect("a reply split around its list still quotes whole", (blocks[before!] as? ReplyView).map { $0.whole?.hasPrefix("Te propongo esto.") == true && $0.whole?.hasSuffix("Así cabe todo.") == true } == true)
    try checks.expect("what the AI writes after the proposal goes under the list", after.after == "Así cabe todo."
                      && before != nil && listIndex != nil && trailing != nil && before! < listIndex! && trailing! > listIndex!)
    try checks.expect("the next turn still sends the whole reply", composer.messages.last?.text == after.text && after.text.hasSuffix("Así cabe todo."))
    let listHeight = composer.proposals.frame.height
    composer.proposals.saving = .saved(["p1": .failed("Todoist no responde")])
    let note = composer.scroll.documentView!.subviews.first { ($0 as? MessageText)?.string == "Así cabe todo." }
    try checks.expect("what sits under the list follows its new height", composer.proposals.frame.height != listHeight
                      && note != nil && note!.frame.minY >= composer.proposals.frame.maxY && note!.frame.minY - composer.proposals.frame.maxY <= 24
                      && composer.scroll.documentView!.frame.height >= note!.frame.maxY)

    composer.begin(flow: .question, context: context(.question), places: places)
    try checks.expect("Preguntar waits for Ángel's question", sent.count == 3 && composer.canSend && composer.messages.isEmpty)
    composer.send("¿Cuánto profundo hice en octubre?")
    composer.fail(.timedOut)
    try checks.expect("a time-out keeps the question and offers Reintentar",
                      composer.phase == .failed(AssistantUnavailable.timedOut.message) && composer.buttons["retry"] != nil)
    composer.buttons["retry"]!.performClick(nil)
    try checks.expect("Reintentar resends the same turn", sent.count == 5 && sent[4].2 == sent[3].2 && composer.phase == .loading)
    composer.fail(.tokenExpired)
    try checks.expect("an expired session makes the AI unavailable with its reason",
                      composer.phase == .unavailable(AssistantUnavailable.tokenExpired.message) && !composer.canSend
                        && composer.buttons["send"]?.isEnabled == false && !composer.field.isEnabled)
    composer.setUnavailable(nil)
    try checks.expect("availability comes back", composer.canSend)
    composer.begin(flow: .chat, context: context(.chat), places: places)
    var queuedSent: [String] = []
    composer.onSend = { queuedSent.append($2.last!.text) }
    composer.send("Primero"); composer.send("Después")
    composer.finish(AssistantReply(text: "Hecho.", proposal: nil))
    try checks.expect("a queued message leaves on its own when the reply ends", queuedSent == ["Primero", "Después"]
                        && composer.queued.isEmpty && composer.phase == .loading && composer.messages.last?.text == "Después")
    composer.send("Tercero"); composer.cancel()
    try checks.expect("Cancelar stops the reply only: the queue goes on", queuedSent.last == "Tercero" && composer.phase == .loading)
    composer.field.stringValue = "Cuarto"
    composer.buttons["send"]!.performClick(nil)
    try checks.expect("while Claude answers «Enviar» stays next to «Cancelar» and queues", composer.queued == ["Cuarto"]
                        && composer.buttons["cancel"] != nil && composer.buttons["send"]?.isEnabled == true)
    composer.field.stringValue = "a medias"
    composer.finish(AssistantReply(text: "Vale.", proposal: nil))
    try checks.expect("a queued message leaves without taking what is being written", queuedSent.last == "Cuarto"
                        && composer.field.stringValue == "a medias")
    composer.send("Quinto")
    composer.fail(.failed("caída"))
    composer.send("Sexto")
    try checks.expect("after a failure new messages wait behind the held queue", queuedSent.last == "Cuarto" && composer.queued == ["Quinto", "Sexto"])
    composer.retry(); composer.finish(AssistantReply(text: "Ya.", proposal: nil))
    try checks.expect("a successful «Reintentar» releases the queue in order", queuedSent.suffix(2) == ["Cuarto", "Quinto"] && composer.queued == ["Sexto"])
    composer.cancel()
    composer.onSend = { sent.append(($0, $1.flow, $2)) }

    // Multiline field, «Regenerar» / «Editar», the thinking line and the view that follows the reply.
    let chat = AIComposer(frame: NSRect(x: 0, y: 0, width: 400, height: 520))
    _ = host(chat, dark: false)
    var chatSent: [[AssistantMessage]] = []
    chat.onSend = { chatSent.append($2) }
    chat.begin(flow: .chat, context: context(.chat), places: places)
    chat.layoutSubtreeIfNeeded()
    let oneLine = chat.inputBox.frame.height
    chat.field.stringValue = "uno\ndos\ntres"; chat.needsLayout = true; chat.layoutSubtreeIfNeeded()
    let three = chat.inputBox.frame.height
    chat.field.stringValue = (1...20).map { "línea \($0)" }.joined(separator: "\n"); chat.needsLayout = true; chat.layoutSubtreeIfNeeded()
    try checks.expect("the field grows with its lines up to six and stays 46 px with one", oneLine == 46 && three > oneLine + 20
                        && chat.inputBox.frame.height < three * 2.2 && chat.inputBox.frame.height > three, "\(oneLine) \(three) \(chat.inputBox.frame.height)")
    try checks.expect("Shift+Return breaks the line and a plain Return sends",
                      AIComposer.breaksLine(#selector(NSResponder.insertNewline(_:)), shift: true)
                        && !AIComposer.breaksLine(#selector(NSResponder.insertNewline(_:)), shift: false)
                        && AIComposer.breaksLine(#selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), shift: false))
    chat.field.stringValue = ""
    chat.send("Hola")
    func whole(_ line: ThinkingLine) -> Bool {
        // The cell's single-line size holds the attributed text and its padding: the frame must take all of it.
        line.label.cell!.cellSize.width <= line.label.frame.width + 0.5 && line.label.frame.maxX < line.frame.width - 20
            && line.dots[0].frame.minX > line.label.frame.maxX && line.dots[0].frame.minX < line.label.frame.maxX + 6
    }
    try checks.expect("while Claude starts, a pulsing line says, on one line and whole, that it is reading the tasks and calendar",
                      chat.thinking != nil && chat.thinking?.accessibilityLabel() == "Leyendo tus tareas y tu calendario…"
                        && chat.thinking!.label.cell?.wraps == false && whole(chat.thinking!),
                      "\(chat.thinking!.label.frame) cell \(chat.thinking!.label.cell!.cellSize) dots \(chat.thinking!.dots[0].frame) wraps \(chat.thinking!.label.cell!.wraps) ax \(chat.thinking!.accessibilityLabel() ?? "") line \(chat.thinking!.frame)")
    let reading = chat.thinking
    chat.reasoning()
    try checks.expect("when the model starts reasoning the same line says «Claude está pensando», whole, with the dots after it",
                      chat.thinking === reading && chat.thinking?.accessibilityLabel() == "Claude está pensando…"
                        && chat.thinking!.label.stringValue == "Claude está pensando"
                        && chat.thinking!.label.frame.width >= chat.thinking!.label.intrinsicContentSize.width
                        && whole(chat.thinking!),
                      "\(chat.thinking!.label.frame) \(chat.thinking!.dots[0].frame)")
    chat.thinking!.tick(now: chat.thinking!.since!.addingTimeInterval(7.4))
    try checks.expect("a long wait counts its seconds after the phase, whole, with the dots after it",
                      chat.thinking!.label.stringValue == "Claude está pensando · 7 s"
                        && chat.thinking!.accessibilityLabel() == "Claude está pensando…"
                        && whole(chat.thinking!), chat.thinking!.label.stringValue)
    chat.finish(AssistantReply(text: "Respuesta mala.", proposal: nil))
    try checks.expect("the last reply offers «Regenerar» and the last message «Editar»", chat.thinking == nil
                        && chat.regenerateAction != nil && chat.editBubble != nil)
    chat.regenerateAction!.performClick(nil)
    try checks.expect("«Regenerar» drops the reply and sends the same message again", chatSent.count == 2
                        && chatSent[1].map(\.text) == ["Hola"] && chat.messages.map(\.text) == ["Hola"] && chat.phase == .loading
                        && chat.regenerateAction == nil && chat.editBubble == nil)
    chat.finish(AssistantReply(text: "Otra.", proposal: nil))
    chat.quote("una cita"); chat.send("Pregunta"); chat.finish(AssistantReply(text: "Contesto.", proposal: nil))
    chat.editBubble!.reveal(); chat.editBubble!.edit.performClick(nil)
    try checks.expect("«Editar» puts the last message back in the field, its quote over it, and drops what followed",
                      chat.field.stringValue == "Pregunta" && chat.quotes == ["una cita"] && chat.messages.map(\.text) == ["Hola", "Otra."]
                        && chat.phase == .idle && chatSent.count == 3)
    chat.send("Pregunta mejor")
    for _ in 0..<40 { chat.receive(token: "Una línea larga de respuesta que ocupa espacio en la conversación.\n") }
    chat.layoutSubtreeIfNeeded()
    let clip = chat.scroll.contentView
    try checks.expect("while Claude writes the view follows the end", clip.bounds.maxY >= (chat.scroll.documentView?.frame.height ?? 0) - 1)
    clip.scroll(to: .zero); chat.scroll.reflectScrolledClipView(clip)
    NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: chat.scroll)
    chat.receive(token: "Más texto.\n")
    try checks.expect("scrolled up to read, the reply does not pull the view down", !chat.following && clip.bounds.origin.y == 0)
    chat.cancel()
    chat.send("Borra la compra")
    chat.receive(token: "Te propongo borrar estas.\n\n```json\n{\"items\":[{\"id\":\"p1\",\"kind\":\"deleteTask\"")
    let streamed = (chat.scroll.documentView?.subviews ?? []).compactMap { ($0 as? MessageText)?.string }.joined()
    try checks.expect("a streaming list shows as «Preparando la lista de cambios», never as raw JSON", chat.draftPreparing
                        && streamed.contains("Te propongo borrar estas.") && !streamed.contains("deleteTask") && !streamed.contains("{"))
    chat.cancel()
    chat.scroll.contentView.scroll(to: .zero)
    chat.send("Una sola"); chat.finish(AssistantReply(text: (1...40).map { "Línea \($0) de una respuesta en un solo fragmento." }.joined(separator: "\n"), proposal: nil))
    chat.layoutSubtreeIfNeeded()
    try checks.expect("a reply that arrives whole is brought into view", clip.bounds.maxY >= (chat.scroll.documentView?.frame.height ?? 0) - 1)
    chat.send("Falla"); chat.send("En cola"); chat.fail(.failed("caída"))
    try checks.expect("a failed turn with a queue offers no «Editar»", chat.editBubble == nil)
    chat.removeQueued(at: 0)
    try checks.expect("emptying the queue after a failure brings «Editar» back", chat.editBubble != nil)

    // Cierre: the history chips send their question; once the list is answered it offers «Organizar mañana».
    let closing = AIComposer(frame: NSRect(x: 0, y: 0, width: 1000, height: 848))
    _ = host(closing, dark: false)
    var closingSent: [String] = [], closingChosen: [AssistantFlow] = []
    closing.onSend = { closingSent.append($2.last!.text) }; closing.onChooseFlow = { closingChosen.append($0) }
    closing.layoutStyle = .centered
    closing.suggestions = ["¿Qué me distrajo esta semana?"]
    closing.begin(flow: .closeDay, context: context(.closeDay), places: places)
    closing.finish(closeReply)
    closing.layoutSubtreeIfNeeded()
    try checks.expect("the Cierre column is 640 px and centred", closing.columnWidth == 640 && closing.scroll.frame.minX == 180, "\(closing.columnWidth) \(closing.scroll.frame)")
    closing.buttons["suggestion:0"]!.performClick(nil)
    try checks.expect("a chip sends its question", closingSent.last == "¿Qué me distrajo esta semana?")
    closing.finish(AssistantReply(text: "Distracciones: iPhone.", proposal: nil))
    closing.buttons["organize"]?.performClick(nil)
    try checks.expect("after answering the list the Cierre offers «Organizar mañana» and «Ahora no»",
                      closingChosen == [.organizeTomorrow] && closing.buttons["later"] != nil)
    closing.buttons["later"]!.performClick(nil)
    try checks.expect("«Ahora no» folds that offer", closing.buttons["organize"] == nil)

    // Every control is named and big enough, in the compact width too.
    for width in [420, 300] as [CGFloat] {
        let panel = AIComposer(frame: NSRect(x: 0, y: 0, width: width, height: 720))
        _ = host(panel, dark: false)
        panel.begin(flow: .closeDay, context: context(.closeDay), places: places)
        panel.finish(closeReply)
        panel.disclosureExpanded = true
        panel.layoutSubtreeIfNeeded()
        let all = controls(panel)
        let unnamed = all.filter { ($0.accessibilityLabel() ?? "").isEmpty }
        let small = all.filter { $0.frame.height < 24 || $0.frame.width < 24 }
        try checks.expect("\(Int(width)) every control has a VoiceOver label", !all.isEmpty && unnamed.isEmpty)
        try checks.expect("\(Int(width)) hit areas ≥ 24 px", small.isEmpty, small.map { "\($0.title) \($0.frame)" }.joined(separator: ","))
        let outside = all.filter { control in
            let frame = control.convert(control.bounds, to: panel)
            return frame.maxX > panel.bounds.width + 0.5 || frame.minX < -0.5
        }
        try checks.expect("\(Int(width)) the expanded footer leaves the conversation at least 30 % of the panel",
                          panel.scroll.frame.height >= panel.bounds.height * 0.3, "\(panel.scroll.frame)")
        try checks.expect("\(Int(width)) no control leaves the panel horizontally", outside.isEmpty,
                          outside.map { "\($0.title) \($0.convert($0.bounds, to: panel))" }.joined(separator: ","))
    }

    // Streaming must stay well under one frame per token.
    let timing = AIComposer(frame: NSRect(x: 0, y: 0, width: 400, height: 720))
    _ = host(timing, dark: false)
    timing.begin(flow: .closeDay, context: context(.closeDay), places: places)
    timing.receive(token: "Hoy ")
    var samples: [Double] = []
    for index in 0..<40 {
        let start = ProcessInfo.processInfo.systemUptime
        timing.receive(token: "palabra\(index) ")
        timing.layoutSubtreeIfNeeded()
        samples.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
    }
    let start = ProcessInfo.processInfo.systemUptime
    timing.finish(closeReply); timing.layoutSubtreeIfNeeded()
    let rebuild = (ProcessInfo.processInfo.systemUptime - start) * 1000
    let median = samples.sorted()[samples.count / 2]
    try checks.expect("streamed token layout median < 16 ms (\(String(format: "%.2f", median)) ms; full reply \(String(format: "%.1f", rebuild)) ms)",
                      median < 16 && rebuild < 100)
}
