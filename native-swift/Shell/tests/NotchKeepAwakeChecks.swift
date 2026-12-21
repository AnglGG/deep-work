import AppKit
@testable import AppShell

/// «Despierto», the notch's keep-awake tab: only with content from the host; switch, durations and the screen option
/// answer through events; the cup fills while on; VoiceOver and Tab reach every control. Renders off and on.
func notchKeepAwakeChecks(_ root: URL, _ checks: Checks) throws {
    let running = ShellPresentation(phase: "running", clock: "42:10", objective: "Conectar pagos con Stripe", worked: "18 min", mode: "timer", today: "Hoy 2 h 10")
    var state = ShellNotchState(notchWidth: 180, notchHeight: 32, presentation: running)
    state.tabsEnabled = true
    let view = ShellNotchView(state: state) { _ in }
    let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view
    func resize() { view.frame.size = NSSize(width: view.state.width, height: view.state.height); view.needsLayout = true; view.layoutSubtreeIfNeeded() }
    view.state.hover(true); resize()
    try checks.expect("Keep awake: without content from the host there is no tab", view.state.tabs == [.block, .tasks])

    var switched: [Bool] = [], chosen: [Int] = [], sleeps: [Bool] = []
    var events = view.events
    events.keepAwakeSwitch = { switched.append($0) }; events.keepAwakeDuration = { chosen.append($0) }
    events.keepAwakeDisplaySleeps = { sleeps.append($0) }
    view.events = events
    let durations = ["Sin límite", "30 min", "1 h", "2 h", "4 h", "Este bloque"]
    var feed = view.feed
    feed.keepAwake = ShellNotchKeepAwake(on: false, status: "Apagado · el Mac duerme como siempre", durations: durations,
        note: "Incluye la tapa cerrada con el cargador conectado.")
    view.feed = feed; resize()
    try checks.expect("Keep awake: content adds a third tab, the cup, after Bloque and Tareas", view.state.tabs == [.block, .tasks, .awake]
        && view.tabButtons[.awake]?.identifier?.rawValue == "cup.and.saucer")
    view.tabButtons[.awake]!.performClick(nil); resize()
    guard let panel = view.keepAwakeView else { try checks.expect("Keep awake: the tab shows its panel", false); return }
    try checks.expect("Keep awake: the panel fits its content and shows switch, six durations and the screen option",
        !panel.isHidden && view.state.contentHeight == Double(NotchKeepAwakeView.height) && panel.chips.map(\.caption) == durations
            && !panel.toggle.isOn && !panel.displaySleeps.isOn && panel.chips.allSatisfy { $0.frame.maxX <= panel.bounds.width })
    try snapshot(view, root.appendingPathComponent("notch-keep-awake-off.png"))
    panel.toggle.performClick(nil); panel.chips[2].performClick(nil); panel.displaySleeps.performClick(nil)
    try checks.expect("Keep awake: switch, chip and screen option answer through events", switched == [true] && chosen == [2] && sleeps == [true])
    feed.keepAwake = ShellNotchKeepAwake(on: true, status: "Activo · hasta las 15:40", durations: durations, selected: 2,
        note: "Puedes cerrar la tapa: seguirá trabajando.")
    view.feed = feed; resize()
    try checks.expect("Keep awake: on, the switch, the chosen chip and the cup say so", panel.toggle.isOn && panel.chips[2].selected && panel.chips[2].active
        && view.tabButtons[.awake]?.identifier?.rawValue == "cup.and.saucer.fill" && panel.toggle.accessibilityValue() as? Int == 1)
    try snapshot(view, root.appendingPathComponent("notch-keep-awake-on.png"))
    let keys = view.keyViews
    try checks.expect("Keep awake: Tab goes tabs → switch → durations → screen option",
        keys.count == 3 + 1 + 6 + 1 && keys[3] === panel.toggle && keys.last === panel.displaySleeps)
    let spoken = view.accessibleChildren.compactMap { ($0 as? NotchAccessibleText)?.accessibilityValue() as? String }
    try checks.expect("Keep awake: VoiceOver reads the title, the status and the note", spoken.contains("Mantener despierto")
        && spoken.contains("Activo · hasta las 15:40") && spoken.contains("Puedes cerrar la tapa: seguirá trabajando."))
    feed.keepAwake?.note = "Batería baja: el Mac vuelve a dormir con normalidad."; feed.keepAwake?.noteWarns = true; feed.keepAwake?.on = false
    feed.keepAwake?.status = "Apagado · el Mac duerme como siempre"
    view.feed = feed; resize()
    try snapshot(view, root.appendingPathComponent("notch-keep-awake-warning.png"))
    view.tabButtons[.tasks]!.performClick(nil); resize()
    try checks.expect("Keep awake: another tab hides the panel", panel.isHidden)
    view.state.hover(false); resize()
    feed.keepAwake = nil; view.feed = feed
    try checks.expect("Keep awake: no content, no tab", !view.state.tabs.contains(.awake))
}
