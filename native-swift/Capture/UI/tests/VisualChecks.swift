import AppKit
@testable import CaptureUI

func visualChecks(_ root: URL, _ checks: Checks) throws {
    let states: [(String, String, Bool)] = [
        ("empty", "", true),
        ("task", "llamar mañana 17:30 30 min #budgy", false),
        ("routine", "leer lunes y miércoles 21:00 30 min", false),
        ("search", "/llamar", false),
        ("problem", "meditar cada día", false),
    ]
    for dark in [false, true] { for width in [640, 480] as [CGFloat] {
        let (panel, view) = makePanel(width: width, dark: dark)
        let name = "\(dark ? "dark" : "light")-\(Int(width))"
        for (state, text, closeDay) in states {
            view.closeDayAvailable = closeDay
            type(text, into: view)
            view.setFrameSize(NSSize(width: width, height: view.preferredHeight))
            try snapshot(view, root.appendingPathComponent("capture-\(name)-\(state).png"))
            let visible = view.subviews.filter { !$0.isHidden && $0 !== view.field }
            let overlaps = visible.enumerated().contains { i, a in visible.dropFirst(i + 1).contains { $0.frame.intersects(a.frame) } }
            try checks.check("\(name) \(state): no overlaps, content inside", !overlaps && visible.allSatisfy { $0.frame.maxY <= view.bounds.height + 0.5 })
            let chipFrames = view.chipsView.chipFrames
            try checks.check("\(name) \(state): chips fit the width", chipFrames.allSatisfy { $0.maxX <= width - 16 })
        }
        try checks.check("\(name): style follows appearance", view.style.dark == dark && !panel.isVisible)
    }}
}
