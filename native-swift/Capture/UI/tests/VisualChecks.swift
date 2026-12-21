import AppKit
@testable import CaptureUI

func visualChecks(_ root: URL, _ checks: Checks) throws {
    let states: [(String, String)] = [
        ("empty", ""),
        ("task", "Entregar práctica 3 de Redes"),
        ("routine", "leer lunes y miércoles 21:00 30 min"),
        ("search", "/llamar"),
        ("problem", "meditar cada día"),
        ("suggest", "revisar logo #"),
        ("chosen", "Entregar práctica 3 de Redes"),
    ]
    for dark in [false, true] { for width in [640, 480] as [CGFloat] {
        let (panel, view) = makePanel(width: width, dark: dark)
        let name = "\(dark ? "dark" : "light")-\(Int(width))"
        let more = (1...5).map { CaptureProject(name: ["Universidad", "Personal", "Deep Work", "CutMax + Budky", "Servidor HP"][$0 - 1], destination: todoist) }
        view.context = CaptureContext(now: fixtureContext.now, calendar: fixtureContext.calendar, projects: fixtureContext.projects + more,
            defaultDestination: CaptureDestination(id: "todoist", label: "Todoist · Bandeja de entrada"),
            targets: ["Budgy": [budgy, CaptureProject(name: "Budgy", destination: CaptureDestination(id: "todoist", label: "Todoist · Budgy"))]])
        view.projectImages = ["Budgy": logo(0.2), "CutMax": logo(0.55)]
        for (state, text) in states {
            view.chosenProject = state == "chosen" ? more[0] : nil
            view.chosenPriority = state == "chosen" ? 2 : nil
            type(text, into: view)
            view.setFrameSize(NSSize(width: width, height: view.preferredHeight))
            try snapshot(view, root.appendingPathComponent("capture-\(name)-\(state).png"))
            let visible = view.subviews.filter { !$0.isHidden && $0 !== view.field && !($0 is CaptureChipsView && view.chipsView.chips.isEmpty) }
            let overlaps = visible.enumerated().contains { i, a in visible.dropFirst(i + 1).contains { $0.frame.intersects(a.frame) } }
            try checks.check("\(name) \(state): no overlaps, content inside", !overlaps && visible.allSatisfy { $0.frame.maxY <= view.bounds.height + 0.5 })
            try checks.check("\(name) \(state): project and priority chips are never cut", [view.projectChip, view.priorityChip].allSatisfy { $0.isHidden || $0.frame.width >= $0.intrinsicContentSize.width - 0.5 })
            let chipFrames = view.chipsView.chipFrames
            try checks.check("\(name) \(state): chips fit the width", chipFrames.allSatisfy { $0.maxX <= width - 16 })
        }
        try checks.check("\(name): style follows appearance", view.style.dark == dark && !panel.isVisible)
    }}
}

/// A square stand-in for a project logo (real logos are Ángel's files, never in the repository).
func logo(_ gray: CGFloat) -> NSImage {
    NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
        NSColor(white: gray, alpha: 1).setFill(); rect.fill(); return true
    }
}
