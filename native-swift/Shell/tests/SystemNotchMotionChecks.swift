import AppKit
@testable import AppShell

private final class NotchPreferencesFixture: ShellNotchPreferences { var notchEnabled = true }
func systemNotchMotionChecks(_ root: URL, _ checks: Checks) throws {
    var reduced = true, presented = 0, frames = 0
    let panel = NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    let surface = SystemNotchSurface(preferences:NotchPreferencesFixture(),present:{ _ in presented += 1 },makeWindow:{ panel },reduceMotion:{ reduced }) { _ in }
    defer { surface.stop() }
    let running = ShellPresentation(phase:"running",clock:"25:00",objective:String(repeating:"Long objective ",count:20),worked:"12 min",mode:"timer",today:"")
    surface.update(running); reduced = false; surface.update(running)
    try checks.expect("Notch can join other applications in full-screen Spaces", panel.collectionBehavior.contains(.canJoinAllApplications) && panel.collectionBehavior.contains(.fullScreenAuxiliary))
    try checks.expect("Overlay stays available across desktops without becoming a primary window", panel.collectionBehavior.contains(.canJoinAllSpaces) && !panel.collectionBehavior.contains(.primary) && !panel.collectionBehavior.contains(.fullScreenPrimary))
    try checks.expect("Notch never hides on app deactivation or takes input focus", !panel.hidesOnDeactivate && panel.styleMask.contains(.nonactivatingPanel) && !panel.isKeyWindow && !panel.isMainWindow)
    let view = surface.view
    func event(_ type:NSEvent.EventType) -> NSEvent {
        NSEvent.enterExitEvent(with:type,location:.zero,modifierFlags:[],timestamp:1,windowNumber:panel.windowNumber,context:nil,eventNumber:1,trackingNumber:0,userData:nil)!
    }
    let entered = ProcessInfo.processInfo.systemUptime
    view.mouseEntered(with:event(.mouseEntered))
    let first = surface.transition!
    var samples: [[String:Any]] = []
    for _ in 0..<12 {
        RunLoop.current.run(until:Date().addingTimeInterval(0.02))
        let before = ProcessInfo.processInfo.systemUptime
        surface.update(running); view.layoutSubtreeIfNeeded(); frames += 1
        samples.append(["elapsedMs":(ProcessInfo.processInfo.systemUptime-entered)*1000,"layoutMs":(ProcessInfo.processInfo.systemUptime-before)*1000,"height":panel.frame.height])
        try checks.expect("Same notch destination never restarts a live animation", (surface.transition === first || (!first.isAnimating && surface.transition == nil)))
    }
    RunLoop.current.run(until:Date().addingTimeInterval(max(0, first.duration - 0.24) + 0.05))
    try checks.expect("Actual surface hover settles with original spring", !first.isAnimating && abs(panel.frame.height-view.state.height)<0.5)
    view.mouseExited(with:event(.mouseExited)); let closing = surface.transition
    view.mouseEntered(with:event(.mouseEntered))
    RunLoop.current.run(until:Date().addingTimeInterval(NotchTransition.spring.settlingDuration + 0.05))
    try checks.expect("Immediate close-reopen cancels stale closing animation", closing?.isAnimating != true && view.state.isOpen && abs(panel.frame.height-view.state.height)<0.5)
    for _ in 0..<5 {
        view.mouseExited(with:event(.mouseExited)); RunLoop.current.run(until:Date().addingTimeInterval(0.03))
        view.mouseEntered(with:event(.mouseEntered)); RunLoop.current.run(until:Date().addingTimeInterval(0.03))
    }
    RunLoop.current.run(until:Date().addingTimeInterval(NotchTransition.spring.settlingDuration + 0.05))
    try checks.expect("Rapid retargeting leaves one final open state without animation queue", surface.transition?.isAnimating != true && view.state.isOpen && abs(panel.frame.height-view.state.height)<0.5)
    reduced = true; surface.update(running); view.mouseExited(with:event(.mouseExited))
    try checks.expect("Reduce Motion closes synchronously without a live transition", surface.transition == nil && panel.frame.height == view.state.notchHeight)
    surface.update(ShellPresentation(phase:"paused",clock:"24:00",objective:"Paused",worked:"1 min",mode:"timer",today:""))
    view.mouseEntered(with:event(.mouseEntered))
    try checks.expect("Paused hover retains geometry and real session state", view.state.isOpen && view.state.presentation.phase == "paused" && surface.transition == nil)
    try snapshot(view,root.appendingPathComponent("notch-reduced-paused.png"))
    try checks.expect("Hidden actual surface never presents or activates", presented > 0 && !panel.isVisible && !NSApp.isActive)
    let report: [String:Any] = ["samples":samples,"updates":frames,"presentCallsSuppressed":presented,"scope":"actual SystemNotchSurface, injected hidden presenter, local hover, no compositor claim"]
    try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:root.appendingPathComponent("system-notch-motion.json"))
}
