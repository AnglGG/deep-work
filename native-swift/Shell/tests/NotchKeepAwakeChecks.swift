import AppKit
@testable import AppShell

/// «Mantener despierto»'s cup after the tabs: only with a menu from the host, outlined off and filled on, in VoiceOver's
/// reading order and the Tab loop, and the status on Bloque never runs under it.
func notchKeepAwakeChecks(_ root: URL, _ checks: Checks) throws {
    let running = ShellPresentation(phase: "running", clock: "42:10", objective: "Conectar pagos con Stripe", worked: "18 min", mode: "timer", today: "Hoy 2 h 10")
    var state = ShellNotchState(notchWidth: 180, notchHeight: 32, presentation: running)
    state.tabsEnabled = true
    let view = ShellNotchView(state: state) { _ in }
    let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view
    func resize() { view.frame.size = NSSize(width: view.state.width, height: view.state.height); view.layoutSubtreeIfNeeded() }
    view.events.discard = {}
    view.state.hover(true); resize()
    try checks.expect("Keep awake: without a menu from the host there is no cup", view.keepAwakeButton?.isHidden ?? true)

    var built = 0
    var events = view.events
    events.keepAwakeMenu = { built += 1; return NSMenu(title: "Mantener despierto") }
    view.events = events; view.needsLayout = true; resize()
    let cup = view.keepAwakeButton
    try checks.expect("Keep awake: with a menu the cup sits right after the tabs, outlined and dimmed while off",
        cup?.isHidden == false && cup?.frame == view.keepAwakeFrame && view.keepAwakeFrame.minX > view.tabFrame(1).maxX
            && cup?.accessibilityValue() as? String == "desactivado" && cup?.contentTintColor?.alphaComponent ?? 1 < 1)
    try checks.expect("Keep awake: Bloque's status starts right of the cup", view.blockStatusRect.minX >= view.keepAwakeFrame.maxX)
    try checks.expect("Keep awake: the cup is read and tabbed right after the tabs",
        view.keyViews.firstIndex { $0 === cup } == 2 && view.accessibleChildren.contains { ($0 as AnyObject) === cup })
    try checks.expect("Keep awake: nothing builds the menu before a press", built == 0)
    var feed = view.feed; feed.keepAwake = true; view.feed = feed; resize()
    try checks.expect("Keep awake: on, the cup fills and says so", cup?.accessibilityValue() as? String == "activado"
        && cup?.contentTintColor?.alphaComponent == 1 && cup?.image?.accessibilityDescription == "cup.and.saucer.fill")
    try snapshot(view, root.appendingPathComponent("notch-keep-awake-on.png"))
    view.tabButtons[.tasks]!.performClick(nil); resize()
    try checks.expect("Keep awake: the cup stays on Tareas", cup?.isHidden == false && cup?.frame == view.keepAwakeFrame)
    try snapshot(view, root.appendingPathComponent("notch-keep-awake-tasks.png"))
    view.state.hover(false); resize()
    try checks.expect("Keep awake: folding the notch hides the cup", cup?.isHidden == true)
}
