import AppKit
@testable import SessionUI

func selectionMotionChecks(_ screen: SessionScreen, _ storage: Storage, _ checks: Checks) throws {
    let highlight = screen.kindHighlight
    let visible = highlight.animationVisible, reduced = highlight.reduceMotion
    let original = screen.configuration.kind, other = original == "deep" ? "shallow":"deep"
    defer { highlight.animationVisible = visible; highlight.reduceMotion = reduced; storage.fails = false }
    highlight.animationVisible = { true }; highlight.reduceMotion = { false }
    _ = screen.configure(kind:other)
    try checks.expect("Type intent schedules the shared capsule transition", highlight.layer?.animation(forKey:"selection") != nil)
    _ = screen.configure(kind:original); _ = screen.configure(kind:other); _ = screen.configure(kind:original)
    try checks.expect("Rapid type retarget keeps only one keyed transition and confirmed value", highlight.layer?.animationKeys() == ["selection"] && screen.configuration.kind == original && screen.buttons[original]?.selected == true)
    storage.fails = true; _ = screen.configure(kind:other); storage.fails = false
    try checks.expect("Failed type persistence retains confirmed capsule and accessible selection", screen.configuration.kind == original && screen.buttons[original]?.selected == true && screen.buttons[other]?.selected == false)
    highlight.reduceMotion = { true }; _ = screen.configure(kind:other)
    try checks.expect("Reduced Motion cancels capsule transition synchronously", highlight.layer?.animation(forKey:"selection") == nil)
    _ = screen.configure(kind:original)
}
