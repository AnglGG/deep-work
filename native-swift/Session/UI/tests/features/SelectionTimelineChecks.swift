import AppKit
import QuartzCore
@testable import SessionUI

func selectionTimelineChecks(_ screen: SessionScreen, _ root: URL, _ name: String, _ checks: Checks) throws {
    var samples: [[String: Any]] = []
    for (highlight, first, second) in [(screen.modeHighlight, "timer", "stopwatch"), (screen.kindHighlight, "deep", "shallow")] {
        let visible = highlight.animationVisible, reduced = highlight.reduceMotion
        highlight.animationVisible = { true }; highlight.reduceMotion = { false }
        defer { highlight.animationVisible = visible; highlight.reduceMotion = reduced; highlight.stopMotion() }
        screen.buttons[first]!.performClick(nil); highlight.stopMotion()
        CATransaction.flush(); RunLoop.current.run(until: Date().addingTimeInterval(0.03))
        let origin = highlight.layer!.position.x
        screen.buttons[second]!.performClick(nil)
        let target = highlight.layer!.position.x, began = CACurrentMediaTime()
        var positions: [CGFloat] = []
        for index in 0..<8 {
            CATransaction.flush(); RunLoop.current.run(until: Date().addingTimeInterval(0.02))
            let layer = highlight.layer!, presentation = layer.presentation()!
            positions.append(presentation.position.x)
            samples.append(["selector": first, "index": index, "elapsed": CACurrentMediaTime() - began,
                "presentationX": presentation.position.x, "modelX": layer.position.x,
                "opacity": presentation.opacity, "hidden": highlight.isHidden])
            try checks.expect("Capsule remains opaque and present throughout transition", presentation.opacity == 1 && !highlight.isHidden)
            if index == 1 { screen.refresh(); screen.pulse(); screen.layoutSubtreeIfNeeded() }
        }
        try checks.expect("Capsule traverses intermediate positions without refresh jumps", positions.contains { $0 > origin + 1 && $0 < target - 1 }
            && zip(positions, positions.dropFirst()).allSatisfy { $0 <= $1 + 0.5 })
        screen.buttons[first]!.performClick(nil)
        CATransaction.flush(); RunLoop.current.run(until: Date().addingTimeInterval(0.04))
        let before = highlight.layer!.presentation()!.position
        screen.buttons[second]!.performClick(nil)
        let retarget = highlight.layer!.animation(forKey: "selection") as! CABasicAnimation
        let from = (retarget.fromValue as! NSValue).pointValue
        try checks.expect("Reverse retarget starts at current presentation", abs(from.x - before.x) < 1)
        highlight.reduceMotion = { true }; screen.refresh()
        try checks.expect("Reduced Motion cancels in-flight motion without hiding selection", highlight.layer!.animation(forKey: "selection") == nil && !highlight.isHidden)
        screen.buttons[first]!.performClick(nil)
    }
    try JSONSerialization.data(withJSONObject: samples, options: [.prettyPrinted, .sortedKeys])
        .write(to: root.appendingPathComponent(name + "-selection-timeline.json"))
}
