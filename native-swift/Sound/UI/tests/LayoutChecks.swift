import AppKit
@testable import SoundUI

@MainActor func soundLayoutChecks(_ view: SoundPanel, _ c: Checks, _ name: String) throws {
    let visible = view.content.subviews.filter { child in
        !child.isHidden && child.frame.width > 0 && child.frame.height > 0 &&
        !((child as? NSTextField).map { $0.stringValue.isEmpty && !$0.isEditable } ?? false)
    }
    try c.expect("All sound content stays in panel " + name, visible.allSatisfy { view.content.bounds.contains($0.frame) })
    for (index, first) in visible.enumerated() {
        for second in visible.dropFirst(index + 1) {
            try c.expect("Sound controls and text never overlap " + name + " " + String(describing: first.identifier) + " " + String(describing: second.identifier),
                !first.frame.intersects(second.frame))
        }
    }
    try c.expect("Sound panel fits viewport and keeps library usable " + name,
        view.bounds.contains(view.viewport.frame) && (view.libraryRows.isEmpty || view.scroll.isHidden || view.scroll.frame.height >= 54))
}
