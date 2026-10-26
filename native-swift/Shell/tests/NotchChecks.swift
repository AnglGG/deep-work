import AppKit
@testable import AppShell

func notchChecks(_ root: URL, _ checks: Checks) throws {
    try checks.expect("Notch presentation spring has exact endpoints and finite intermediate positions", NotchTransition.fraction(0) == 0 && NotchTransition.fraction(1) == 1 && NotchTransition.fraction(0.5).isFinite)
    let running = ShellPresentation(phase: "running", clock: "125:00", objective: "Objetivo largo de prueba", worked: "12 min", mode: "timer", today: "Hoy 12 min")
    var state = ShellNotchState(notchWidth: 180, notchHeight: 32, presentation: running)
    try checks.expect("Notch extends only clock to right, preserving physical anchor", state.width == 244 && state.collapsedOffset == 32)
    state.hover(true)
    try checks.expect("Expanded notch uses existing minimum 420 by 186 geometry", state.width == 420 && state.height == 186)
    state.menuTracking = true; state.hover(false)
    try checks.expect("Tracking native menu retains expansion", state.isOpen)
    state.menuTracking = false; state.hover(false)
    var actions: [ShellAction] = []
    let view = ShellNotchView(state: state) { actions.append($0) }
    let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view
    for phase in ["running", "paused", "finished", "ready"] {
        view.state.update(ShellPresentation(phase: phase, clock: "125:00", objective: "Deep work", worked: "12 min", mode: "timer", today: "Hoy"))
        view.frame.size = NSSize(width: view.state.width, height: view.state.height)
        try snapshot(view, root.appendingPathComponent("notch-" + phase + "-collapsed.png"))
        if phase == "running" || phase == "paused" {
            let enter = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
            view.mouseEntered(with: enter)
            view.frame.size = NSSize(width: view.state.width, height: view.state.height)
            view.sound = ShellSoundPresentation(source: "music", title: "Pista fixture", tracks: [ShellSoundChoice(id: "a", title: "A")])
            try snapshot(view, root.appendingPathComponent("notch-" + phase + "-expanded.png"))
            let menuItem = view.source.item(at: 0)
            view.sound.volume = 35
            try checks.expect("Notch " + phase + " playback changes preserve native source menu identity", view.source.item(at: 0) === menuItem)
            view.sound.failed = true
            try checks.expect("Notch " + phase + " exposes audio retry without changing session", (view.buttons["sound"] as? NotchButton)?.caption == "Reintentar")
            view.buttons["toggle"]!.performClick(nil); view.buttons["finish"]!.performClick(nil)
            view.buttons["previous"]!.performClick(nil); view.buttons["next"]!.performClick(nil)
            view.volume.integerValue = 42; view.volume.sendAction(view.volume.action, to: view.volume.target)
            view.source.selectItem(at: 1); view.source.sendAction(view.source.action, to: view.source.target)
            try checks.expect("Unconfirmed sound selection retains owner snapshot", (view.source.selectedItem?.representedObject as? String) == "music")
            try checks.expect("Notch " + phase + " routes real controls and local hover", view.state.isOpen && actions.contains(.toggle) && actions.contains(.finish) && actions.contains(.previous) && actions.contains(.next) && actions.contains(.volume(42)) && actions.contains(.source("pink")))
            view.sound = ShellSoundPresentation(source: "youtube", youtube: [ShellSoundChoice(id: "video:a", title: "Mismo nombre"),
                ShellSoundChoice(id: "list:b", title: "Mismo nombre")], youtubeID: "list:b")
            let entries = view.source.itemArray.filter { ($0.representedObject as? String)?.hasPrefix("youtube:") == true }
            try checks.expect("Notch preserves same-title sources and marks confirmed selection", entries.count == 2 && entries[1].state == .on)
            view.source.select(entries[0]); view.source.sendAction(view.source.action, to: view.source.target)
            try checks.expect("Notch selects a saved YouTube source by identity", actions.last == .youtubeSource("video:a"))
            view.source.select(view.source.itemArray.first { ($0.representedObject as? String) == "library" })
            view.source.sendAction(view.source.action, to: view.source.target)
            try checks.expect("Notch opens shared music library", actions.last == .musicLibrary)
        }
    }
    state.notchWidth = 0; state.expanded = false
    try checks.expect("No physical notch centers clock without left dial wing", state.collapsedOffset == 0 && state.width == state.clockWidth)
    let click = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    view.state.update(running); view.mouseDown(with: click)
    try checks.expect("Collapsed running notch does not steal the open-window action", !actions.contains(.show))
    view.state.update(ShellPresentation(phase: "finished", clock: "0:00", objective: "", worked: "12 min", mode: "timer", today: "Hoy"))
    view.mouseDown(with: click)
    try checks.expect("Completed notch click opens review through host intention", actions.contains(.show))
    state.enabled = false
    try checks.expect("Disabled notch cannot be shown", !state.shown)
    try checks.expect("Notch rendering and events stay hidden and inactive", !window.isVisible && !NSApp.isActive)
}
