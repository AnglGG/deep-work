import AppKit
@testable import AppShell

private final class NoticePreferencesFixture: ShellNotchPreferences { var notchEnabled = true }

func notchNoticeChecks(_ root: URL, _ checks: Checks) throws {
    // Geometry: a notice only replaces the hidden "ready" state; sessions keep their clock.
    let ready = ShellPresentation(phase: "ready", clock: "0:00", objective: "", worked: "", mode: "timer", today: "")
    var state = ShellNotchState(notchWidth: 180, notchHeight: 32, presentation: ready)
    try checks.expect("Ready notch stays hidden without a notice", !state.shown)
    state.notice = "¿Cerramos el día?"
    try checks.expect("A notice shows a symmetric collapsed notch", state.shown && state.width == 480 && state.height == 32 && state.collapsedOffset == 0)
    state.hover(true)
    try checks.expect("Hovering the notice does not expand session controls", !state.isOpen && state.width == 480)

    // Host notice (close the day): the wings, with its own answers, without activating the app.
    var actions: [ShellAction] = [], noticeOpened = 0, folded = 0
    var noticeState = ShellNotchState(notchWidth: 180, notchHeight: 32, presentation: ready)
    noticeState.notice = "¿Cerramos el día?"; noticeState.noticeFold = "Más tarde"
    let view = ShellNotchView(state: noticeState) { actions.append($0) }
    view.openNotice = { noticeOpened += 1 }; view.foldNotice = { folded += 1 }
    view.frame.size = NSSize(width: view.state.width, height: view.state.height); view.layoutSubtreeIfNeeded(); view.layout()
    try snapshot(view, root.appendingPathComponent("notch-notice.png"))
    let fold = view.buttons["snooze"]!
    try checks.expect("A host notice shows in the wings while no session is open", view.state.shown && view.state.nudging && !fold.isHidden
        && fold.title == "Más tarde" && fold.frame.minX >= view.bounds.width - ShellNotchState.nudgeWing)
    let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view
    let click = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    view.mouseDown(with: click); fold.performClick(nil)
    try checks.expect("The notice opens and folds through its own answers, never a session command", noticeOpened == 1 && folded == 1 && actions.isEmpty)
    view.state.update(ShellPresentation(phase: "running", clock: "25:00", objective: "Budky", worked: "0 min", mode: "timer", today: ""))
    try checks.expect("A running session keeps its clock over the notice", !view.state.nudging)
    view.state.update(ready); view.state.notice = nil; view.layoutSubtreeIfNeeded(); view.layout()
    try checks.expect("Without a notice the button hides", view.buttons["snooze"]!.isHidden)

    // Surface: the real panel lifecycle, hidden.
    var presented = 0
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let surface = SystemNotchSurface(preferences: NoticePreferencesFixture(), present: { _ in presented += 1 },
        makeWindow: { panel }, reduceMotion: { true }, watchesScreenCapture: false) { _ in }
    defer { surface.stop() }
    surface.update(ready)
    try checks.expect("Surface stays hidden with no session and no notice", !surface.view.state.shown)
    var surfaceOpened = 0
    surface.showNotice(ShellNotchNotice(text: "¿Cerramos el día?", fold: "Más tarde", onOpen: { surfaceOpened += 1 }, onFold: {}))
    surface.view.openNotice()
    try checks.expect("Surface shows the host notice and routes its answer", surface.view.state.shown && surface.view.state.notice == "¿Cerramos el día?"
        && surfaceOpened == 1 && presented > 0)
    surface.showNotice(nil)
    try checks.expect("Removing the notice hides the notch again", !surface.view.state.shown)

    // Distraction alert: an `overSession` notice replaces a running session's wings; ordinary notices never do.
    let running = ShellPresentation(phase: "running", clock: "25:00", objective: "Memoria TFG", worked: "10 min", mode: "timer", today: "")
    var allowed = 0, back = 0
    surface.update(running)
    surface.showNotice(ShellNotchNotice(text: "iPhone · TikTok · 2 min", fold: "Permitir aquí", overSession: true,
        onOpen: { back += 1 }, onFold: { allowed += 1 }))
    let alertView = surface.view
    alertView.frame.size = NSSize(width: alertView.state.width, height: alertView.state.height); alertView.layoutSubtreeIfNeeded(); alertView.layout()
    try snapshot(alertView, root.appendingPathComponent("notch-distraction.png"))
    try checks.expect("A distraction alert shows over a running session in the notice wings", alertView.state.nudging && alertView.state.width == alertView.state.notchWidth + ShellNotchState.nudgeWing * 2
        && !alertView.buttons["snooze"]!.isHidden && alertView.buttons["snooze"]!.title == "Permitir aquí")
    alertView.state.hover(true)
    alertView.frame.size = NSSize(width: alertView.state.width, height: alertView.state.height); alertView.layoutSubtreeIfNeeded(); alertView.layout()
    try checks.expect("Hovering wins over the alert during a session: the session controls open and the alert's fold hides",
        alertView.state.isOpen && alertView.state.nudging && !alertView.state.noticeInWings && alertView.buttons["toggle"]?.isHidden == false
            && alertView.buttons["snooze"]!.isHidden)
    alertView.state.hover(false)
    alertView.frame.size = NSSize(width: alertView.state.width, height: alertView.state.height); alertView.layoutSubtreeIfNeeded(); alertView.layout()
    try checks.expect("…and leaving brings the alert back to the wings with its fold", alertView.state.noticeInWings
        && !alertView.buttons["snooze"]!.isHidden && alertView.buttons["snooze"]!.title == "Permitir aquí")
    alertView.buttons["snooze"]!.performClick(nil); alertView.openNotice()
    try checks.expect("«Permitir aquí» and a click on the wings reach the host, never a session command", allowed == 1 && back == 1)
    surface.update(ShellPresentation(phase: "paused", clock: "25:00", objective: "Memoria TFG", worked: "10 min", mode: "timer", today: ""))
    try checks.expect("The alert stays over a paused session", surface.view.state.nudging)
    surface.showNotice(nil)
    try checks.expect("Removing the alert brings the session wings back", !surface.view.state.nudging && surface.view.state.shown)
    surface.showNotice(ShellNotchNotice(text: "¿Cerramos el día?", fold: "Más tarde", onOpen: {}, onFold: {}))
    try checks.expect("An ordinary notice still waits for the session to end", !surface.view.state.nudging)
    surface.showNotice(nil); surface.update(ready)
    try checks.expect("Notices never activate the app or show the hidden fixture", !NSApp.isActive && !panel.isVisible)
}
