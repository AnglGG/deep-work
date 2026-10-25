import AppKit
import SwiftUI
@testable import AppShell

func legacySpringChecks(_ checks: Checks) throws {
    let legacy = Spring(response: 0.46, dampingRatio: 0.8)
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 240, height: 32), styleMask: .borderless, backing: .buffered, defer: false)
    defer { panel.orderOut(nil) }
    let animation = NotchTransition(panel: panel, destination: NSRect(x: 0, y: 0, width: 420, height: 186), alpha: 1)
    for time in [0.05, 0.12, 0.22, 0.32, 0.46] {
        let actual = NotchTransition.fraction(time / animation.duration)
        let expected = legacy.value(target: 1.0, time: time)
        try checks.expect("Notch follows original 0.46/0.8 spring at \(time)s", abs(actual - expected) < 0.00001)
    }
    let phase = Spring(response: 0.5, dampingRatio: 0.6)
    let phaseAnimation = NotchTransition(panel: panel, destination: panel.frame, alpha: 0, phaseChange: true)
    try checks.expect("Phase changes retain original 0.5/0.6 spring",
        abs(NotchTransition.fraction(0.22 / phaseAnimation.duration, phaseChange: true) - phase.value(target: 1.0, time: 0.22)) < 0.00001)
}
