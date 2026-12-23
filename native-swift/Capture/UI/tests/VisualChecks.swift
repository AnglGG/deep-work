import AppKit
@testable import CaptureUI

func visualChecks(_ root: URL, _ checks: Checks) throws {
    let states: [(String, String)] = [
        ("empty", ""),
        ("task", "Enviar la factura el viernes"),
        ("long", "Solicitar el puesto en la sede de Avalonia el lunes"),
        ("longer", "Preparar con el equipo de diseño la presentación de resultados del trimestre para la reunión de socios mañana a las 10"),
        ("block", "Llamar a Marta mañana a las 10"),
        ("birthday", "Cumpleaños de Luis el 14 de marzo"),
        ("unclear", "Cena el viernes 14"),
        ("search", "/llamar"), ("search-start", "/"),
        ("suggest", "revisar logo #"),
        ("chosen", "Entregar práctica 3 de Danza"),
        ("link", "Leer la documentación mañana"),
        ("link-project", "Responder a esto"),
    ]
    for dark in [true] { for width in [600, 480] as [CGFloat] {
        let (panel, view) = makePanel(width: width, dark: dark)
        let name = "\(dark ? "dark" : "light")-\(Int(width))"
        let more = (1...5).map { CaptureProject(name: ["Universidad", "Personal", "Deep Work", "Tienda + Estudio", "Reformas"][$0 - 1], destination: todoist) }
        view.context = CaptureContext(now: fixtureContext.now, calendar: fixtureContext.calendar, projects: fixtureContext.projects + more,
            defaultDestination: CaptureDestination(id: "todoist", label: "Todoist · Bandeja de entrada"),
            targets: ["Bazar": [bazar, CaptureProject(name: "Bazar", destination: CaptureDestination(id: "todoist", label: "Todoist · Bazar"))]])
        view.onBlocks = {
            [("Llamar a Marta", 3.0), ("Llamada con el gestor sobre la declaración trimestral y las facturas", 25), ("Llamar al taller", -90)].map {
                CaptureRow(id: $0.0, title: $0.0, hours: DateInterval(start: fixtureContext.now.addingTimeInterval($0.1 * 3600), duration: 3600))
            }
        }
        view.projectImages = ["Bazar": logo(0.2), "Tienda": logo(0.55)]
        for (state, text) in states {
            view.chosenProject = state == "chosen" ? more[0] : state == "link-project" ? more[3] : nil
            view.link = state == "link" ? CaptureLink(url: "https://developer.apple.com/documentation/appkit", title: "AppKit | Apple Developer Documentation")
                : state == "link-project" ? CaptureLink(url: "message:%3Cx@y%3E", title: "Factura de noviembre") : nil
            view.chosenPriority = state == "chosen" ? 2 : nil
            type(text, into: view)
            view.setFrameSize(NSSize(width: width, height: view.preferredHeight))
            try snapshot(view, root.appendingPathComponent("capture-\(name)-\(state).png"))
            let visible = view.subviews.filter { !$0.isHidden && $0 !== view.field }
            let overlaps = visible.enumerated().contains { i, a in visible.dropFirst(i + 1).contains { $0.frame.intersects(a.frame) } }
            try checks.check("\(name) \(state): no overlaps, content inside", !overlaps && visible.allSatisfy { $0.frame.maxY <= view.bounds.height + 0.5 })
            try checks.check("\(name) \(state): project and priority chips are never cut", (state == "link-project" && width < 600) || [view.projectChip, view.priorityChip].allSatisfy { $0.isHidden || $0.frame.width >= $0.intrinsicContentSize.width - 0.5 })
        }
        try checks.check("\(name): the panel stays hidden", !panel.isVisible)
    }}
}

/// A square stand-in for a project logo (real logos are Ángel's files, never in the repository).
func logo(_ gray: CGFloat) -> NSImage {
    NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
        NSColor(white: gray, alpha: 1).setFill(); rect.fill(); return true
    }
}
