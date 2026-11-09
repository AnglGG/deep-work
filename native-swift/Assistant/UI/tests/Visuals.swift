import AppKit
import AssistantDomain
@testable import AssistantUI

/// Renders every flow with proposals (blocked, rejected, half saved) and the composer states: the 420 px aside, a
/// compact 300 px one and the Cierre's centred column. PNGs land in the run directory.
func visualChecks(_ root: URL, _ checks: Checks) throws {
    var written: [String] = []
    for (dark, width) in [(false, 420), (false, 300), (false, 1060), (true, 420)] as [(Bool, CGFloat)] {
        let name = (dark ? "dark-" : "light-") + "\(Int(width))"
        func list(_ flow: AssistantFlow, _ reply: AssistantReply, _ tag: String, _ adjust: (ProposalList) -> Void = { _ in }) throws {
            let view = ProposalList(frame: NSRect(x: 0, y: 0, width: width - 32, height: 10))
            view.show(reply.proposal, context: context(flow), places: places)
            adjust(view)
            let frame = FlippedView(frame: NSRect(x: 0, y: 0, width: width, height: 10))
            frame.wantsLayer = true; frame.layer?.backgroundColor = Theme.cgColor(AssistantStyle.background, for: NSAppearance(named: dark ? .darkAqua : .aqua)!)
            frame.addSubview(view)
            let window = host(frame, dark: dark)
            view.layoutSubtreeIfNeeded()
            let height = view.height
            frame.setFrameSize(NSSize(width: width, height: height + 32)); window.setContentSize(frame.frame.size)
            view.frame = NSRect(x: 16, y: 16, width: width - 32, height: height)
            try checks.expect("\(name) \(tag) list fits its width", view.subviews.allSatisfy { $0.frame.maxX <= width - 32 + 0.5 })
            let file = "\(name)-list-\(tag).png"
            try snapshot(frame, root.appendingPathComponent(file)); written.append(file)
        }
        try list(.organizeTomorrow, tomorrowReply, "tomorrow")
        try list(.organizeTomorrow, tomorrowReply, "tomorrow-blocked") { $0.setChecked("p1", false) }
        try list(.replan, replanReply, "replan-partial") {
            $0.save(); $0.saving = .saved(["p1": .failed("Google no responde (sin conexión)"), "p2": .waiting(on: "p1"),
                                "p3": .cannotUndo(origin: "Todoist"), "p4": .applied])
        }
        try list(.closeDay, closeReply, "close")
        try list(.closeDay, chainedCloseReply, "close-blocked") { $0.setPending("t-compra", false) }
        try list(.closeDay, foldedCloseReply, "close-saved") { $0.moveToTomorrow(); $0.saving = .saved(["t-compra": .failed("Todoist no responde")]) }
        try list(.inbox, inboxReply, "inbox")

        func composer(_ tag: String, _ prepare: (AIComposer) -> Void) throws {
            let view = AIComposer(frame: NSRect(x: 0, y: 0, width: width, height: 848))
            if width > 600 { view.layoutStyle = .centered }
            let window = host(view, dark: dark)
            prepare(view)
            view.layoutSubtreeIfNeeded()
            try checks.expect("\(name) \(tag) hidden fixture", !window.isVisible && !NSApp.isActive)
            let file = "\(name)-composer-\(tag).png"
            try snapshot(view, root.appendingPathComponent(file)); written.append(file)
        }
        try composer("empty") { view in
            view.starters = [AssistantStarter("Cerrar el día", dot: true, action: .flow(.closeDay)),
                             AssistantStarter("Organizar mañana", action: .flow(.organizeTomorrow)),
                             AssistantStarter("Ordenar bandeja · 6", action: .flow(.inbox)),
                             AssistantStarter("¿Qué hago ahora?", action: .ask("¿Qué hago ahora?")),
                             AssistantStarter("Replanificar el resto del día", action: .flow(.replan)),
                             AssistantStarter("¿Cuánto profundo llevo esta semana?", action: .ask("¿Cuánto profundo llevo esta semana?"))]
        }
        try composer("chat") { view in
            view.stamp = "Hoy, 12:38"
            view.begin(flow: .chat, context: context(.chat), places: places)
            view.send("¿Cuánto profundo llevo esta semana?")
            view.finish(AssistantReply(text: "Mirado: tu actividad de la semana\n9 h 40 de las 15 h que te marcaste. El jueves fue tu mejor día (3 h 10) y rindes más entre 9:00 y 12:00.", proposal: nil))
            view.send("¿Me da tiempo hoy a la Práctica 4 si paso lo de CutMax a mañana?")
            view.receive(token: "Mirado: hoy y mañana, 9 tareas y tu actividad\nSí. Necesita 2 h.")
        }
        try composer("streaming") { view in
            view.begin(flow: .organizeTomorrow, context: context(.organizeTomorrow), places: places)
            view.receive(token: "Mañana tienes el gimnasio a las 8:00 y comes a las 14:00. Te propongo ")
            view.receive(token: "empezar con «Práctica 4» a las 9:00 y")
        }
        try composer("unavailable") { view in
            view.setUnavailable(.tokenExpired)
            view.begin(flow: .organizeTomorrow, context: context(.organizeTomorrow), places: places)
        }
        try composer("tomorrow") { view in
            view.begin(flow: .organizeTomorrow, context: context(.organizeTomorrow), places: places)
            view.finish(tomorrowReply)
        }
        try composer("close") { view in
            view.begin(flow: .closeDay, context: context(.closeDay), places: places)
            view.finish(closeReply)
        }
        try composer("footer") { view in
            view.begin(flow: .inbox, context: context(.inbox), places: places)
            view.finish(inboxReply)
            view.disclosureExpanded = true
        }
        try composer("failed") { view in
            view.begin(flow: .question, context: context(.question), places: places)
            view.send("¿Cuánto profundo hice la semana pasada?")
            view.fail(.timedOut)
        }
    }
    try checks.expect("rendered \(written.count) PNGs", written.count == 4 * 15)
}
