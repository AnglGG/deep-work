import AppKit
@testable import AppShell

private final class NotchPreferencesFixture: ShellNotchPreferences { var notchEnabled = true }
func systemNotchSpaceRecoveryChecks(_ checks: Checks) throws {
    var panels: [NSPanel] = [], presented: [NSPanel] = []
    let surface = SystemNotchSurface(preferences: NotchPreferencesFixture(), present: { presented.append($0) },
        makeWindow: {
            let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panels.append(panel); return panel
        }, reduceMotion: { true }, watchesScreenCapture: false) { _ in }
    defer { surface.stop() }
    let running = ShellPresentation(phase: "running", clock: "25:00", objective: "Test", worked: "0 min", mode: "timer")
    surface.update(running)
    let view = surface.view
    surface.spaceRecoveryNeeded = { _ in true }
    surface.update(running); surface.update(running)
    try checks.expect("Notch stuck on another Space replaces its panel after confirmed mismatch", panels.count == 2)
    try checks.expect("Replacement preserves the same session view", panels.last?.contentView === view && view.state.presentation.phase == "running")
    for _ in 0..<4 { surface.update(running) }
    try checks.expect("Persistent mismatch does not recreate panels repeatedly", panels.count == 2)
    surface.spaceRecoveryNeeded = { _ in false }; surface.update(running)
    surface.spaceRecoveryNeeded = { _ in true }; surface.update(running); surface.update(running)
    try checks.expect("A later mismatch after recovery can be repaired", panels.count == 3 && presented.last === panels.last)
    surface.spaceRecoveryNeeded = { _ in false }
    let paused = ShellPresentation(phase: "paused", clock: "24:00", objective: "Test", worked: "1 min", mode: "timer")
    surface.update(paused); surface.spaceRecoveryNeeded = { _ in true }
    NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 1.2))
    try checks.expect("A paused session recovers after a Space change without a timer pulse", panels.count == 4 && view.state.presentation.phase == "paused")
    try checks.expect("Space recovery never activates or displays the hidden fixture", !NSApp.isActive && panels.allSatisfy { !$0.isVisible })
}
func systemNotchScreenCaptureChecks(_ checks: Checks) throws {
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let surface = SystemNotchSurface(preferences: NotchPreferencesFixture(), present: { _ in }, makeWindow: { panel }, reduceMotion: { true }) { _ in }
    defer { surface.stop() }
    surface.setScreenCapture(false)
    surface.update(ShellPresentation(phase: "running", clock: "25:00", objective: "Test", worked: "0 min", mode: "timer"))
    try checks.expect("A running session shows the notch", surface.view.state.shown && panel.alphaValue == 1)
    surface.setScreenCapture(true)
    try checks.expect("Screen recording hides the notch so the stop button stays reachable", !surface.view.state.shown && panel.alphaValue == 0)
    surface.setScreenCapture(false)
    try checks.expect("The notch returns when the recording ends", surface.view.state.shown && panel.alphaValue == 1 && surface.view.state.presentation.phase == "running")
}
func systemNotchMotionChecks(_ root: URL, _ checks: Checks) throws {
    var reduced = true, presented = 0, frames = 0
    let panel = NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    let surface = SystemNotchSurface(preferences:NotchPreferencesFixture(),present:{ _ in presented += 1 },makeWindow:{ panel },reduceMotion:{ reduced },watchesScreenCapture:false) { _ in }
    defer { surface.stop() }
    let running = ShellPresentation(phase:"running",clock:"25:00",objective:String(repeating:"Long objective ",count:20),worked:"12 min",mode:"timer")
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
    finish(first)
    try checks.expect("Actual surface hover settles with original spring", !first.isAnimating && abs(panel.frame.height-view.state.height)<0.5)
    // Where it was sent is where it is: the pulses of a running block, one a second, start nothing. AppKit keeps windows on whole points.
    let sent = first.destination
    for _ in 0..<4 { surface.update(running); try checks.expect("An open notch at rest starts no other animation (\(panel.frame) of \(sent))", surface.transition == nil && panel.frame == sent) }
    for width in stride(from:179.0,through:182,by:0.5) { for height in [146,146.4,146.5] {
        let asked = NSRect(x:735-width/2,y:956-height,width:width,height:height), whole = NotchTransition.whole(asked)
        panel.setFrame(whole,display:false)
        try checks.expect("The notch asks for whole points, centred and up to the edge: \(asked) → \(whole)", panel.frame == whole && whole.maxY == 956 && whole.midX == 735 && whole.width >= width && whole.width < width+2)
    } }
    panel.setFrame(sent,display:false)
    // The display goes off half way: AppKit leaves the spring there, saying it still moves.
    view.mouseExited(with:event(.mouseExited)); let stuck = surface.transition!
    surface.update(running)
    try checks.expect("A spring on its way is left alone", surface.transition === stuck && stuck.isAnimating)
    stuck.began -= stuck.duration + NotchTransition.grace; surface.update(running)
    try checks.expect("One stuck half way is over in its time: the notch is where it was going (\(panel.frame) of \(stuck.destination))",
        surface.transition == nil && !stuck.isAnimating && panel.frame == stuck.destination && panel.alphaValue == 1)
    view.mouseEntered(with:event(.mouseEntered)); let alone = surface.transition!
    alone.stop(); alone.currentProgress = 0.4
    // A busy Mac may be late with it.
    let limit = Date().addingTimeInterval(8); while surface.transition != nil, Date() < limit { RunLoop.current.run(until:Date().addingTimeInterval(0.02)) }
    try checks.expect("And with no pulse to look at it, as in a paused block (\(panel.frame) of \(alone.destination))", surface.transition == nil && panel.frame == alone.destination)
    view.mouseExited(with:event(.mouseExited)); let closing = surface.transition
    view.mouseEntered(with:event(.mouseEntered))
    if let live = surface.transition { finish(live) }
    try checks.expect("Immediate close-reopen cancels stale closing animation", closing?.isAnimating != true && view.state.isOpen && abs(panel.frame.height-view.state.height)<0.5)
    for _ in 0..<5 {
        view.mouseExited(with:event(.mouseExited)); RunLoop.current.run(until:Date().addingTimeInterval(0.03))
        view.mouseEntered(with:event(.mouseEntered)); RunLoop.current.run(until:Date().addingTimeInterval(0.03))
    }
    if let live = surface.transition { finish(live) }
    try checks.expect("Rapid retargeting leaves one final open state without animation queue", surface.transition?.isAnimating != true && view.state.isOpen && abs(panel.frame.height-view.state.height)<0.5)
    reduced = true; surface.update(running); view.mouseExited(with:event(.mouseExited))
    try checks.expect("Reduce Motion closes synchronously without a live transition", surface.transition == nil && panel.frame.height == view.state.notchHeight)
    surface.update(ShellPresentation(phase:"paused",clock:"24:00",objective:"Paused",worked:"1 min",mode:"timer"))
    view.mouseEntered(with:event(.mouseEntered))
    try checks.expect("Paused hover retains geometry and real session state", view.state.isOpen && view.state.presentation.phase == "paused" && surface.transition == nil)
    try snapshot(view,root.appendingPathComponent("notch-reduced-paused.png"))
    try checks.expect("Hidden actual surface never presents or activates", presented > 0 && !panel.isVisible && !NSApp.isActive)
    let report: [String:Any] = ["samples":samples,"updates":frames,"presentCallsSuppressed":presented,"scope":"actual SystemNotchSurface, injected hidden presenter, local hover, no compositor claim"]
    try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:root.appendingPathComponent("system-notch-motion.json"))
}
