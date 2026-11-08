import AppKit
import AssistantDomain
@testable import AssistantUI

/// Renders every flow with proposals (blocked, rejected, half saved) and the composer states, light and dark,
/// normal (400 px) and compact (300 px). PNGs land in the run directory.
func visualChecks(_ root: URL, _ checks: Checks) throws {
    var written: [String] = []
    for dark in [false, true] { for width in [400, 300] as [CGFloat] {
        let name = (dark ? "dark" : "light") + "-\(Int(width))"
        func list(_ flow: AssistantFlow, _ reply: AssistantReply, _ tag: String, _ adjust: (ProposalList) -> Void = { _ in }) throws {
            let view = ProposalList(frame: NSRect(x: 0, y: 0, width: width - 32, height: 10))
            view.show(reply.proposal, context: context(flow), places: places)
            adjust(view)
            let frame = FlippedView(frame: NSRect(x: 0, y: 0, width: width, height: 10))
            frame.wantsLayer = true; frame.layer?.backgroundColor = (dark ? AssistantStyle.pairs["background"]!.dark : AssistantStyle.pairs["background"]!.light).cgColor
            frame.addSubview(view)
            let window = host(frame, dark: dark)
            view.layoutSubtreeIfNeeded()
            let height = view.intrinsicContentSize.height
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
            let view = AIComposer(frame: NSRect(x: 0, y: 0, width: width, height: 720))
            let window = host(view, dark: dark)
            prepare(view)
            view.layoutSubtreeIfNeeded()
            try checks.expect("\(name) \(tag) hidden fixture", !window.isVisible && !NSApp.isActive)
            let file = "\(name)-composer-\(tag).png"
            try snapshot(view, root.appendingPathComponent(file)); written.append(file)
        }
        try composer("entries") { _ in }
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
    } }
    try checks.expect("rendered \(written.count) PNGs", written.count == 56)
}
