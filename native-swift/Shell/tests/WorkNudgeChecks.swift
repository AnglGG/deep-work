import AppKit
@testable import AppShell

private final class NudgePreferencesFixture: ShellNotchPreferences { var notchEnabled = true }
private let t3 = "com.t3tools.t3code"

func workNudgeChecks(_ root: URL, _ checks: Checks) throws {
    // Policy: only T3 foreground time without a session counts.
    var policy = WorkNudgePolicy()
    let start = Date(timeIntervalSince1970: 1_000_000)
    func run(_ policy: inout WorkNudgePolicy, from: Date, seconds: Int, app: String?, session: Bool = false) -> Bool {
        var shown = false
        for s in stride(from: 0, through: seconds, by: 15) { shown = policy.tick(now: from.addingTimeInterval(TimeInterval(s)), frontmost: app, sessionActive: session) }
        return shown
    }
    try checks.expect("Nudge stays quiet before five minutes of T3 use", !run(&policy, from: start, seconds: 285, app: t3))
    try checks.expect("Nudge appears after five minutes in T3 without a session", policy.tick(now: start.addingTimeInterval(300), frontmost: t3, sessionActive: false))
    try checks.expect("Ignored nudge hides itself after its visible window",
        !policy.tick(now: start.addingTimeInterval(360), frontmost: t3, sessionActive: false))
    var other = WorkNudgePolicy()
    try checks.expect("Time in other apps never triggers the nudge", !run(&other, from: start, seconds: 1800, app: "com.apple.Safari"))
    var withSession = WorkNudgePolicy()
    try checks.expect("An open session (running or paused) never triggers the nudge", !run(&withSession, from: start, seconds: 1800, app: t3, session: true))
    var repeating = WorkNudgePolicy()
    _ = run(&repeating, from: start, seconds: 300, app: t3)
    let afterFirst = start.addingTimeInterval(315)
    try checks.expect("Repeat waits fifteen more minutes of T3 use", !run(&repeating, from: afterFirst, seconds: 14 * 60, app: t3)
        && run(&repeating, from: afterFirst.addingTimeInterval(14 * 60 + 15), seconds: 60, app: t3))
    var snoozed = WorkNudgePolicy()
    _ = run(&snoozed, from: start, seconds: 300, app: t3)
    snoozed.snooze(now: start.addingTimeInterval(301))
    try checks.expect("\"No es trabajo\" silences the nudge for an hour", !run(&snoozed, from: start.addingTimeInterval(302), seconds: 3590, app: t3))
    try checks.expect("After the hour the first threshold applies again", run(&snoozed, from: start.addingTimeInterval(3920), seconds: 15 * 60, app: t3))
    var asleep = WorkNudgePolicy()
    _ = asleep.tick(now: start, frontmost: t3, sessionActive: false)
    try checks.expect("A long gap (sleep) is not counted as T3 use", !asleep.tick(now: start.addingTimeInterval(3600), frontmost: t3, sessionActive: false))
    var wake = WorkNudgePolicy()
    _ = run(&wake, from: start, seconds: 240, app: t3)
    let woke = start.addingTimeInterval(240 + 3600)
    try checks.expect("Waking after four minutes of use plus sleep does not nudge immediately",
        !wake.tick(now: woke, frontmost: t3, sessionActive: false) && !run(&wake, from: woke.addingTimeInterval(15), seconds: 30, app: t3))
    var reset = WorkNudgePolicy()
    _ = run(&reset, from: start, seconds: 240, app: t3)
    _ = reset.tick(now: start.addingTimeInterval(255), frontmost: t3, sessionActive: true)
    try checks.expect("Starting a session resets accumulated T3 time", !run(&reset, from: start.addingTimeInterval(270), seconds: 240, app: t3))

    // Geometry: the nudge only replaces the hidden "ready" state; sessions keep their clock.
    let ready = ShellPresentation(phase: "ready", clock: "0:00", objective: "", worked: "", mode: "timer", today: "")
    var state = ShellNotchState(notchWidth: 180, notchHeight: 32, presentation: ready)
    try checks.expect("Ready notch stays hidden without a nudge", !state.shown)
    state.nudge = true
    try checks.expect("Nudge shows a symmetric collapsed notch", state.shown && state.width == 480 && state.height == 32 && state.collapsedOffset == 0)
    state.hover(true)
    try checks.expect("Hovering the nudge does not expand session controls", !state.isOpen && state.width == 480)
    state.update(ShellPresentation(phase: "running", clock: "25:00", objective: "Budky", worked: "0 min", mode: "timer", today: ""))
    try checks.expect("A running session ignores a stale nudge flag", !state.nudging && state.width != 480)

    // View: snooze button and click-to-open, without activating the app.
    var actions: [ShellAction] = [], snoozes = 0, opened = 0
    var nudgeState = ShellNotchState(notchWidth: 180, notchHeight: 32, presentation: ready); nudgeState.nudge = true
    let view = ShellNotchView(state: nudgeState) { actions.append($0) }
    view.snoozeNudge = { snoozes += 1 }; view.openedFromNudge = { opened += 1 }
    view.frame.size = NSSize(width: view.state.width, height: view.state.height); view.layoutSubtreeIfNeeded()
    try snapshot(view, root.appendingPathComponent("notch-nudge.png"))
    let snooze = view.buttons["snooze"]!
    try checks.expect("Nudge exposes \"No es trabajo\" in the right wing", !snooze.isHidden && snooze.frame.minX >= view.bounds.width - ShellNotchState.nudgeWing)
    snooze.performClick(nil)
    try checks.expect("\"No es trabajo\" routes to snooze, not to a session command", snoozes == 1 && actions.isEmpty)
    let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view
    let click = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    view.mouseDown(with: click)
    try checks.expect("Clicking the nudge opens Deep Work through the host intention", actions == [.show] && opened == 1)
    view.state.nudge = false; view.layoutSubtreeIfNeeded(); view.layout()
    try checks.expect("Snooze button hides when the nudge ends", view.buttons["snooze"]!.isHidden)

    // Host notice (close the day): same wings as the nudge, with its own answers.
    var noticeOpened = 0, folded = 0
    view.state.notice = "¿Cerramos el día?"; view.state.noticeFold = "Más tarde"
    view.openNotice = { noticeOpened += 1 }; view.foldNotice = { folded += 1 }
    view.frame.size = NSSize(width: view.state.width, height: view.state.height); view.layoutSubtreeIfNeeded(); view.layout()
    try snapshot(view, root.appendingPathComponent("notch-notice.png"))
    try checks.expect("A host notice shows in the wings while no session is open", view.state.shown && view.state.nudging && !view.buttons["snooze"]!.isHidden
        && view.buttons["snooze"]!.title == "Más tarde")
    actions = []; view.mouseDown(with: click); view.buttons["snooze"]!.performClick(nil)
    try checks.expect("The notice opens and folds through its own answers, never a session command", noticeOpened == 1 && folded == 1 && actions.isEmpty && snoozes == 1)
    view.state.update(ShellPresentation(phase: "running", clock: "25:00", objective: "Budky", worked: "0 min", mode: "timer", today: ""))
    try checks.expect("A running session keeps its clock over the notice", !view.state.nudging)
    view.state.update(ready); view.state.notice = nil; view.layoutSubtreeIfNeeded(); view.layout()
    try checks.expect("Without a notice the button is «No es trabajo» again", view.buttons["snooze"]!.isHidden && view.buttons["snooze"]!.title == "No es trabajo")

    // Surface: a fake clock and frontmost app drive the real panel lifecycle, hidden.
    var now = start, front: String? = t3, presented = 0
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let surface = SystemNotchSurface(preferences: NudgePreferencesFixture(), present: { _ in presented += 1 },
        makeWindow: { panel }, reduceMotion: { true }, watchesScreenCapture: false) { _ in }
    defer { surface.stop() }
    let monitor = WorkNudgeMonitor(now: { now }, frontmost: { front })
    surface.attachNudge(monitor); monitor.stop()
    surface.update(ready)
    for _ in 0..<20 { now.addTimeInterval(15); monitor.evaluate() }
    try checks.expect("Surface presents the nudge after five minutes of T3", surface.view.state.shown && surface.view.state.nudging && presented > 0)
    surface.update(ShellPresentation(phase: "running", clock: "25:00", objective: "Budky", worked: "0 min", mode: "timer", today: ""))
    try checks.expect("Starting a session replaces the nudge with the clock", !surface.view.state.nudge && surface.view.state.presentation.phase == "running")
    surface.update(ready); front = "com.apple.Safari"
    for _ in 0..<40 { now.addTimeInterval(15); monitor.evaluate() }
    try checks.expect("Surface stays hidden while T3 is not frontmost", !surface.view.state.shown)
    var surfaceOpened = 0
    surface.showNotice(ShellNotchNotice(text: "¿Cerramos el día?", fold: "Más tarde", onOpen: { surfaceOpened += 1 }, onFold: {}))
    surface.view.openNotice()
    try checks.expect("Surface shows the host notice and routes its answer", surface.view.state.shown && surface.view.state.notice == "¿Cerramos el día?" && surfaceOpened == 1)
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
    try checks.expect("Hovering the alert keeps it collapsed (no session controls over it)", !alertView.state.isOpen && alertView.buttons["toggle"]?.isHidden != false)
    alertView.state.hover(false)
    alertView.buttons["snooze"]!.performClick(nil); alertView.openNotice()
    try checks.expect("«Permitir aquí» and a click on the wings reach the host, never a session command", allowed == 1 && back == 1)
    surface.update(ShellPresentation(phase: "paused", clock: "25:00", objective: "Memoria TFG", worked: "10 min", mode: "timer", today: ""))
    try checks.expect("The alert stays over a paused session", surface.view.state.nudging)
    surface.showNotice(nil)
    try checks.expect("Removing the alert brings the session wings back", !surface.view.state.nudging && surface.view.state.shown)
    surface.showNotice(ShellNotchNotice(text: "¿Cerramos el día?", fold: "Más tarde", onOpen: {}, onFold: {}))
    try checks.expect("An ordinary notice still waits for the session to end", !surface.view.state.nudging)
    surface.showNotice(nil); surface.update(ready)
    try checks.expect("Nudge never activates the app or shows the hidden fixture", !NSApp.isActive && !panel.isVisible)
}
