import AppKit
@testable import AppShell

func notchChecks(_ root: URL, _ checks: Checks) throws {
    try checks.expect("Notch presentation spring has exact endpoints and finite intermediate positions", NotchTransition.fraction(0) == 0 && NotchTransition.fraction(1) == 1 && NotchTransition.fraction(0.5).isFinite)
    let running = ShellPresentation(phase: "running", clock: "125:00", objective: "Objetivo largo de prueba", worked: "12 min", mode: "timer", today: "Hoy 12 min")
    var state = ShellNotchState(notchWidth: 180, notchHeight: 32, presentation: running)
    try checks.expect("Collapsed session notch keeps the task and progress wings symmetric around the physical notch",
        state.width == 180 + ShellNotchState.sessionWing * 2 && state.collapsedOffset == 0)
    var unseen = state; unseen.unopened = 2
    try checks.expect("«2 sin abrir» widens the session notch symmetrically and only while a session runs",
        unseen.unopenedText == "2 sin abrir" && unseen.width == state.width + unseen.unopenedWing * 2 && unseen.unopenedWing > 0)
    var idle = unseen; idle.update(ShellPresentation(phase: "ready", clock: "", objective: "", worked: "", mode: "timer", today: ""))
    try checks.expect("No «sin abrir» without a session", idle.unopenedText == nil)
    let unseenView = ShellNotchView(state: { var value = state; value.unopened = 3; return value }()) { _ in }
    unseenView.frame.size = NSSize(width: unseenView.state.width, height: unseenView.state.height)
    try snapshot(unseenView, root.appendingPathComponent("notch-running-unopened.png"))
    state.hover(true)
    try checks.expect("Expanded notch grows past its collapsed wings", state.width == 180 + ShellNotchState.sessionWing * 2 + 60 && state.height == 186)
    state.menuTracking = true; state.hover(false)
    try checks.expect("Tracking native menu retains expansion", state.isOpen)
    state.menuTracking = false; state.hover(false)
    var actions: [ShellAction] = []
    let view = ShellNotchView(state: state) { actions.append($0) }
    let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view
    for phase in ["running", "paused", "finished", "ready"] {
        var presentation = ShellPresentation(phase: phase, clock: "49:18", objective: "Escribir el informe", worked: "10 min", mode: "timer", today: "Hoy")
        if phase == "running" || phase == "paused" { presentation.progress = "10:42 de 60:00"; presentation.progressMinutes = "10 / 60 min" }
        view.state.expanded = false; view.state.update(presentation)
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
            try checks.expect("Notch " + phase + " offers Pausar, Descanso and a green «Terminar» (VoiceOver: «Terminar sesión»)",
                (view.buttons["rest"] as? NotchButton)?.caption == "Descanso" && (view.buttons["finish"] as? NotchButton)?.caption == "Terminar"
                    && (view.buttons["finish"] as? NotchButton)?.accent == .systemGreen && view.buttons["finish"]!.accessibilityLabel() == "Terminar sesión"
                    && view.buttons["rest"]!.isEnabled == (phase == "running") && !view.buttons["rest"]!.isHidden)
            view.buttons["toggle"]!.performClick(nil); view.buttons["finish"]!.performClick(nil)
            if phase == "running" { view.buttons["rest"]!.performClick(nil) }
            view.buttons["previous"]!.performClick(nil); view.buttons["next"]!.performClick(nil)
            view.volume.integerValue = 42; view.volume.sendAction(view.volume.action, to: view.volume.target)
            view.source.selectItem(at: 1); view.source.sendAction(view.source.action, to: view.source.target)
            try checks.expect("Unconfirmed sound selection retains owner snapshot", (view.source.selectedItem?.representedObject as? String) == "music")
            try checks.expect("Notch " + phase + " routes real controls and local hover", view.state.isOpen && actions.contains(.toggle) && actions.contains(.rest) && actions.contains(.finish) && actions.contains(.previous) && actions.contains(.next) && actions.contains(.volume(42)) && actions.contains(.source("pink")))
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
    var resting = running; resting.progressMinutes = "10 / 60 min"; resting.rest = "quedan 3:12"
    view.state.expanded = false
    view.state.update(ShellPresentation(phase: "paused", clock: "49:18", objective: "Escribir el informe", worked: "10 min", mode: "timer", today: "Hoy"))
    view.state.presentation.progress = "10:42 de 60:00"; view.state.presentation.progressMinutes = resting.progressMinutes; view.state.presentation.rest = resting.rest
    view.frame.size = NSSize(width: view.state.width, height: view.state.height)
    try snapshot(view, root.appendingPathComponent("notch-rest-collapsed.png"))
    view.state.hover(true); view.frame.size = NSSize(width: view.state.width, height: view.state.height)
    try snapshot(view, root.appendingPathComponent("notch-rest-expanded.png"))
    view.state.hover(false)
    state.notchWidth = 0; state.expanded = false
    try checks.expect("No physical notch centers both session wings", state.collapsedOffset == 0 && state.width == ShellNotchState.sessionWing * 2)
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
