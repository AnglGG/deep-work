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
    composer.layoutSubtreeIfNeeded()
    try checks.expect("before a flow only the entries are offered", !composer.canSend && composer.buttons["send"]?.isEnabled == false
                        && AssistantFlow.entries.allSatisfy { composer.buttons["flow:" + $0.rawValue] != nil })
    composer.buttons["flow:inbox"]!.performClick(nil)
    composer.buttons["hide"]!.performClick(nil)
    try checks.expect("entries and Ocultar IA fire their callbacks", chosen == [.inbox] && hidden == 1)

    composer.begin(flow: .organizeTomorrow, context: context(.organizeTomorrow), places: places)
    try checks.expect("a flow opens by sending its name with that flow's context",
                      sent.count == 1 && sent[0].0 == .organizeTomorrow && sent[0].1 == .organizeTomorrow
                        && sent[0].2 == [AssistantMessage(role: .user, text: "Organizar mañana")])
    try checks.expect("while waiting it shows loading and offers Cancelar",
                      composer.phase == .loading && composer.buttons["cancel"] != nil && !composer.field.isEnabled)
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
    try checks.expect("Qué recibe la IA shows exactly the next request, typed text included", composer.request == expected)
    try checks.expect("the request carries no notes or window titles",
                      !(composer.request ?? "").contains("SECRETA") && !(composer.request ?? "").contains("windowTitle"))
    composer.buttons["send"]!.performClick(nil)
    try checks.expect("Enviar sends the typed message", sent.count == 2 && sent[1].2.last?.text == "Deja libre la tarde" && composer.field.stringValue.isEmpty)
    composer.receive(token: "Te propongo")
    composer.finish(tomorrowReply)
    try checks.expect("the reply joins the chat and its proposals appear",
                      composer.messages.last?.role == .assistant && composer.phase == .idle && composer.proposals.visibleItems.count == 4
                        && composer.proposals.superview != nil)

    composer.begin(flow: .question, context: context(.question), places: places)
    try checks.expect("Preguntar waits for Ángel's question", sent.count == 2 && composer.canSend && composer.messages.isEmpty)
    composer.send("¿Cuánto profundo hice en octubre?")
    composer.fail(.timedOut)
    try checks.expect("a time-out keeps the question and offers Reintentar",
                      composer.phase == .failed(AssistantUnavailable.timedOut.message) && composer.buttons["retry"] != nil)
    composer.buttons["retry"]!.performClick(nil)
    try checks.expect("Reintentar resends the same turn", sent.count == 4 && sent[3].2 == sent[2].2 && composer.phase == .loading)
    composer.fail(.tokenExpired)
    try checks.expect("an expired session makes the AI unavailable with its reason",
                      composer.phase == .unavailable(AssistantUnavailable.tokenExpired.message) && !composer.canSend
                        && composer.buttons["send"]?.isEnabled == false && !composer.field.isEnabled)
    composer.setUnavailable(nil)
    try checks.expect("availability comes back", composer.canSend)

    // Every control is named and big enough, in the compact width too.
    for width in [400, 300] as [CGFloat] {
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
