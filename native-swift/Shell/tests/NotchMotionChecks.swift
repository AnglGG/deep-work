import AppKit
@testable import AppShell

func notchMotionChecks(_ root: URL, _ checks: Checks) throws {
    let status = ShellPresentation(phase:"running",clock:"25:00",objective:"Notch fixture",worked:"1 min",mode:"timer",today:"")
    let view = ShellNotchView(state:ShellNotchState(notchWidth:180,notchHeight:32,presentation:status)) { _ in }
    let panel = NSPanel(contentRect:NSRect(x:100,y:700,width:236,height:32),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    panel.isReleasedWhenClosed = false; panel.contentView = view
    let destination = NSRect(x:8,y:546,width:420,height:186)
    var animation: NotchTransition?, handlerMs = 0.0
    view.geometryChanged = {
        let before = ProcessInfo.processInfo.systemUptime
        animation?.stop(); animation = NotchTransition(panel:panel,destination:destination,alpha:1)
        animation!.start(); handlerMs = (ProcessInfo.processInfo.systemUptime-before)*1000
    }
    let enter = NSEvent.enterExitEvent(with:.mouseEntered,location:.zero,modifierFlags:[],timestamp:0,windowNumber:panel.windowNumber,context:nil,eventNumber:1,trackingNumber:0,userData:nil)!
    let start = ProcessInfo.processInfo.systemUptime
    view.mouseEntered(with:enter)
    RunLoop.current.run(until:Date().addingTimeInterval(NotchTransition.spring.settlingDuration + 0.05))
    let report: [String:Any] = ["handlerMs":handlerMs,"elapsedMs":(ProcessInfo.processInfo.systemUptime-start)*1000,
        "configuredDuration":animation!.duration,"stillAnimating":animation!.isAnimating,"frame":NSStringFromRect(panel.frame),
        "visible":panel.isVisible,"active":NSApp.isActive,"scope":"real hover event, production NSAnimation, hidden panel; no compositor claim"]
    try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:root.appendingPathComponent("notch-motion.json"))
    defer { animation?.stop(); panel.orderOut(nil) }
    try checks.expect("Notch hover responds synchronously without a blocked handler", view.state.isOpen && handlerMs < 50)
    try checks.expect("Original notch spring settles without a trailing animation", !animation!.isAnimating && abs(panel.frame.height-destination.height) < 0.5)
}
