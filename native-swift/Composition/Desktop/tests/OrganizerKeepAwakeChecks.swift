import AppKit
@testable import DesktopComposition
@testable import AppShell
import PowerAdapter

private final class FakeAssertion: PowerAssertionHolding {
    var held: [KeepAwakeAssertion?] = []
    func hold(_ kind: KeepAwakeAssertion?) -> Bool { held.append(kind); return true }
}
private final class FakeConditions: PowerConditionsSource {
    var now = PowerConditions(onCharger: true, batteryPercent: 80, thermal: .nominal)
    var started = 0, stopped = 0
    func start(_ onChange: @escaping (PowerConditions) -> Void) -> PowerConditions { started += 1; return now }
    func stop() { stopped += 1 }
}
private final class FakeLid: LidLocking {
    var asked: [Bool] = []
    func set(_ held: Bool, _ onState: @escaping (LidLockState) -> Void) { asked.append(held); onState(held ? .held : .released) }
}

/// «Despierto» in the notch, through fakes: the switch turns it on (lid included, screen on), a duration ends it, the
/// screen option switches the assertion, the lid note follows the charger, «Este bloque» only exists with a block, and
/// quitting releases everything. No IOKit, no socket.
@MainActor func organizerKeepAwakeChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    try check("Keep awake: the fixture starts", try fixture.start())
    let organizer = fixture.organizer
    let assertion = FakeAssertion(), conditions = FakeConditions(), lid = FakeLid()
    let keepAwake = OrganizerKeepAwake(controller: KeepAwakeController(assertion: assertion, conditions: conditions, lidLock: lid))
    let surface = SystemNotchSurface(preferences: NotchPreferencesStub(), screen: { nil }, present: { _ in },
                                     watchesScreenCapture: false) { _ in }
    let notch = OrganizerNotch(notch: surface, organizer: organizer, keepAwake: keepAwake)
    defer { notch.stop(); keepAwake.stop(); organizer.stop() }
    var tab: ShellNotchKeepAwake { surface.view.feed.keepAwake ?? ShellNotchKeepAwake() }
    try check("Keep awake: the notch offers the tab, off, with nothing held or observed",
        surface.view.feed.keepAwake != nil && !tab.on && assertion.held.isEmpty && conditions.started == 0
            && tab.status == "Apagado · el Mac duerme como siempre" && tab.durations == ["Sin límite", "30 min", "1 h", "2 h", "4 h"])
    surface.view.events.keepAwakeSwitch(true)
    try check("Keep awake: the switch keeps screen and Mac awake and takes the lid lock",
        tab.on && assertion.held.last == .preventDisplaySleep && lid.asked.last == true && tab.status == "Activo · sin límite"
            && tab.note == "Puedes cerrar la tapa: seguirá trabajando." && !tab.noteWarns)
    surface.view.events.keepAwakeDisplaySleeps(true)
    try check("Keep awake: «Dejar que la pantalla se apague» switches to the system assertion, lock kept",
        tab.displaySleeps && assertion.held.last == .preventSystemSleep && lid.asked == [true])
    surface.view.events.keepAwakeDuration(2)
    try check("Keep awake: «1 h» restarts with an end time", tab.on && tab.selected == 2 && tab.status.hasPrefix("Activo · hasta las "))
    keepAwake.expireForChecks()
    try check("Keep awake: the end of the hour turns it off and releases everything",
        !tab.on && lid.asked.last == false && assertion.held.last == .some(nil) && tab.status == "Apagado · el Mac duerme como siempre")
    conditions.now = PowerConditions(onCharger: false, batteryPercent: 80, thermal: .nominal)
    surface.view.events.keepAwakeSwitch(true)
    try check("Keep awake: on battery it stays awake, the lid is not locked and the note says the lid sleeps it",
        tab.on && !lid.asked.dropFirst(2).contains(true) && tab.note == "Sin cargador: si cierras la tapa, el Mac se dormirá.")
    keepAwake.blockRunning(true)
    try check("Keep awake: with a focus block «Este bloque» is offered", tab.durations.last == "Este bloque")
    surface.view.events.keepAwakeDuration(5)
    keepAwake.blockRunning(false)
    try check("Keep awake: «Este bloque» ends with the block", !tab.on && !tab.durations.contains("Este bloque") && tab.selected == 0)
    surface.view.events.keepAwakeSwitch(true); keepAwake.stop()
    try check("Keep awake: quitting releases the assertion and stops observing", !tab.on && assertion.held.last == .some(nil) && conditions.stopped >= 1)
}
